import SwiftUI

struct DevicesView: View {
    @EnvironmentObject var store: Store
    @State private var search = ""
    @State private var filter = Filter.all
    @State private var selection: Device.ID?
    @State private var detail: BlockTarget?
    @State private var block: BlockTarget?
    @State private var order = [KeyPathComparator(\Device.name, comparator: .localizedStandard)]

    enum Filter: String, CaseIterable { case all, online, held
        var title: LocalizedStringKey {
            switch self {
            case .all: return "Tutti"
            case .online: return "In rete"
            case .held: return "Fermati"
            }
        }
    }

    private var list: [Device] {
        store.devices.filter { d in
            d.matches(search) && (filter == .all || (filter == .online ? d.online : d.hold != nil || d.quarantined))
        }
        .sorted(using: order)
    }

    var body: some View {
        Table(list, selection: $selection, sortOrder: $order) {
            TableColumn("Nome", value: \.name) { d in
                HStack(spacing: 6) {
                    Circle().fill(d.hold != nil || d.quarantined ? .orange : (d.online ? .green : .gray.opacity(0.4))).frame(width: 8, height: 8)
                    Text(d.name).lineLimit(1)
                    if d.untouchable { Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.secondary).help("Intoccabile") }
                }
            }
            .width(min: 160, ideal: 220)
            TableColumn("Stato", value: \.status) { Text($0.status).foregroundStyle($0.hold != nil || $0.quarantined ? .orange : .secondary) }.width(min: 90, ideal: 130)
            TableColumn("Indirizzo", value: \.ip, comparator: .localizedStandard) { Text($0.ip).monospacedDigit() }.width(min: 100, ideal: 120)
            TableColumn("Rete", value: \.network).width(min: 60, ideal: 90)
            TableColumn("Marca", value: \.vendor).width(min: 80, ideal: 140)
            TableColumn("Blocchi 24 h", value: \.blocked) { Text($0.blocked == 0 ? "" : "\($0.blocked)").monospacedDigit() }.width(min: 60, ideal: 80)
        }
        .contextMenu(forSelectionType: Device.ID.self) { macs in
            if let d = macs.first.flatMap(store.device) {
                Button("Dettagli…", systemImage: "info.circle") { detail = BlockTarget(mac: d.mac, name: d.name) }
                if d.quarantined { Button("Accetta in rete", systemImage: "checkmark.seal") { Task { await store.accept(d.mac) } } }
                DeviceActions(mac: d.mac, name: d.name, held: d.hold != nil, untouchable: d.untouchable) { block = BlockTarget(mac: d.mac, name: d.name) }
            }
        } primaryAction: { macs in
            if let d = macs.first.flatMap(store.device) { detail = BlockTarget(mac: d.mac, name: d.name) }
        }
        .overlay { if list.isEmpty { ContentUnavailableView("Nessun dispositivo", systemImage: "laptopcomputer.slash") } }
        .searchable(text: $search, prompt: "Nome, indirizzo, MAC, marca, rete")
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Picker("Mostra", selection: $filter) { ForEach(Filter.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
            }
            ToolbarItem {
                Button("Dettagli", systemImage: "info.circle") { if let d = selection.flatMap(store.device) { detail = BlockTarget(mac: d.mac, name: d.name) } }
                    .disabled(selection == nil).help("Anche con un doppio clic")
            }
        }
        .sheet(item: $detail) { DeviceDetailView(mac: $0.mac) }
        .confirmBlock($block, store: store)
    }
}

