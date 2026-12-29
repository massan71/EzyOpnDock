import SwiftUI

enum SidebarItem: String, CaseIterable, Identifiable {
    case overview = "Panoramica", alarms = "Allarmi", devices = "Dispositivi", traffic = "Traffico", line = "Linea"
    case people = "Persone e modalità", rules = "Regole", filters = "Filtri", protection = "Protezione", trap = "Trappola", wifi = "Wi-Fi e switch", status = "Stato"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .overview: return tr("Panoramica")
        case .alarms: return tr("Allarmi")
        case .devices: return tr("Dispositivi")
        case .traffic: return tr("Traffico")
        case .line: return tr("Linea")
        case .people: return tr("Persone e modalità")
        case .rules: return tr("Regole")
        case .filters: return tr("Filtri")
        case .protection: return tr("Protezione")
        case .trap: return tr("Trappola")
        case .wifi: return tr("Wi-Fi e switch")
        case .status: return tr("Stato")
        }
    }
    var icon: String {
        switch self {
        case .overview: return "house"
        case .alarms: return "bell"
        case .devices: return "laptopcomputer.and.iphone"
        case .traffic: return "chart.bar"
        case .line: return "network"
        case .people: return "person.2"
        case .rules: return "list.bullet.rectangle"
        case .filters: return "line.3.horizontal.decrease.circle"
        case .protection: return "shield"
        case .trap: return "scope"
        case .wifi: return "wifi.router"
        case .status: return "stethoscope"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var store: Store
    @State private var selection: SidebarItem? = .overview

    private var items: [SidebarItem] { SidebarItem.allCases.filter {
        switch $0 {
        case .wifi: return store.has("omada")
        case .trap: return store.caps["trap"].exists // EzyOpn 0.55 or later, trap installed or not
        default: return true
        }
    } }

    private func badge(_ item: SidebarItem) -> Int {
        switch item {
        case .alarms: return store.openAlarmCount
        case .trap: return store.openAlarms.filter { $0.kind == "trap" }.count
        case .rules: return store.caps["proposals"].int ?? 0
        case .status: return store.home["broken"].array.count
        default: return 0
        }
    }

    var body: some View {
        NavigationSplitView {
            List(items, selection: $selection) { item in
                Label(item.title, systemImage: item.icon).badge(badge(item)).tag(item)
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210)
        } detail: {
            VStack(spacing: 0) {
                if let error = store.errorMessage {
                    Banner(text: error, icon: "exclamationmark.triangle.fill", tint: .orange) {
                        if store.untrustedFingerprint != nil { SettingsLink { Text("Controlla…") } }
                    }
                }
                if let outcome = store.outcome {
                    Banner(text: outcome.text, icon: outcome.failed ? "xmark.octagon.fill" : "checkmark.circle.fill", tint: outcome.failed ? .red : .green) {
                        Button { store.outcome = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                            .buttonStyle(.borderless).help("Chiudi")
                    }
                    .task(id: outcome.id) {
                        guard !outcome.failed else { return }
                        try? await Task.sleep(for: .seconds(6))
                        if store.outcome?.id == outcome.id { store.outcome = nil }
                    }
                }
                if !store.isConfigured {
                    ContentUnavailableView {
                        Label("Collega EzyOpn", systemImage: "shield")
                    } description: {
                        Text("Inserisci l'indirizzo di EzyOpn e la password con cui entri dal browser.")
                    } actions: {
                        SettingsLink { Text("Apri le Impostazioni") }.buttonStyle(.borderedProminent)
                    }
                } else if !store.home.exists {
                    if store.isLoading { ProgressView("Mi collego a EzyOpn…").frame(maxWidth: .infinity, maxHeight: .infinity) }
                    else { ContentUnavailableView("Nessun dato", systemImage: "wifi.slash", description: Text("Riprova con ⌘R.")) }
                } else {
                    section
                }
            }
            .navigationTitle(selection?.title ?? "EzyOpn")
            .navigationSubtitle(store.lastUpdated.map { tr("Aggiornato alle \(Fmt.time($0))") } ?? "")
            .toolbar {
                ToolbarItemGroup {
                    if store.working > 0 { ProgressView().controlSize(.small).help("Invio la modifica") }
                    Button { store.manualRefresh() } label: { Label("Aggiorna", systemImage: "arrow.clockwise") }
                        .help("Aggiorna (⌘R)").disabled(store.isLoading)
                    Button { if let url = store.webURL() { NSWorkspace.shared.open(url) } } label: { Label("Apri nel browser", systemImage: "safari") }
                        .help("Apri l'app web di EzyOpn").disabled(!store.isConfigured)
                    SettingsLink { Label("Impostazioni", systemImage: "gearshape") }
                }
            }
        }
        .onChange(of: store.requestedSection, initial: true) { _, wanted in
            guard let wanted else { return }
            selection = wanted
            store.requestedSection = nil
        }
    }

    @ViewBuilder private var section: some View {
        switch selection ?? .overview {
        case .overview: OverviewView()
        case .alarms: AlarmsView()
        case .devices: DevicesView()
        case .traffic: TrafficView()
        case .line: LineView()
        case .people: PeopleView()
        case .rules: RulesView()
        case .filters: FiltersView()
        case .protection: ProtectionView()
        case .trap: TrapView()
        case .wifi: WiFiView()
        case .status: StatusView()
        }
    }
}

struct Banner<Trailing: View>: View {
    let text: String
    let icon: String
    let tint: Color
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .top) {
            Image(systemName: icon).foregroundStyle(tint)
            Text(text).font(.callout).textSelection(.enabled)
            Spacer()
            trailing
        }
        .padding(10)
        .background(tint.opacity(0.12))
    }
}

