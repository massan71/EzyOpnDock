import Foundation

/// A tolerant view on EzyOpn's JSON: a missing or odd field is nil, never an error, so the app
/// keeps working with server versions that add or drop fields.
struct JSON {
    let raw: Any?

    init(_ raw: Any?) { self.raw = raw is NSNull ? nil : raw }
    init(data: Data) throws { self.init(try JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)) }

    subscript(_ key: String) -> JSON { JSON((raw as? [String: Any])?[key]) }
    var exists: Bool { raw != nil }
    var array: [JSON] { (raw as? [Any])?.map(JSON.init) ?? [] }
    var dictionary: [String: JSON] { (raw as? [String: Any])?.mapValues(JSON.init) ?? [:] }
    var string: String? { raw as? String }
    /// The text, "" when missing
    var text: String { string ?? "" }
    var double: Double? { (raw as? NSNumber)?.doubleValue }
    var int: Int? { (raw as? NSNumber)?.intValue }
    /// True for `true` and for SQLite's 1
    var bool: Bool { (raw as? NSNumber)?.boolValue ?? false }
    /// Unix time in seconds
    var date: Date? { double.flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil } }
}

private func firstNonEmpty(_ values: String...) -> String? { values.first { !$0.isEmpty } }

struct Device: Identifiable, Hashable {
    enum Hold: String { case pause, block, slow }

    var mac, ip, name, vendor, network, note: String
    var customName, reportedName: String
    var online, quarantined, untouchable, bittorrentOK, randomMAC: Bool
    var hold: Hold?
    var holdUntil: Date?
    var blocked: Int
    var firstSeen, lastSeen: Date?
    var id: String { mac }

    init(_ j: JSON) {
        mac = j["mac"].text
        ip = j["ip"].text
        customName = j["custom_name"].text
        reportedName = j["name"].text
        vendor = j["vendor"].text
        network = j["interface"].text
        note = j["note"].text
        name = firstNonEmpty(customName, reportedName, j["guess"].text, vendor, ip, mac) ?? tr("Dispositivo")
        online = j["online"].bool
        quarantined = j["quarantine"].bool
        untouchable = j["safe"].bool
        bittorrentOK = j["p2p"].bool
        randomMAC = j["random_mac"].bool
        hold = j["hold"].string.flatMap(Hold.init)
        holdUntil = j["hold_until"].date
        blocked = j["blocked"].int ?? 0
        firstSeen = j["first_seen"].date
        lastSeen = j["last_seen"].date
    }

    var status: String {
        let until = holdUntil.map(Fmt.time)
        switch hold {
        case .pause: return until.map { tr("In pausa fino alle \($0)") } ?? tr("In pausa")
        case .block: return tr("Bloccato")
        case .slow: return until.map { tr("Linea lenta fino alle \($0)") } ?? tr("Linea lenta")
        case nil: return quarantined ? tr("In quarantena") : (online ? tr("In rete") : tr("Spento"))
        }
    }

    func matches(_ query: String) -> Bool {
        query.isEmpty || [name, reportedName, ip, mac, vendor, network, note].contains { $0.localizedCaseInsensitiveContains(query) }
    }
}

struct Alarm: Identifiable, Hashable {
    var id: Int
    var date: Date
    var kind, message, mac, deviceName: String
    var handled, canMute, quarantined, untouchable: Bool
    var hold: String?
    /// Internet address and site the alarm is about, when it has them
    var ip, site: String?

    init?(_ j: JSON) {
        guard let id = j["id"].int, let date = j["ts"].date else { return nil }
        self.id = id
        self.date = date
        kind = j["kind"].text
        message = j["message"].text
        mac = j["mac"].text
        deviceName = mac.isEmpty ? "" : firstNonEmpty(j["custom_name"].text, j["name"].text, j["guess"].text, j["vendor"].text, j["ip"].text, mac) ?? ""
        handled = j["handled"].bool
        canMute = !j["mute"].text.isEmpty
        quarantined = j["quarantine"].bool
        untouchable = j["safe"].bool
        hold = j["hold"].string
        ip = j["about"]["ip"].string
        site = j["about"]["site"].string
    }

    var title: String { tr(Self.titles[kind] ?? "Avviso") }
    var icon: String { Self.icons[kind] ?? "bell.fill" }
    var isSerious: Bool { ["threat", "trap", "firewall", "port", "health", "phone", "line"].contains(kind) }

    private static let titles: [String: LocalizedStringResource] = [
        "new_device": "Dispositivo nuovo",
        "blocks": "Molti blocchi insoliti",
        "upload": "Invio di dati insolito",
        "line": "Interruzione di Internet",
        "firewall": "OPNsense",
        "threat": "Protezione",
        "strange": "Attività insolita",
        "offline": "Dispositivo sparito o tornato",
        "plan": "Limite dati",
        "port": "Nuova porta aperta",
        "site": "Avviso sui siti",
        "vpn": "VPN",
        "health": "Funzione di EzyOpn ferma",
        "phone": "Linea telefonica",
        "wifi": "Rete di casa",
        "trap": "Trappola",
    ]
    private static let icons = [
        "new_device": "laptopcomputer.and.iphone", "blocks": "hand.raised.fill", "upload": "arrow.up.circle.fill", "line": "wifi.exclamationmark",
        "firewall": "flame.fill", "threat": "exclamationmark.shield.fill", "strange": "eye.fill", "offline": "powerplug", "plan": "chart.pie.fill",
        "trap": "scope", "port": "door.left.hand.open", "site": "globe", "vpn": "lock.shield.fill", "health": "stethoscope", "phone": "phone.down.fill", "wifi": "wifi.router.fill",
    ]
}

/// One hour of traffic, for the charts
struct TrafficHour: Identifiable {
    var date: Date
    var down, up: Double
    var id: Date { date }

    static func list(_ traffic: JSON) -> [TrafficHour] {
        traffic["hours"].array.compactMap { h in
            h["t"].date.map { TrafficHour(date: $0, down: h["down"].double ?? 0, up: h["up"].double ?? 0) }
        }
    }
}

enum Fmt {
    /// The language of the app with the region of the Mac
    static let locale = Locale(identifier: AppLanguage.running + "_" + (Locale.current.region?.identifier ?? "IT"))
    private static let byteStyle = ByteCountFormatStyle(style: .decimal, spellsOutZero: false, locale: locale)
    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        f.locale = locale
        return f
    }()

    static func bytes(_ v: Double) -> String { v < 1 ? "0" : Int64(v).formatted(byteStyle) }
    static func megabits(_ bitsPerSecond: Double) -> String { "\((bitsPerSecond / 1e6).formatted(.number.precision(.fractionLength(0...1)).locale(locale))) Mbit/s" }
    static func relative(_ d: Date) -> String { abs(d.timeIntervalSinceNow) < 5 ? tr("adesso") : relativeFormatter.localizedString(for: d, relativeTo: Date()) }
    static func dateTime(_ d: Date) -> String { d.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(locale)) }
    static func time(_ d: Date) -> String {
        Calendar.current.isDateInToday(d) ? d.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(locale)) : dateTime(d)
    }
    static func number(_ v: Double, digits: Int = 1) -> String { v.formatted(.number.precision(.fractionLength(0...digits)).locale(locale)) }
    static func minutes(_ m: Int) -> String { m < 60 ? "\(m) min" : (m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min") }
}
