import CryptoKit
import Foundation
import Security

enum APIError: LocalizedError, Equatable {
    case notConfigured, invalidURL, insecureURL, wrongPassword, noPassword, localNetworkDenied, badResponse
    case untrustedCertificate(String)
    case server(Int, String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: return tr("Inserisci indirizzo e password di EzyOpn nelle Impostazioni (⌘,).")
        case .invalidURL: return tr("Indirizzo di EzyOpn non valido.")
        case .insecureURL: return tr("L'indirizzo deve iniziare con https://, così la password non viaggia in chiaro.")
        case .wrongPassword: return tr("Password di EzyOpn errata. Correggila nelle Impostazioni: fino ad allora l'app non riprova, per non far scattare il blocco dei tentativi.")
        case .noPassword: return tr("EzyOpn non ha ancora una password: impostala nel container.")
        case .localNetworkDenied: return tr("macOS impedisce l'accesso alla rete locale. Consenti EzyOpnDock in Impostazioni di Sistema → Privacy e sicurezza → Rete locale.")
        case .badResponse: return tr("Risposta inattesa: a questo indirizzo c'è davvero EzyOpn?")
        case .untrustedCertificate: return tr("Il certificato di EzyOpn non è ancora approvato. Confronta l'impronta nelle Impostazioni.")
        case .server(let code, let message): return message.isEmpty ? tr("EzyOpn ha risposto con l'errore \(code).") : fromServer(message)
        }
    }
}

/// EzyOpn normally has a self-signed certificate. One is accepted when macOS trusts it, or when
/// its SHA-256 fingerprint is the one the user approved. Redirects are never followed, so the
/// password can't be sent to another host.
final class CertificateTrust: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static let shared = CertificateTrust()

    private let lock = NSLock()
    private var _pinned: String?
    private var _lastRejected: String?

    var pinned: String? {
        get { lock.withLock { _pinned } }
        set { lock.withLock { _pinned = newValue } }
    }
    var lastRejected: String? {
        get { lock.withLock { _lastRejected } }
        set { lock.withLock { _lastRejected = newValue } }
    }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust else {
            return completionHandler(.performDefaultHandling, nil)
        }
        if SecTrustEvaluateWithError(trust, nil) { return completionHandler(.useCredential, URLCredential(trust: trust)) }
        guard let fingerprint = Self.leafFingerprint(trust) else { return completionHandler(.cancelAuthenticationChallenge, nil) }
        if fingerprint == pinned { return completionHandler(.useCredential, URLCredential(trust: trust)) }
        lastRejected = fingerprint
        completionHandler(.cancelAuthenticationChallenge, nil)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    static func leafFingerprint(_ trust: SecTrust) -> String? {
        guard let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate], let leaf = chain.first else { return nil }
        return SHA256.hash(data: SecCertificateCopyData(leaf) as Data).map { String(format: "%02X", $0) }.joined(separator: ":")
    }
}

/// Client for EzyOpn's web app API. The app password opens a session (a cookie valid 7 days,
/// kept only in memory); when it expires the client logs in again by itself.
actor EzyOpnAPI {
    private var base = ""
    private var password = ""
    private var session = EzyOpnAPI.makeSession()
    private var login: Task<Void, Error>?
    /// EzyOpn locks logins after five wrong passwords: after one refusal, wait for new settings.
    private var refused = false

    private static func makeSession() -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.waitsForConnectivity = false
        return URLSession(configuration: cfg, delegate: CertificateTrust.shared, delegateQueue: nil)
    }

    /// "192.168.1.5" → "https://192.168.1.5:8787"
    static func normalizedBase(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "" }
        if !text.contains("://") { text = "https://" + text }
        guard var c = URLComponents(string: text), c.host?.isEmpty == false else { return text }
        if c.port == nil { c.port = 8787 }
        c.path = ""
        c.query = nil
        c.fragment = nil
        c.user = nil
        c.password = nil
        return c.string ?? text
    }

    func configure(base: String, password: String) {
        self.base = Self.normalizedBase(base)
        self.password = password
        refused = false
        login?.cancel()
        login = nil
        session.invalidateAndCancel()
        session = Self.makeSession()
    }

    func get(_ path: String, _ query: [String: String] = [:]) async throws -> JSON {
        try await authorized { try await self.send(path, query: query, body: nil, timeout: 60) }
    }

    /// Changes can take a while: OPNsense reloads its rules before EzyOpn answers.
    @discardableResult
    func post(_ path: String, _ body: [String: Any] = [:]) async throws -> JSON {
        let data = try JSONSerialization.data(withJSONObject: body)
        return try await authorized { try await self.send(path, query: [:], body: data, timeout: 200) }
    }

    private func authorized(_ call: () async throws -> JSON) async throws -> JSON {
        guard !base.isEmpty, !password.isEmpty else { throw APIError.notConfigured }
        do {
            return try await call()
        } catch APIError.server(401, _) {
            try await logIn()
            return try await call()
        }
    }

    /// One login at a time, shared by the calls waiting for it.
    private func logIn() async throws {
        if refused { throw APIError.wrongPassword }
        if let login { return try await login.value }
        let body = try JSONSerialization.data(withJSONObject: ["password": password])
        let task = Task { _ = try await self.send("/api/login", query: [:], body: body, timeout: 30) }
        login = task
        defer { if login == task { login = nil } }
        do {
            try await task.value
        } catch APIError.server(401, _) {
            if login == task { refused = true }
            throw APIError.wrongPassword
        }
    }

    private func send(_ path: String, query: [String: String], body: Data?, timeout: TimeInterval) async throws -> JSON {
        guard var c = URLComponents(string: base) else { throw APIError.invalidURL }
        guard c.scheme?.lowercased() == "https" else { throw APIError.insecureURL }
        c.path = path
        if !query.isEmpty { c.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
        guard c.host?.isEmpty == false, let url = c.url else { throw APIError.invalidURL }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let data: Data, response: URLResponse
        CertificateTrust.shared.lastRejected = nil
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            if let fingerprint = CertificateTrust.shared.lastRejected { throw APIError.untrustedCertificate(fingerprint) }
            // A denied Local Network permission looks like "no connection"
            if error.code == .notConnectedToInternet { throw APIError.localNetworkDenied }
            throw error
        }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = try? JSON(data: data)
        guard (200..<300).contains(code) else {
            if code == 401, let json, json["password_set"].exists, !json["password_set"].bool { throw APIError.noPassword }
            throw APIError.server(code, json?["error"].string ?? "")
        }
        guard let json else { throw APIError.badResponse }
        return json
    }
}