// MARK: - Panoramica

struct OverviewView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let home = store.home, fw = home["status"]["firewall"], line = home["line"]
        Section_ {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                StatTile(value: store.firewallDown ? tr("Non collegato") : tr("Collegato"), title: "OPNsense", icon: "flame", tint: store.firewallDown ? .red : .green)
                if store.has("line") {
                    StatTile(value: store.lineDown ? tr("Non funziona") : line["ms"].double.map { "\(Fmt.number($0)) ms" } ?? tr("In attesa"), title: "Internet", icon: "network",
                             tint: store.lineDown ? .red : .primary) { store.requestedSection = .line }
                }
                StatTile(value: "\(store.openAlarmCount)", title: "Allarmi da vedere", icon: "bell", tint: store.openAlarmCount > 0 ? .orange : .green) { store.requestedSection = .alarms }
                StatTile(value: tr("\(store.onlineCount) di \(store.devices.count)"), title: "Dispositivi in rete", icon: "laptopcomputer.and.iphone") { store.requestedSection = .devices }
                if store.has("phone") {
                    let s = home["phone"]["state"].text
                    StatTile(value: phoneState(s), title: "Telefono", icon: "phone", tint: s == "bad" ? .red : .primary) { store.requestedSection = .line }
                }
            }
            if !home["broken"].array.isEmpty {
                Label("Non funziona: \(home["broken"].array.map { fromServer($0.text) }.joined(separator: ", "))", systemImage: "stethoscope").foregroundStyle(.red)
            }
            if let error = fw["error"].string { Label(fromServer(error), systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }

            if store.has("traffic") {
                Card(title: "Traffico delle ultime 24 ore", icon: "chart.bar") {
                    Text("\(Fmt.bytes(home["traffic"]["down"].double ?? 0)) scaricati · \(Fmt.bytes(home["traffic"]["up"].double ?? 0)) inviati").font(.callout).foregroundStyle(.secondary)
                    TrafficChart(hours: TrafficHour.list(home["traffic"]))
                }
            }
            if !store.openAlarms.isEmpty {
                Card(title: "Ultimi allarmi", icon: "bell") {
                    ForEach(store.openAlarms.prefix(4)) { AlarmRow(alarm: $0) }
                }
            }
            if !store.heldDevices.isEmpty {
                Card(title: "In pausa o bloccati", icon: "pause.circle") {
                    ForEach(store.heldDevices) { d in
                        HStack {
                            VStack(alignment: .leading) { Text(d.name); Text(d.status).font(.caption).foregroundStyle(.secondary) }
                            Spacer()
                            Button("Libera") { Task { await store.hold(d.mac, nil) } }
                        }
                    }
                }
            }
            if let brief = home["brief"]["text"].string, !brief.isEmpty {
                Card(title: "Riepilogo del mattino", icon: "sun.max") { Text(brief).textSelection(.enabled) }
            }
            HStack(spacing: 14) {
                if let up = fw["uptime"].string { Text("Acceso da \(up)") }
                if let m = fw["mem_usage"].double { Text("Memoria \(Fmt.number(m, digits: 0))%") }
                if let l = fw["loadavg"].string { Text("Carico \(l)") }
            }
            .font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Allarmi

struct AlarmRow: View {
    @EnvironmentObject var store: Store
    let alarm: Alarm
    @State private var block: BlockTarget?
    @State private var address: AddressTarget?

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: alarm.icon).font(.title3).foregroundStyle(alarm.handled ? .gray : (alarm.isSerious ? .red : .orange)).frame(width: 26)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(alarm.deviceName.isEmpty ? alarm.title : alarm.deviceName).font(.headline)
                    if alarm.hold != nil { Text(alarm.hold == "block" ? tr("bloccato") : tr("in pausa")).font(.caption2).padding(.horizontal, 5).background(Capsule().fill(.orange.opacity(0.2))) }
                }
                Text(fromServer(alarm.message)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                Text(alarm.deviceName.isEmpty ? Fmt.relative(alarm.date) : "\(alarm.title) · \(Fmt.relative(alarm.date))").font(.caption).foregroundStyle(.secondary).help(Fmt.dateTime(alarm.date))
            }
            Spacer(minLength: 8)
            if !alarm.handled { Button("Gestito") { Task { await store.markHandled(alarm) } }.help("L'hai visto: esce dall'elenco da vedere") }
            Menu { actions } label: { Image(systemName: "ellipsis.circle") }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Altre azioni")
        }
        .contextMenu { actions }
        .confirmBlock($block, store: store)
        .confirmBlockAddress($address)
    }

    @ViewBuilder private var actions: some View {
        if !alarm.mac.isEmpty {
            if alarm.quarantined { Button("Accetta in rete", systemImage: "checkmark.seal") { Task { await store.accept(alarm.mac) } } }
            DeviceActions(mac: alarm.mac, name: alarm.deviceName, held: alarm.hold != nil, untouchable: alarm.untouchable) { block = BlockTarget(mac: alarm.mac, name: alarm.deviceName) }
        }
        if alarm.kind == "trap" { Button("Apri la trappola", systemImage: "scope") { store.requestedSection = .trap } }
        if alarm.ip != nil { Button("Blocca l'indirizzo…", systemImage: "network.slash") { address = AddressTarget(ip: alarm.ip ?? "", mac: alarm.mac) }.disabled(!store.hasControl) }
        Divider()
        if alarm.canMute { Button("Ignora sempre", systemImage: "bell.slash") { Task { await store.mute(alarm) } } }
        Button("Copia") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString([Fmt.dateTime(alarm.date), alarm.deviceName, alarm.message].filter { !$0.isEmpty }.joined(separator: " · "), forType: .string)
        }
    }
}

