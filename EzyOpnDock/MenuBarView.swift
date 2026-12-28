import SwiftUI

struct MenuBarLabel: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let count = store.openAlarmCount
        let trouble = store.unreachable || store.firewallDown || store.lineDown
        HStack(spacing: 3) {
            Image(systemName: trouble ? "exclamationmark.shield.fill" : (count > 0 ? "shield.lefthalf.filled" : "shield"))
            if store.menuBarShowsCount && count > 0 { Text("\(count)").monospacedDigit() }
        }
        .accessibilityLabel(trouble ? "EzyOpn, c'è un problema" : "EzyOpn, \(count) allarmi da vedere")
    }
}

struct MenuBarView: View {
    @EnvironmentObject var store: Store
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(store.home["status"]["firewall"]["name"].string ?? "EzyOpn").font(.headline)
                Spacer()
                if store.isLoading { ProgressView().controlSize(.small) }
                else if let last = store.lastUpdated { Text(Fmt.relative(last)).font(.caption).foregroundStyle(.secondary) }
                Button { store.manualRefresh() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless).help("Aggiorna").disabled(store.isLoading || !store.isConfigured)
            }
            if !store.isConfigured {
                Text("Apri le Impostazioni e inserisci indirizzo e password di EzyOpn.").font(.callout).foregroundStyle(.secondary)
            } else {
                if let error = store.errorMessage {
                    Label(error, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange).lineLimit(4)
                }
                if store.home.exists {
                    row(store.firewallDown ? "bad" : "ok", "OPNsense", store.firewallDown ? "Non collegato" : "Collegato")
                    if store.has("line") {
                        row(store.lineDown ? "bad" : "ok", "Internet", store.lineDown ? "Non funziona" : store.home["line"]["ms"].double.map { "\(Fmt.number($0)) ms" } ?? "Funziona")
                    }
                    if store.has("phone") {
                        let s = store.home["phone"]["state"].text
                        row(s, "Telefono", ["ok": "Operativo", "bad": "Non operativo", "off": "Disattivato"][s] ?? "In attesa")
                    }
                    HStack(spacing: 8) {
                        mini("\(store.onlineCount)", "In rete", .primary)
                        mini("\(store.openAlarmCount)", "Allarmi", store.openAlarmCount == 0 ? .green : .orange)
                        mini(Fmt.bytes(store.home["traffic"]["down"].double ?? 0), "24 ore", .primary)
                    }
                    ForEach(store.openAlarms.prefix(4)) { a in
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: a.icon).foregroundStyle(a.isSerious ? .red : .orange).frame(width: 16)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(a.deviceName.isEmpty ? a.title : a.deviceName).font(.caption.weight(.medium)).lineLimit(1)
                                Text(a.message).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                            Spacer(minLength: 4)
                            Button { Task { await store.markHandled(a) } } label: { Image(systemName: "checkmark.circle") }
                                .buttonStyle(.borderless).help("Segna come gestito")
                        }
                    }
                    ForEach(store.heldDevices.prefix(3)) { d in
                        HStack {
                            Label("\(d.name): \(d.status.lowercased())", systemImage: "pause.circle").font(.caption).lineLimit(1)
                            Spacer(minLength: 4)
                            Button("Libera") { Task { await store.hold(d.mac, nil) } }.controlSize(.small)
                        }
                    }
                }
            }
            Divider()
            HStack {
                Button("Apri EzyOpn") { show(nil) }
                if store.openAlarmCount > 0 { Button("Allarmi") { show(.alarms) } }
                Spacer()
                SettingsLink { Image(systemName: "gearshape") }.buttonStyle(.borderless).help("Impostazioni")
                Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }.buttonStyle(.borderless).help("Esci da EzyOpnDock")
            }
        }
        .padding(14)
        .frame(width: 320)
    }

    private func show(_ section: SidebarItem?) {
        if let section { store.requestedSection = section }
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }

    private func row(_ state: String, _ title: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            StateDot(state: state)
            Text(title)
            Spacer()
            Text(value).font(.caption).monospacedDigit().foregroundStyle(state == "bad" ? Color.red : Color.secondary)
        }
    }

    private func mini(_ value: String, _ title: String, _ tint: Color) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.system(.title3, design: .rounded).weight(.semibold)).foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.6)
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 8).fill(.quaternary.opacity(0.5)))
    }
}
