import SwiftUI

// MARK: - Persone e modalità

struct PeopleView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        Section_ {
            PageView(page: .people) { p in
                Card(title: "Modalità", icon: "moon") {
                    let order = ["night": 0, "guests": 1, "away": 2]
                    ForEach(p["modes"].dictionary.sorted { (order[$0.key] ?? 9, $0.key) < (order[$1.key] ?? 9, $1.key) }, id: \.key) { key, m in
                        Toggle(isOn: Binding(get: { p["mode"].string == key }, set: { on in
                            Task { await store.run("/api/mode", ["key": key, "on": on], done: "Modalità cambiata", reload: [.people]) }
                        })) {
                            VStack(alignment: .leading) {
                                Text(fromServer(m["name"].text))
                                if p["mode"].string == key, let until = p["mode_until"].date { Text("Fino alle \(Fmt.time(until))").font(.caption).foregroundStyle(.secondary) }
                            }
                        }
                    }
                    Text("Cosa fa ogni modalità, e a che ora parte, si sceglie in EzyOpn.").font(.caption).foregroundStyle(.secondary)
                }
                .disabled(!store.hasControl || store.working > 0)
                Card(title: "Gruppi", icon: "person.2") {
                    if p["groups"].array.isEmpty { Text("Non ci sono ancora gruppi.").foregroundStyle(.secondary) }
                    ForEach(Array(p["groups"].array.enumerated()), id: \.offset) { _, g in group(g, names: p["names"]) }
                }
                .disabled(!store.hasControl || store.working > 0)
                WebLink(title: "Crea e modifica gruppi in EzyOpn", page: "people")
            }
        }
    }

    private func group(_ g: JSON, names: JSON) -> some View {
        let id = g["id"].int ?? 0, why = g["paused"].string
        func pause(_ minutes: Any) { Task { await store.run("/api/group/pause", ["id": id, "minutes": minutes], done: "Fatto", reload: [.people]) } }
        return HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(g["name"].text).font(.headline)
                Text(g["macs"].array.map { names[$0.text].string ?? $0.text }.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                let used = g["used"].int ?? 0
                if let daily = g["daily"].int, daily > 0 {
                    ProgressView(value: Double(min(used, daily)), total: Double(daily)) { Text("Oggi \(Fmt.minutes(used)) su \(Fmt.minutes(daily))").font(.caption) }.frame(maxWidth: 260)
                } else { Text("Oggi \(Fmt.minutes(used))").font(.caption).foregroundStyle(.secondary) }
                if let why { Text(tr("Fermo: \(fromServer(why))") + (g["until"].date.map { ", " + tr("fino alle \(Fmt.time($0))") } ?? "")).font(.caption).foregroundStyle(.orange) }
                if let extra = g["extra_until"].date { Text("Tempo in più fino alle \(Fmt.time(extra))").font(.caption).foregroundStyle(.green) }
            }
            Spacer()
            if why == "a mano" { Button("Libera") { pause(NSNull()) } }
            Menu(why == nil ? "Pausa" : "Tempo in più") {
                if why == nil {
                    ForEach([30, 60, 120], id: \.self) { m in Button(Fmt.minutes(m)) { pause(m) } }
                    Button("Senza scadenza") { pause(0) }
                } else {
                    ForEach([15, 30, 60], id: \.self) { m in
                        Button(Fmt.minutes(m)) { Task { await store.run("/api/group/extra", ["id": id, "minutes": m], done: "Fatto", reload: [.people]) } }
                    }
                }
            }
            .fixedSize()
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Regole

struct RulesView: View {
    @EnvironmentObject var store: Store
    @State private var deleting: (id: Int, sentence: String)?

    var body: some View {
        Section_ {
            if (store.caps["proposals"].int ?? 0) > 0 || store.has("mcp") { PageView(page: .proposals) { proposals($0.array) } }
            PageView(page: .rules) { r in
                Card(title: "Regole di EzyOpn", icon: "list.bullet.rectangle") {
                    if r["rules"].array.isEmpty { Text("Non ci sono ancora regole.").foregroundStyle(.secondary) }
                    ForEach(Array(r["rules"].array.enumerated()), id: \.offset) { _, x in rule(x) }
                }
                WebLink(title: "Crea una regola in EzyOpn", page: "rules")
                if !r["history"].array.isEmpty {
                    Card(title: "Ultime modifiche", icon: "clock") {
                        ForEach(Array(r["history"].array.enumerated()), id: \.offset) { _, h in
                            HStack(alignment: .top) {
                                Text(h["message"].text)
                                Spacer()
                                Text([h["who"].text == "app" ? "" : h["who"].text, h["ts"].date.map(Fmt.relative) ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .confirmationDialog("Eliminare questa regola?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { d in
            Button("Elimina", role: .destructive) { Task { await store.run("/api/rule/delete", ["id": d.id], done: "Regola eliminata", reload: [.rules]) } }
            Button("Annulla", role: .cancel) {}
        } message: { Text($0.sentence) }
    }

    private func rule(_ x: JSON) -> some View {
        let id = x["id"].int ?? 0, trial = x["trial_left"].int
        return HStack(alignment: .top) {
            Image(systemName: x["action"].text == "block" ? "hand.raised.fill" : "checkmark.circle.fill").foregroundStyle(x["action"].text == "block" ? .red : .green)
            VStack(alignment: .leading, spacing: 2) {
                Text(x["sentence"].text)
                if let trial { Text("In prova: tra \(max(0, trial)) secondi si spegne da sola, se non la confermi").font(.caption).foregroundStyle(.orange) }
                else if x["missing"].bool { Text("Non è più in OPNsense").font(.caption).foregroundStyle(.red) }
                else if x["by_mode"].bool { Text("Accesa dalla modalità").font(.caption).foregroundStyle(.secondary) }
                else if x["active"].bool && x["scheduled"].bool { Text(x["running"].bool ? tr("Nel suo orario") : tr("Fuori orario")).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            if trial != nil { Button("Conferma") { Task { await store.run("/api/rule/confirm", ["id": id], done: "Regola confermata", reload: [.rules]) } }.buttonStyle(.borderedProminent) }
            Toggle("Accesa", isOn: Binding(get: { x["active"].bool }, set: { on in
                Task { await store.run("/api/rule/toggle", ["id": id, "on": on], done: on ? "Regola accesa in prova: confermala" : "Regola spenta", reload: [.rules]) }
            })).labelsHidden().toggleStyle(.switch).controlSize(.small)
            Button { deleting = (id, x["sentence"].text) } label: { Image(systemName: "trash") }.buttonStyle(.borderless).help("Elimina")
        }
        .disabled(store.working > 0)
        .padding(.vertical, 3)
    }

    @ViewBuilder private func proposals(_ list: [JSON]) -> some View {
        let waiting = list.filter { $0["state"].text == "in attesa" }
        if !waiting.isEmpty {
            Card(title: "Proposte di Claude", icon: "sparkles") {
                ForEach(Array(waiting.enumerated()), id: \.offset) { _, p in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p["sentence"].text)
                            Text(p["reason"].text).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Rifiuta") { decide(p, false) }
                        Button("Approva") { decide(p, true) }.buttonStyle(.borderedProminent)
                    }
                }
            }
            .disabled(store.working > 0)
        }
    }

    private func decide(_ p: JSON, _ ok: Bool) {
        Task { await store.run("/api/proposal", ["id": p["id"].int ?? 0, "ok": ok], done: ok ? "Proposta approvata" : "Proposta rifiutata", reload: [.proposals, .rules]) }
    }
}

// MARK: - Filtri

struct FiltersView: View {
    @EnvironmentObject var store: Store
    @State private var scope = "all"

    var body: some View {
        Section_ {
            PageView(page: .filters) { f in
                if let error = f["error"].string { Label(fromServer(error), systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                if f["busy"].bool { Label("OPNsense sta applicando i filtri", systemImage: "arrow.triangle.2.circlepath").foregroundStyle(.secondary) }
                let scopes = f["scopes"].array
                let current = scopes.contains { $0["scope"].text == scope } ? scope : "all"
                if scopes.count > 1 {
                    Picker("Vale per", selection: Binding(get: { current }, set: { scope = $0 })) {
                        ForEach(scopes, id: \.scopeID) { Text(fromServer($0["name"].text)).tag($0["scope"].text) }
                    }
                    .frame(maxWidth: 320)
                }
                let on = Set(scopes.first { $0["scope"].text == current }?["on"].array.compactMap(\.string) ?? [])
                Card {
                    ForEach(Array(f["categories"].array.enumerated()), id: \.offset) { _, c in
                        Toggle(isOn: Binding(get: { on.contains(c["key"].text) }, set: { v in Task { await store.setFilter(scope: current, category: c["key"].text, on: v) } })) {
                            VStack(alignment: .leading) { Text(fromServer(c["name"].text)); Text(fromServer(c["about"].text)).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
                .disabled(store.working > 0)
                sites("Siti sempre bloccati", "hand.raised", f["chosen"]["block"].array)
                sites("Siti sempre consentiti", "checkmark.circle", f["chosen"]["allow"].array)
            }
        }
    }

    @ViewBuilder private func sites(_ title: LocalizedStringKey, _ icon: String, _ list: [JSON]) -> some View {
        if !list.isEmpty {
            Card(title: title, icon: icon) {
                ForEach(list.compactMap(\.string), id: \.self) { d in
                    HStack {
                        Text(d).textSelection(.enabled)
                        Spacer()
                        Button("Togli") { Task { await store.run("/api/site", ["domain": d, "what": NSNull()], done: "Tolto dall'elenco", reload: [.filters]) } }
                    }
                }
            }
        }
    }
}

private extension JSON { var scopeID: String { self["scope"].text } }

// MARK: - Protezione e sicurezza

struct ProtectionView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        Section_ {
            PageView(page: .security) { s in
                Card(title: "Controllo di sicurezza", icon: "checklist") {
                    let rank = ["warn": 0, "info": 1, "ok": 2]
                    let list = s.array.enumerated().sorted { (rank[$0.element["level"].text] ?? 1, $0.offset) < (rank[$1.element["level"].text] ?? 1, $1.offset) }
                    ForEach(list, id: \.offset) { _, x in
                        HStack(alignment: .top) {
                            StateDot(state: x["level"].text).padding(.top, 5)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(fromServer(x["title"].text))
                                if !x["detail"].text.isEmpty { Text(fromServer(x["detail"].text)).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
                            }
                        }
                    }
                }
            }
            PageView(page: .protection) { p in
                Card(title: "Difese", icon: "shield") {
                    ForEach([("lists", tr("Indirizzi pericolosi noti")), ("ids", "Suricata"), ("behave", tr("Comportamenti sospetti")), ("crowd", "CrowdSec")], id: \.0) { key, name in
                        HStack { StateDot(state: p[key].bool ? "ok" : "off"); Text(name); Spacer(); Text(p[key].bool ? tr("Attiva") : tr("Spenta")).font(.caption).foregroundStyle(.secondary) }
                    }
                    ForEach(p["errors"].dictionary.compactMap { $0.value.string }.sorted(), id: \.self) { Label(fromServer($0), systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange) }
                    WebLink(title: "Accendi o spegni in EzyOpn", page: "protection")
                }
                let blocked = p["blocked"].array
                if !blocked.isEmpty {
                    Card(title: "Indirizzi bloccati a mano", icon: "network.slash") {
                        ForEach(blocked.map { $0["ip"].text }, id: \.self) { ip in
                            HStack {
                                Text(ip).monospaced().textSelection(.enabled)
                                Spacer()
                                Button("Libera") { Task { await store.run("/api/protection/block", ["ip": ip, "on": false], done: "Indirizzo di nuovo libero", reload: [.protection]) } }
                            }
                        }
                    }
                    .disabled(store.working > 0)
                }
                Card(title: "Eventi degli ultimi 7 giorni", icon: "exclamationmark.shield") {
                    if p["events"].array.isEmpty { Text("Nessun evento.").foregroundStyle(.secondary) }
                    ForEach(Array(p["events"].array.enumerated()), id: \.offset) { _, e in
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(fromServer(e["text"].text))
                                Text([e["mac"].text.isEmpty ? "" : (store.device(e["mac"].text)?.name ?? Device(e).name), e["detail"].text, e["other"].text].filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(fromServer(p["cats"][e["cat"].text].text)).font(.caption)
                                Text([(e["n"].int ?? 1) > 1 ? tr("\(e["n"].int ?? 1) volte") : "", e["ts"].date.map(Fmt.relative) ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
    }
}
