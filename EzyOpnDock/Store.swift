import AppKit
import Combine
import os
import SwiftUI
import UserNotifications

enum SettingsKey {
    static let baseURL = "baseURL"
    static let pinned = "pinnedFingerprint"
    static let refreshSeconds = "refreshSeconds"
    static let notify = "notify"
    static let lastAlarm = "lastAlarmID"
    static let showMenuBar = "showMenuBar"
    static let menuBarShowsCount = "menuBarShowsCount"
    static let showDockIcon = "showDockIcon"
}

/// Pages of EzyOpn loaded only when a section shows them.
enum Page: String {
    case rules, proposals, people, filters, security, protection, health, line, phone, omada, traffic, update, opnsense, trap, knocks
    var path: String { "/api/" + rawValue }
    /// These answer only once changes are enabled in EzyOpn
    var needsControl: Bool { [.rules, .filters, .protection, .opnsense].contains(self) }
}

@MainActor
final class Store: ObservableObject {
    static let shared = Store()
    nonisolated static let log = Logger(subsystem: "local.ezyopndock.app", category: "store")

    @Published var baseURL: String { didSet { defaults.set(baseURL, forKey: SettingsKey.baseURL) } }
    @Published private(set) var password: String
    @Published private(set) var pinnedFingerprint: String?
    @Published private(set) var untrustedFingerprint: String?
    @Published var refreshSeconds: Int { didSet { defaults.set(refreshSeconds, forKey: SettingsKey.refreshSeconds); schedule() } }
    @Published var notify: Bool { didSet { defaults.set(notify, forKey: SettingsKey.notify); if notify { askNotificationPermission() } } }
    @Published var menuBarShowsCount: Bool { didSet { defaults.set(menuBarShowsCount, forKey: SettingsKey.menuBarShowsCount) } }

    @Published private(set) var home = JSON(nil)
    @Published private(set) var caps = JSON(nil)
    @Published private(set) var devices: [Device] = []
    @Published private(set) var alarms: [Alarm] = []
    @Published private(set) var pages: [Page: JSON] = [:]
    @Published private(set) var pageErrors: [Page: String] = [:]

    /// Choices of the trap section, part of what is asked to EzyOpn
    @Published var trapShowsAll = false { didSet { Task { await load(.trap) } } }
    @Published var knocksWeek = false { didSet { Task { await load(.knocks) } } }

    @Published private(set) var isLoading = false
    @Published private(set) var lastUpdated: Date?
    @Published var errorMessage: String?
    /// Outcome of the last command
    @Published var outcome: Outcome?
    @Published private(set) var working = 0
    @Published var requestedSection: SidebarItem?

    struct Outcome: Identifiable, Equatable {
        let id = UUID()
        var text: String
        var failed: Bool
    }

    let api = EzyOpnAPI()
    private let defaults = UserDefaults.standard
    private var timer: Timer?
    private var visible: [Page: Int] = [:]
    private var wasLineDown: Bool?
    private var wasFirewallDown: Bool?
    /// Grows when the server changes, so answers from the old one are dropped
    private var generation = 0

    private init() {
        baseURL = defaults.string(forKey: SettingsKey.baseURL) ?? ""
        pinnedFingerprint = defaults.string(forKey: SettingsKey.pinned)
        refreshSeconds = max(15, defaults.object(forKey: SettingsKey.refreshSeconds) as? Int ?? 60)
        notify = defaults.object(forKey: SettingsKey.notify) as? Bool ?? true
        menuBarShowsCount = defaults.object(forKey: SettingsKey.menuBarShowsCount) as? Bool ?? true
        #if DEBUG
        password = ProcessInfo.processInfo.environment["EZYOPN_DEMO_PASSWORD"] ?? Keychain.load()
        #else
        password = Keychain.load()
        #endif
        CertificateTrust.shared.pinned = pinnedFingerprint
    }

    // MARK: Derived