struct DeviceDetailView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let mac: String
    @State private var info = JSON(nil)
    @State private var traffic = JSON(nil)
    @State private var places = JSON(nil)
    @State private var error: String?
    @State private var name = ""
    @State private var note = ""
    @State private var block: BlockTarget?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let d = store.device(mac) {
                header(d).padding(16)
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if let error { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                        // The window banner is behind this sheet
                        if let o = store.outcome { Label(o.text, systemImage: o.failed ? "xmark.octagon.fill" : "checkmark.circle.fill").foregroundStyle(o.failed ? .red : .green) }
                        identity(d)
                        facts(d)
                        if traffic.exists {
                            Card(title: "Traffico delle ultime 24 ore", icon: "chart.bar") {
                                Text("\(Fmt.bytes(traffic["down"].double ?? 0)) scaricati · \(Fmt.bytes(traffic["up"].double ?? 0)) inviati").font(.callout).foregroundStyle(.secondary)
                                TrafficChart(hours: TrafficHour.list(traffic))
                            }
                        }
                        if !places["rows"].array.isEmpty { destinations }
                        if !info["destinations"].array.isEmpty { blocked }
                    }
                    .padding(16)
                }
            } else {
                ContentUnavailableView("Dispositivo non trovato", systemImage: "questionmark.circle")
            }
            Divider()
            HStack {
                WebLink(title: "Apri in EzyOpn", page: "device/" + mac)
                Spacer()
                Button("Chiudi") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(12)
        }
        .frame(width: 640, height: 680)
        .task {
            store.outcome = nil
            name = store.device(mac)?.customName ?? ""
            note = store.device(mac)?.note ?? ""
            await load()
        }
        .confirmBlock($block, store: store)
    }

    private func load() async {
        do { info = try await store.api.get("/api/device", ["mac": mac]) } catch { self.error = error.localizedDescription }
        guard store.has("traffic") else { return }
        traffic = (try? await store.api.get("/api/traffic", ["mac": mac])) ?? JSON(nil)
        places = (try? await store.api.get("/api/where", ["mac": mac, "by": "down"])) ?? JSON(nil)
    }

    private func header(_ d: Device) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(d.name).font(.title2.bold())
                Text(d.status).foregroundStyle(d.hold != nil || d.quarantined ? .orange : .secondary)
            }
            Spacer()
            if d.quarantined { Button("Accetta in rete") { Task { await store.accept(mac) } }.buttonStyle(.borderedProminent) }
            if d.hold != nil { Button("Libera") { Task { await store.hold(mac, nil) } }.buttonStyle(.borderedProminent) }
            Menu("Internet") { DeviceActions(mac: mac, name: d.name, held: d.hold != nil, untouchable: d.untouchable) { block = BlockTarget(mac: mac, name: d.name) } }.fixedSize()
        }
        .disabled(store.working > 0)
    }

    private func identity(_ d: Device) -> some View {
        Card(title: "Nome e appunto", icon: "pencil") {
            HStack {
                TextField("Nome", text: $name, prompt: Text(d.reportedName.isEmpty ? tr("Automatico") : d.reportedName))
                Button("Salva") { Task { await store.run("/api/device", ["mac": mac, "name": name], done: "Nome salvato") } }.disabled(name == d.customName)
            }
            HStack(alignment: .top) {
                TextField("Appunto", text: $note, prompt: Text("Solo per te"), axis: .vertical).lineLimit(1...4)
                Button("Salva") { Task { await store.run("/api/device", ["mac": mac, "note": note], done: "Appunto salvato") } }.disabled(note == d.note)
            }
        }
    }

    private func facts(_ d: Device) -> some View {
        Card(title: "Scheda", icon: "info.circle") {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                fact("Indirizzo", d.ip)
                fact("MAC", d.mac + (d.randomMAC ? tr(" (casuale)") : ""))
                fact("Rete", d.network)
                fact("Marca", d.vendor)
                fact("Primo arrivo", d.firstSeen.map(Fmt.dateTime) ?? "")
                fact("Visto", d.lastSeen.map(Fmt.relative) ?? "")
                let spot = info["spot"]
                if spot.exists {
                    fact(spot["wifi"].bool ? "Wi-Fi" : "Via cavo", [spot["at"].text, spot["ssid"].text, spot["band"].text, spot["rssi"].int.map { "\($0) dBm" } ?? "", spot["port"].int.map { tr("porta \(String($0))") } ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                }
            }
            Toggle("Intoccabile: non si può fermare per sbaglio", isOn: trait("safe", d.untouchable)).disabled(!store.hasControl)
            Toggle("BitTorrent OK: meno falsi allarmi", isOn: trait("p2p", d.bittorrentOK)).disabled(!store.hasControl)
            if info["wakeable"].bool && !d.online {
                Button("Accendi da remoto", systemImage: "power") { Task { await store.run("/api/wake", ["mac": mac], done: "Segnale di accensione inviato") } }
            }
        }
    }

    private func trait(_ key: String, _ value: Bool) -> Binding<Bool> {
        Binding(get: { value }, set: { on in Task { await store.run("/api/trait", ["mac": mac, "key": key, "on": on], done: "Salvato") } })
    }

    @ViewBuilder private func fact(_ title: LocalizedStringKey, _ value: String) -> some View {
        if !value.isEmpty { GridRow { Text(title).foregroundStyle(.secondary); Text(value).textSelection(.enabled) } }
    }

    private var destinations: some View {
        Card(title: "Dove va il traffico", icon: "arrow.triangle.branch") {
            ForEach(Array(places["rows"].array.prefix(12).enumerated()), id: \.offset) { _, r in
                HStack {
                    VStack(alignment: .leading) {
                        Text(r["name"].text.isEmpty ? r["dst"].text : r["name"].text).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                        if let warn = r["warn"].string { Text(fromServer(warn)).font(.caption).foregroundStyle(.red) }
                    }
                    Spacer()
                    Text("↓ \(Fmt.bytes(r["down"].double ?? 0))  ↑ \(Fmt.bytes(r["up"].double ?? 0))").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
            }
        }
    }

    private var blocked: some View {
        Card(title: "Destinazioni bloccate", icon: "hand.raised") {
            ForEach(Array(info["destinations"].array.enumerated()), id: \.offset) { _, r in
                HStack {
                    Text(r["dst"].text + (r["port"].int.map { ", " + tr("porta \(String($0))") } ?? "")).textSelection(.enabled)
                    Spacer()
                    Text("\(r["n"].int ?? 0)").monospacedDigit().foregroundStyle(.secondary)
                }
            }
        }
    }
}
