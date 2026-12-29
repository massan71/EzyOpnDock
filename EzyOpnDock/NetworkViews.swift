import Charts
import SwiftUI

// MARK: - Traffico

struct TrafficView: View {
    @EnvironmentObject var store: Store
    @State private var detail: BlockTarget?

    var body: some View {
        Section_ {
            if !store.has("traffic") {
                ContentUnavailableView("Misura del traffico spenta", systemImage: "chart.bar", description: Text("Si accende nella configurazione di EzyOpn."))
            } else {
                PageView(page: .traffic) { t in
                    if let error = t["error"].string { Label(fromServer(error), systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                    Card(title: "Ultime 24 ore", icon: "chart.bar") {
                        Text("\(Fmt.bytes(t["down"].double ?? 0)) scaricati · \(Fmt.bytes(t["up"].double ?? 0)) inviati").font(.callout).foregroundStyle(.secondary)
                        TrafficChart(hours: TrafficHour.list(t))
                    }
                    let top = t["top"].array
                    let most = top.map { ($0["down"].double ?? 0) + ($0["up"].double ?? 0) }.max() ?? 1
                    Card(title: "Per dispositivo", icon: "laptopcomputer.and.iphone") {
                        ForEach(Array(top.enumerated()), id: \.offset) { _, r in
                            let d = Device(r), down = r["down"].double ?? 0, up = r["up"].double ?? 0
                            Button { detail = BlockTarget(mac: d.mac, name: d.name) } label: {
                                VStack(spacing: 3) {
                                    HStack {
                                        Text(store.device(d.mac)?.name ?? d.name).lineLimit(1)
                                        Spacer()
                                        Text("↓ \(Fmt.bytes(down))  ↑ \(Fmt.bytes(up))").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                                    }
                                    ProgressView(value: down + up, total: max(most, 1))
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .sheet(item: $detail) { DeviceDetailView(mac: $0.mac) }
    }
}

// MARK: - Linea e telefono

struct LineView: View {
    @EnvironmentObject var store: Store

    private struct Hour: Identifiable { var date: Date; var ms: Double; var id: Date { date } }

    var body: some View {
        Section_ {
            PageView(page: .line) { l in
                if l["off"].bool {
                    Label("La prova della linea è spenta in EzyOpn.", systemImage: "network.slash").foregroundStyle(.secondary)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                        StatTile(value: l["down"].bool ? tr("Non funziona") : tr("Funziona"), title: "Internet", icon: "network", tint: l["down"].bool ? .red : .green)
                        StatTile(value: l["ms"].double.map { "\(Fmt.number($0)) ms" } ?? "—", title: "Ritardo medio", icon: "timer")
                        StatTile(value: l["worst"].double.map { "\(Fmt.number($0)) ms" } ?? "—", title: "Ritardo peggiore", icon: "tortoise")
                        StatTile(value: l["loss"].double.map { "\(Fmt.number($0))%" } ?? "—", title: "Perdite", icon: "drop", tint: (l["loss"].double ?? 0) >= 2 ? .orange : .primary)
                    }
                    let hours = l["hours"].array.compactMap { h in h["t"].date.flatMap { t in h["ms"].double.map { Hour(date: t, ms: $0) } } }
                    if !hours.isEmpty {
                        Card(title: "Ritardo nelle ultime 24 ore", icon: "waveform.path.ecg") {
                            Chart(hours) { h in
                                LineMark(x: .value("Ora", h.date), y: .value("ms", h.ms))
                                PointMark(x: .value("Ora", h.date), y: .value("ms", h.ms)).symbolSize(16)
                            }
                            .chartYAxisLabel("ms")
                            .frame(height: 160)
                        }
                    }
                }
                speed(l["test"])
                if !l["outages"].array.isEmpty {
                    Card(title: "Interruzioni", icon: "wifi.exclamationmark") { outages(l["outages"].array) { _ in nil } }
                }
            }
            if store.has("phone") {
                PageView(page: .phone) { p in
                    Card(title: "Telefono", icon: "phone") {
                        if let error = p["error"].string { Label(fromServer(error), systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                        ForEach(Array(p["numbers"].array.enumerated()), id: \.offset) { _, n in
                            HStack {
                                StateDot(state: n["state"].text)
                                Text(masked(n["number"].text))
                                Text(n["provider"].text).font(.caption).foregroundStyle(.secondary)
                                Spacer()
                                Text(n["state"].text == "unknown" ? tr("Sconosciuto") : phoneState(n["state"].text)).foregroundStyle(.secondary)
                            }
                        }
                        if !p["outages"].array.isEmpty {
                            Divider()
                            Text("Ultime interruzioni").font(.subheadline.weight(.medium))
                            outages(p["outages"].array) { masked($0["number"].text) }
                        }
                    }
                }
            }
        }
    }

    private func masked(_ number: String) -> String { number.count > 4 ? "…" + number.suffix(4) : number }

    private func speed(_ t: JSON) -> some View {
        Card(title: "Prova di velocità", icon: "speedometer") {
            if let last = t["last"].array.first, let when = last["ts"].date {
                Text("↓ \(Fmt.megabits(last["down"].double ?? 0))   ↑ \(Fmt.megabits(last["up"].double ?? 0))").font(.title3.weight(.medium)).monospacedDigit()
                Text(Fmt.relative(when)).font(.caption).foregroundStyle(.secondary)
            } else { Text("Non ancora misurata.").foregroundStyle(.secondary) }
            if let error = t["error"].string { Text(fromServer(error)).font(.caption).foregroundStyle(.orange) }
            HStack {
                Button("Misura adesso") { Task { await store.run("/api/speed", done: "Misura avviata: il risultato arriva tra poco", reload: [.line]) } }
                    .disabled(t["running"].exists && t["running"].raw as? Bool != false)
                Text("Usa diversi MB e occupa la linea per qualche secondo.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func outages(_ list: [JSON], name: @escaping (JSON) -> String?) -> some View {
        ForEach(Array(list.prefix(10).enumerated()), id: \.offset) { _, o in
            HStack {
                if let n = name(o) { Text(n) }
                Text(o["start"].date.map(Fmt.dateTime) ?? "")
                Spacer()
                if let a = o["start"].double, let b = o["stop"].double, b > 0 { Text(Fmt.minutes(max(1, Int(((b - a) / 60).rounded())))).foregroundStyle(.secondary) }
                else { Text("in corso").foregroundStyle(.red) }
            }
        }
    }
}

// MARK: - Omada

struct WiFiView: View {
    var body: some View {
        Section_ {
            PageView(page: .omada) { o in
                if let error = o["error"].string ?? o["partial"].string { Label(fromServer(error), systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    StatTile(value: "\(o["wifi"].int ?? 0)", title: "In Wi-Fi", icon: "wifi")
                    StatTile(value: "\(o["wired"].int ?? 0)", title: "Via cavo", icon: "cable.connector")
                    StatTile(value: "\(o["weak"].array.count)", title: "Segnale debole", icon: "wifi.exclamationmark", tint: o["weak"].array.isEmpty ? .primary : .orange)
                }
                Card(title: "Apparecchi", icon: "wifi.router") {
                    ForEach(Array(o["devices"].array.enumerated()), id: \.offset) { _, d in
                        HStack(alignment: .top) {
                            StateDot(state: d["state"].text).padding(.top, 5)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(d["name"].text)
                                Text([d["model"].text, d["version"].text].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                                let air = d["air"].array.filter { $0["channel"].exists }
                                if !air.isEmpty {
                                    Text(air.map { tr("Canale \($0["channel"].string ?? $0["channel"].int.map(String.init) ?? "?")") + ($0["busy"].int.map { ": " + tr("\($0)% occupato") } ?? "") }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if d["state"].text == "bad" { Text(d["since"].date.map { tr("Assente da \(Fmt.time($0))") } ?? tr("Non raggiungibile")).foregroundStyle(.red) }
                            else if let n = d["clients"].int { Text("\(n) dispositivi").foregroundStyle(.secondary) }
                        }
                    }
                }
                if !o["weak"].array.isEmpty {
                    Card(title: "Segnale debole", icon: "wifi.exclamationmark") {
                        ForEach(Array(o["weak"].array.enumerated()), id: \.offset) { _, w in
                            HStack { Text(w["name"].text); Text(w["at"].text).font(.caption).foregroundStyle(.secondary); Spacer(); Text("\(w["rssi"].int ?? 0) dBm").monospacedDigit() }
                        }
                    }
                }
                WebLink(title: "Canali, riavvii e rete ospiti in EzyOpn", page: "omada")
            }
        }
    }
}

// MARK: - Stato

struct StatusView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        Section_ {
            PageView(page: .update) { u in
                Card(title: "EzyOpn \(u["version"].text)", icon: "shippingbox") {
                    if u["available"].bool {
                        Text("È disponibile la \(u["latest"].text).")
                        ForEach(Array(u["news"].array.prefix(6).enumerated()), id: \.offset) { _, n in Text("• " + (n.string ?? n["text"].text)).font(.callout).foregroundStyle(.secondary) }
                        WebLink(title: "Aggiorna da EzyOpn", page: "update")
                    } else { Text("Aggiornato.").foregroundStyle(.secondary) }
                }
            }
            if store.hasControl {
                PageView(page: .opnsense) { o in
                    let f = o["found"], kind = f["kind"].text
                    Card(title: "OPNsense \(f["now"].text)", icon: "flame") {
                        if o["denied"].bool { Text("L'utente di EzyOpn non ha il permesso di leggere gli aggiornamenti.").foregroundStyle(.secondary) }
                        else if o["busy"].bool { Label("Aggiornamento in corso", systemImage: "arrow.triangle.2.circlepath") }
                        else if kind.isEmpty || kind == "none" { Text("Nessun aggiornamento noto.").foregroundStyle(.secondary) }
                        else {
                            Text(tr("Aggiornamento disponibile") + (f["next"].text.isEmpty ? "" : ": \(f["next"].text)") + (f["reboot"].bool ? ", " + tr("con riavvio") : ""))
                            WebLink(title: "Installa da EzyOpn, con punto di ripristino", page: "opnsense")
                        }
                    }
                }
            }
            PageView(page: .health) { h in
                Card(title: "Funzioni", icon: "stethoscope") {
                    let rank = ["bad": 0, "warn": 1, "wait": 2, "ok": 3, "off": 4]
                    let parts = h["parts"].array.enumerated().sorted { (rank[$0.element["state"].text] ?? 2, $0.offset) < (rank[$1.element["state"].text] ?? 2, $1.offset) }
                    ForEach(parts, id: \.offset) { _, p in
                        HStack(alignment: .top) {
                            StateDot(state: p["state"].text).padding(.top, 5)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(fromServer(p["name"].text))
                                if !p["text"].text.isEmpty { Text(fromServer(p["text"].text)).font(.caption).foregroundStyle(.secondary) }
                                if !p["fix"].text.isEmpty { Text(fromServer(p["fix"].text)).font(.caption).textSelection(.enabled) }
                            }
                            Spacer()
                            Text(StateDot.word(p["state"].text)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }
}