    var isConfigured: Bool { !baseURL.isEmpty && !password.isEmpty }
    var openAlarms: [Alarm] { alarms.filter { !$0.handled } }
    /// The alarm list is capped by the server; the home page has the full count
    var openAlarmCount: Int { max(openAlarms.count, home["alarms"].int ?? 0) }
    var hasControl: Bool { caps["control"].bool && caps["control_error"].string == nil }
    var firewallDown: Bool { home.exists && !home["status"]["firewall"]["connected"].bool }
    var lineDown: Bool { home["line"]["down"].bool }
    var onlineCount: Int { devices.filter(\.online).count }
    var heldDevices: [Device] { devices.filter { $0.hold != nil } }
    var unreachable: Bool { isConfigured && errorMessage != nil && !isLoading }
    func has(_ feature: String) -> Bool { caps[feature].bool }
    func device(_ mac: String) -> Device? { devices.first { $0.mac == mac } }
    func webURL(_ page: String = "") -> URL? { URL(string: baseURL + "/" + (page.isEmpty ? "" : "#" + page)) }

    // MARK: Lifecycle

    func start() {
        guard isConfigured else { return }
        Task {
            await api.configure(base: baseURL, password: password)
            await refresh()
        }
        schedule()
        if notify { askNotificationPermission() }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(5)) // the network needs a moment after wake
                await Store.shared.refresh()
            }
        }
    }

    private func schedule() {
        timer?.invalidate()
        guard isConfigured else { return }
        timer = Timer.scheduledTimer(withTimeInterval: TimeInterval(refreshSeconds), repeats: true) { _ in
            Task { @MainActor in await Store.shared.refresh() }
        }
        timer?.tolerance = 5
    }

    /// Saves the connection and tries it. Returns the error, or nil when it works.
    func connect(url: String, password newPassword: String) async -> String? {
        let base = EzyOpnAPI.normalizedBase(url)
        if base != baseURL {
            pinnedFingerprint = nil
            CertificateTrust.shared.pinned = nil
            defaults.removeObject(forKey: SettingsKey.pinned)
            defaults.removeObject(forKey: SettingsKey.lastAlarm)
        }
        generation += 1
        baseURL = base
        password = newPassword
        Keychain.save(newPassword)
        untrustedFingerprint = nil
        errorMessage = nil
        home = JSON(nil); caps = JSON(nil); devices = []; alarms = []; pages = [:]; pageErrors = [:]
        lastUpdated = nil; wasLineDown = nil; wasFirewallDown = nil
        await api.configure(base: base, password: newPassword)
        isLoading = false
        schedule()
        await refresh()
        return errorMessage
    }

    func trustPresentedCertificate() async -> String? {
        guard let fingerprint = untrustedFingerprint else { return nil }
        pinnedFingerprint = fingerprint
        defaults.set(fingerprint, forKey: SettingsKey.pinned)
        CertificateTrust.shared.pinned = fingerprint
        untrustedFingerprint = nil
        errorMessage = nil
        await refresh()
        return errorMessage
    }

    func forgetCertificate() {
        pinnedFingerprint = nil
        defaults.removeObject(forKey: SettingsKey.pinned)
        CertificateTrust.shared.pinned = nil
        Task { await api.configure(base: baseURL, password: password) } // closes the open connections too
    }

    // MARK: Reading

    func manualRefresh() { Task { await refresh() } }

    func refresh() async {
        guard isConfigured, !isLoading else { return }
        isLoading = true
        let mine = generation
        defer { if mine == generation { isLoading = false } }
        do {
            async let h = api.get("/api/home")
            async let c = api.get("/api/caps")
            async let d = api.get("/api/devices")
            async let a = api.get("/api/alarms")
            let (newHome, newCaps, newDevices, newAlarms) = try await (h, c, d, a)
            guard mine == generation else { return }
            home = newHome
            caps = newCaps
            devices = newDevices.array.map(Device.init)
            alarms = newAlarms.array.compactMap(Alarm.init)
            lastUpdated = Date()
            errorMessage = nil
            untrustedFingerprint = nil
            notifyChanges()
        } catch {
            guard mine == generation else { return }
            report(error)
        }
        updateBadge()
        guard errorMessage == nil else { return }
        for page in visible.filter({ $0.value > 0 }).keys { await load(page) }
    }

    private func report(_ error: Error) {
        if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
        if case APIError.untrustedCertificate(let fingerprint) = error { untrustedFingerprint = fingerprint }
        errorMessage = (error as? APIError)?.errorDescription ?? tr("EzyOpn non risponde: \(error.localizedDescription)")
        Self.log.error("refresh: \(self.errorMessage ?? "", privacy: .public)")
    }

    func load(_ page: Page) async {
        guard isConfigured else { return }
        if page.needsControl && caps.exists && !caps["control"].bool {
            pageErrors[page] = tr("Le modifiche non sono attive in EzyOpn. Nel container esegui: ezyopn --enable-control")
            return
        }
        let mine = generation
        do {
            let query = query(page)
            let answer = try await api.get(page.path, query)
            guard mine == generation, query == self.query(page) else { return }
            pages[page] = answer
            pageErrors[page] = nil
        } catch {
            guard mine == generation, !(error is CancellationError), (error as? URLError)?.code != .cancelled else { return }
            pageErrors[page] = error.localizedDescription
        }
    }

    private func query(_ page: Page) -> [String: String] {
        switch page {
        case .trap: return trapShowsAll ? ["all": "1"] : [:]
        case .knocks: return ["range": knocksWeek ? "week" : "day"]
        default: return [:]
        }
    }

    /// Views register the pages they show, so only those follow the refresh.
    func show(_ page: Page) { visible[page, default: 0] += 1 }
    func hide(_ page: Page) { visible[page, default: 1] -= 1 }

    // MARK: Commands

    /// Sends a change, tells how it went, and reloads what it may have touched.
    @discardableResult
    func run(_ path: String, _ body: [String: Any] = [:], done: LocalizedStringResource, reload: [Page] = []) async -> Bool {
        working += 1
        defer { working -= 1 }
        do {
            let answer = try await api.post(path, body)
            outcome = Outcome(text: answer["message"].string.map(fromServer) ?? tr(done), failed: false)
            await refreshAfterChange()
            for page in reload where visible[page, default: 0] == 0 { await load(page) }
            return true
        } catch {
            outcome = Outcome(text: error.localizedDescription, failed: true)
            for page in reload { await load(page) } // switches go back to the real state
            return false
        }
    }

    /// A refresh already running may have read the state from before the change: wait, then read again.
    private func refreshAfterChange() async {
        while isLoading { try? await Task.sleep(for: .milliseconds(100)) }
        await refresh()
    }

    func hold(_ mac: String, _ mode: Device.Hold?, minutes: Int? = nil) async {
        var body: [String: Any] = ["mac": mac, "mode": mode?.rawValue ?? NSNull()]
        if let minutes { body["minutes"] = minutes }
        await run("/api/hold", body, done: "Fatto")
    }

    /// Returns the name of the service when EzyOpn blocked nothing and wants a second confirmation.
    func blockAddress(_ target: AddressTarget, sure: Bool) async -> String? {
        working += 1
        defer { working -= 1 }
        var body: [String: Any] = ["ip": target.ip, "on": true]
        if !target.mac.isEmpty { body["mac"] = target.mac }
        if sure { body["sure"] = true }
        do {
            let answer = try await api.post("/api/protection/block", body)
            if let service = answer["ask"].string { return service }
            outcome = Outcome(text: tr("Indirizzo bloccato"), failed: false)
            await refreshAfterChange()
        } catch { outcome = Outcome(text: error.localizedDescription, failed: true) }
        return nil
    }

    func accept(_ mac: String) async { await run("/api/accept", ["mac": mac], done: "Dispositivo accettato") }
    func markHandled(_ alarm: Alarm) async { await run("/api/alarm", ["id": alarm.id], done: "Allarme gestito") }
    func mute(_ alarm: Alarm) async { await run("/api/mute", ["id": alarm.id], done: "Questo avviso non tornerà più per questo dispositivo") }

    func markAllHandled() async {
        working += 1
        defer { working -= 1 }
        let list = openAlarms
        do {
            for a in list { try await api.post("/api/alarm", ["id": a.id]) }
            outcome = Outcome(text: list.count == 1 ? tr("1 allarme gestito") : tr("\(list.count) allarmi gestiti"), failed: false)
        } catch { outcome = Outcome(text: error.localizedDescription, failed: true) }
        await refreshAfterChange()
    }

    /// Turns one filter on or off. The server wants the whole list, so it starts from the current one.
    func setFilter(scope: String, category: String, on: Bool) async {
        do {
            let now = try await api.get(Page.filters.path)
            var list = now["scopes"].array.first { $0["scope"].text == scope }?["on"].array.compactMap(\.string) ?? []
            list.removeAll { $0 == category }
            if on { list.append(category) }
            await run("/api/filters", ["scope": scope, "on": list], done: "Filtri salvati: OPNsense li applica tra poco", reload: [.filters])
        } catch { outcome = Outcome(text: error.localizedDescription, failed: true) }
    }

    // MARK: Badge and notifications

    private func updateBadge() {
        let tile = NSApp.dockTile
        if unreachableNow || firewallDown || lineDown { tile.badgeLabel = "!" } else { tile.badgeLabel = openAlarmCount > 0 ? "\(openAlarmCount)" : nil }
    }
    private var unreachableNow: Bool { isConfigured && errorMessage != nil }

    private var canNotify: Bool { Bundle.main.bundleIdentifier != nil }

    private func askNotificationPermission() {
        guard canNotify else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    private func notifyChanges() {
        let newest = alarms.map(\.id).max() ?? 0
        let last = defaults.object(forKey: SettingsKey.lastAlarm) as? Int
        defaults.set(newest, forKey: SettingsKey.lastAlarm)
        defer { wasLineDown = lineDown; wasFirewallDown = firewallDown }
        guard notify else { return }
        // The first time everything is old; a lower id means a new database
        if let last, newest > last {
            let fresh = openAlarms.filter { $0.id > last && !($0.kind == "line" && wasLineDown == true) }
            if fresh.count > 4 {
                post(id: "alarms-\(newest)", title: tr("\(fresh.count) allarmi nuovi"), body: tr("Aprili in EzyOpnDock."))
            } else {
                for a in fresh {
                    // As EzyOpn does: visited sites and the device stay out of notifications
                    a.kind == "site" ? post(id: "alarm-\(a.id)", title: a.title, body: tr("C'è un avviso sui siti."))
                                     : post(id: "alarm-\(a.id)", title: a.title, body: a.deviceName.isEmpty || a.message.contains(a.deviceName) ? fromServer(a.message) : "\(a.deviceName). \(fromServer(a.message))")
                }
            }
        }
        if let was = wasLineDown, was != lineDown {
            post(id: "line", title: lineDown ? tr("Internet non funziona") : tr("Internet è tornato"), body: lineDown ? tr("EzyOpn non riesce a uscire sulla linea.") : tr("La linea risponde di nuovo."))
        }
        if let was = wasFirewallDown, was != firewallDown {
            post(id: "firewall", title: firewallDown ? tr("OPNsense non risponde") : tr("OPNsense è di nuovo collegato"), body: home["status"]["firewall"]["error"].string ?? "")
        }
    }

    private func post(id: String, title: String, body: String) {
        guard canNotify else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }
}