struct AlarmsView: View {
    @EnvironmentObject var store: Store
    @State private var showHandled = false
    @State private var search = ""
    @State private var askAll = false

    private var list: [Alarm] {
        store.alarms.filter { $0.handled == showHandled && (search.isEmpty || [$0.message, $0.deviceName, $0.title].contains { $0.localizedCaseInsensitiveContains(search) }) }
            .sorted { $0.date > $1.date }
    }

    var body: some View {
        List(list) { AlarmRow(alarm: $0).padding(.vertical, 4) }
            .overlay {
                if list.isEmpty {
                    if !search.isEmpty { ContentUnavailableView.search(text: search) }
                    else { ContentUnavailableView(showHandled ? "Nessun allarme gestito" : "Tutto tranquillo", systemImage: "checkmark.shield", description: Text(showHandled ? "" : tr("Non c'è nulla da vedere."))) }
                }
            }
            .searchable(text: $search, prompt: "Cerca negli allarmi")
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    Picker("Mostra", selection: $showHandled) { Text("Da vedere").tag(false); Text("Gestiti").tag(true) }.pickerStyle(.segmented)
                }
                ToolbarItem {
                    Button("Gestiti tutti", systemImage: "checkmark.circle") { askAll = true }.disabled(store.openAlarms.isEmpty)
                }
            }
            .confirmationDialog("Segnare come gestiti \(store.openAlarms.count) allarmi?", isPresented: $askAll) {
                Button("Segna tutti") { Task { await store.markAllHandled() } }
                Button("Annulla", role: .cancel) {}
            }
    }
}
