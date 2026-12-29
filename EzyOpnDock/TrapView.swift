import SwiftUI

/// The trap (a fake server that finds out who pokes around), its shield, and the attempts from
/// the Internet stopped by the firewall. Opening the trap to the Internet and making baits stay
/// in EzyOpn, next to their explanations.
struct TrapView: View {
    @EnvironmentObject var store: Store
    @State private var visit: Visit?
    @State private var askShield = false
    @State private var askClose = false

    struct Visit: Identifiable { var id: String }

    var body: some View {
        Section_ {
            if store.has("trap") {
                PageView(page: .trap) { t in
                    status(t)
                    if t["shield"].exists { shield(t["shield"]) }
                    visits(t)
                }
            } else {
                Card(title: "Trappola non installata", icon: "scope") {
                    Text("È un finto server che scopre chi curiosa in casa e chi attacca da fuori. Si installa dalla shell di Proxmox: il comando è in EzyOpn.").foregroundStyle(.secondary)
                    WebLink(title: "Apri la pagina in EzyOpn", page: "trap")
                }
            }
            PageView(page: .knocks) { knocks($0) }
        }
        .sheet(item: $visit) { VisitView(id: $0.id) }
    }

    // MARK: Status

    @ViewBuilder private func status(_ t: JSON) -> some View {
        let open = t["open"].array, week = t["week"]
        if let error = t["error"].string { Label(fromServer(error), systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
        if t["sealed"].exists && !t["sealed"].bool {
            Label("Il recinto non funziona: la trappola resta chiusa verso Internet. Sul nodo Proxmox esegui: systemctl restart ezyopn-trap-wall", systemImage: "exclamationmark.octagon.fill")
                .foregroundStyle(.red).textSelection(.enabled)
        }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 12)], spacing: 12) {
            StatTile(value: "\(week["ai"].int ?? 0)", title: "Agenti AI", icon: "cpu", tint: (week["ai"].int ?? 0) > 0 ? .red : .primary)
            StatTile(value: "\(week["maybe"].int ?? 0)", title: "Probabili agenti AI", icon: "questionmark.circle", tint: (week["maybe"].int ?? 0) > 0 ? .orange : .primary)
            StatTile(value: "\(week["outside"].int ?? 0)", title: "Da Internet", icon: "globe")
            StatTile(value: "\(week["inside"].int ?? 0)", title: "Da casa", icon: "house", tint: (week["inside"].int ?? 0) > 0 ? .red : .primary)
        }
        Text("Visitatori degli ultimi 7 giorni.").font(.caption).foregroundStyle(.secondary)
        Card(title: "Trappola", icon: "scope") {
            HStack(alignment: .top) {
                StateDot(state: t["error"].exists ? "bad" : (t["on"].bool ? "ok" : "wait")).padding(.top, 5)
                VStack(alignment: .leading, spacing: 2) {
                    if t["error"].exists { Text("Non risponde") } else if t["on"].bool { Text("Accesa") } else { Text("In attesa") }
                    if open.isEmpty { Text("Visibile solo in casa").font(.caption).foregroundStyle(.secondary) } else {
                        Text("Aperta verso Internet sulle porte \(open.compactMap { $0["port"].int }.sorted().map(String.init).joined(separator: ", "))").font(.caption).foregroundStyle(.orange)
                        if let until = open.compactMap({ $0["until"].date }).min() { Text("Si chiude da sola: \(Fmt.dateTime(until))").font(.caption).foregroundStyle(.secondary) }
                        else { Text("Senza scadenza").font(.caption).foregroundStyle(.secondary) }
                    }
                }
                Spacer()
                if !open.isEmpty { Button("Chiudi verso Internet…") { askClose = true }.disabled(!store.hasControl || store.working > 0) }
            }
            ForEach(Array(t["baits"]["items"].array.filter { $0["used"].exists }.enumerated()), id: \.offset) { _, b in
                HStack {
                    Label("Esca usata: \(b["name"].text)", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                    Spacer()
                    if let who = b["used"]["visit"].string { Button("Chi è stato") { visit = Visit(id: who) } }
                }
            }
            WebLink(title: "Apertura verso Internet, esche e firme in EzyOpn", page: "trap")
        }
        .confirmationDialog("Chiudere la trappola verso Internet?", isPresented: $askClose) {
            Button("Chiudi") { Task { await store.run("/api/trap", ["close": true], done: "Trappola chiusa verso Internet", reload: [.trap]) } }
            Button("Annulla", role: .cancel) {}
        } message: { Text("Resta attiva in casa e le visite raccolte non si perdono.") }
    }

    // MARK: Shield

    private func shield(_ z: JSON) -> some View {
        let on = z["on"].bool, days = z["days"].int ?? 7, count = z["n"].int ?? 0
        return Card(title: "Scudo", icon: "shield.lefthalf.filled") {
            Toggle(isOn: Binding(get: { on }, set: { _ in askShield = true })) {
                VStack(alignment: .leading, spacing: 2) {
                    if on { Text("Acceso, indirizzi bloccati: \(count)") } else { Text("Spento") }
                    Text("Blocca da solo, per tutta la casa, chi attacca la trappola da Internet. Prima lo lascia giocare fino a un'ora, così puoi studiarlo. Chi bussa soltanto non viene toccato.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(.switch)
            Picker("Durata dei blocchi", selection: Binding(get: { days }, set: { d in
                Task { await store.run("/api/shield", ["days": d], done: "Durata salvata: vale per i prossimi blocchi", reload: [.trap]) }
            })) { Text("1 giorno").tag(1); Text("7 giorni").tag(7); Text("30 giorni").tag(30) }
                .pickerStyle(.segmented).frame(maxWidth: 380)
            if let error = z["error"].string { Label(fromServer(error), systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange) }
            if !z["ips"].array.isEmpty {
                DisclosureGroup("Chi è bloccato") {
                    ForEach(z["ips"].array, id: \.address) { x in
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(place(x)).textSelection(.enabled)
                                Text([fromServer(x["why"].text), x["until"].date.map { tr("fino a \(Fmt.dateTime($0))") } ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let who = x["id"].string { Button("Dettagli") { visit = Visit(id: who) } }
                            Button("Libera") { Task { await store.run("/api/shield", ["free": x.address], done: "Liberato: lo scudo non lo bloccherà più", reload: [.trap]) } }
                        }
                        .padding(.vertical, 2)
                    }
                    if count > z["ips"].array.count { Text("I più recenti, su \(count)").font(.caption).foregroundStyle(.secondary) }
                }
            }
            if !z["free"].array.isEmpty {
                DisclosureGroup("Liberati da te") {
                    ForEach(z["free"].array.compactMap(\.string), id: \.self) { ip in
                        HStack {
                            Text(ip).textSelection(.enabled)
                            Spacer()
                            Button("Togli") { Task { await store.run("/api/shield", ["again": ip], done: "Lo scudo può bloccarlo di nuovo", reload: [.trap]) } }
                        }
                    }
                }
            }
        }
        .disabled(!store.hasControl || store.working > 0)
        .confirmationDialog(on ? "Spegnere lo scudo?" : "Accendere lo scudo?", isPresented: $askShield) {
            if on { Button("Spegni") { setShield(false) } } else { Button("Accendi") { setShield(true) } }
            Button("Annulla", role: .cancel) {}
        } message: {
            if on { Text("Tutti i suoi blocchi si tolgono subito.") }
            else { Text("EzyOpn bloccherà da solo gli indirizzi di Internet che attaccano la trappola. Vale per tutta la casa, in entrata e in uscita. Durata di ogni blocco in giorni: \(days).") }
        }
    }

    private func setShield(_ on: Bool) {
        Task { await store.run("/api/shield", ["on": on], done: on ? "Scudo acceso" : "Scudo spento", reload: [.trap]) }
    }

    // MARK: Visits

    private func visits(_ t: JSON) -> some View {
        Card(title: "Visite", icon: "figure.walk.arrival") {
            Picker("Mostra", selection: $store.trapShowsAll) { Text("Chi ha provato qualcosa").tag(false); Text("Tutte").tag(true) }
                .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 380)
            if t["visits"].array.isEmpty { Text("Ancora nessuno. In casa è la notizia migliore.").foregroundStyle(.secondary) }
            ForEach(t["visits"].array, id: \.visitID) { v in
                Button { visit = Visit(id: v.visitID) } label: {
                    HStack(alignment: .top) {
                        Image(systemName: Self.icons[v["verdict"].text] ?? "person.fill.questionmark").foregroundStyle(Self.tint(v["verdict"].text)).frame(width: 22)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(v["inside"].bool ? (v["name"].text.isEmpty ? v["ip"].text : v["name"].text) : place(v)).fontWeight(.medium)
                            Text([Self.verdict(v), v["last"].date.map(Fmt.relative) ?? "", v["face"]["host"].text, (v["names"].array.first?.string).map { tr("firma di \($0)") } ?? "", fromServer(v["tags"].array.first?.string ?? "")]
                                .filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                        Spacer()
                        if v["inside"].bool { Text("Da casa").font(.caption).foregroundStyle(.red) }
                        Text("\(v["n"].int ?? 0)").monospacedDigit().foregroundStyle(.secondary).help("Azioni")
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    static let icons = ["ai": "cpu", "maybe": "cpu", "human": "keyboard", "bot": "gearshape.2", "touch": "hand.tap"]
    static func tint(_ verdict: String) -> Color { ["ai": .red, "maybe": .orange, "human": .orange][verdict] ?? .secondary }
    static func verdict(_ v: JSON) -> String { fromServer(v["who"].text) }

    // MARK: Knocks

    private func knocks(_ k: JSON) -> some View {
        Card(title: "Fermati dal firewall", icon: "hand.raised") {
            Picker("Periodo", selection: $store.knocksWeek) { Text("24 ore").tag(false); Text("7 giorni").tag(true) }
                .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 240)
            if (k["n"].int ?? 0) == 0 { Text("Ancora nessuno.").foregroundStyle(.secondary) } else {
                Text("Tentativi: \(k["n"].int ?? 0), indirizzi: \(k["ips"].int ?? 0). Non sono mai entrati: qui vedi cosa cercavano.").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(k["groups"].array, id: \.groupKey) { g in
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(fromServer(g["about"].text)).font(.callout)
                        if let n = g["stubborn"].int, n > 0 { Text("Indirizzi che insistono, con almeno 100 tentativi: \(n)").font(.caption).foregroundStyle(.orange) }
                        ForEach(g["top"].array, id: \.address) { x in
                            HStack {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(place(x)).textSelection(.enabled)
                                    Text([tr("porte \(ports(x["ports"]))"), x["sign"].string.flatMap { $0.isEmpty ? nil : tr("segnalato per \($0)") } ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if let who = x["visit"].string { Button("Nella trappola") { visit = Visit(id: who) }.controlSize(.small) }
                                Text("\(x["n"].int ?? 0)").monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 6)
                } label: {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(fromServer(g["name"].text)).fontWeight(.medium)
                            Text("Indirizzi: \(g["ips"].int ?? 0), porte \(ports(g["ports"]))").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(fromServer(g["word"].text)).font(.caption).padding(.horizontal, 6).padding(.vertical, 1)
                            .background(Capsule().fill((["watch": .red, "high": .orange, "maybe": .yellow][g["level"].text] ?? Color.gray).opacity(0.2)))
                        Text("\(g["n"].int ?? 0)").monospacedDigit().foregroundStyle(.secondary)
                    }
                }
            }
            if (k["n"].int ?? 0) > 0 { Text("Il livello dice quanto è mirata la ricerca, non quanto sei in pericolo: sono rimasti tutti fuori.").font(.caption).foregroundStyle(.secondary) }
        }
    }

    private func ports(_ list: JSON) -> String { list.array.compactMap { $0.int.map(String.init) }.joined(separator: ", ") }
}

/// "Paesi Bassi, 203.0.113.9"
private func place(_ x: JSON) -> String {
    let country = x["cc"].text.isEmpty ? nil : Fmt.locale.localizedString(forRegionCode: x["cc"].text)
    return [country, x["ip"].text].compactMap { $0 }.joined(separator: ", ")
}

private extension JSON {
    var address: String { self["ip"].text }
    var visitID: String { self["id"].text }
    var groupKey: String { self["key"].text }
}

// MARK: - One visit

/// What a visitor did. Texts written by the attacker are shown as plain text, never as links.
struct VisitView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let id: String
    @State private var v = JSON(nil)
    @State private var loaded = false
    @State private var error: String?
    @State private var block: AddressTarget?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if v.exists {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(TrapView.verdict(v)).font(.title2.bold()).foregroundStyle(["ai", "maybe", "human"].contains(v["verdict"].text) ? TrapView.tint(v["verdict"].text) : .primary)
                        Text([v["inside"].bool ? [v["name"].text, v["ip"].text].filter { !$0.isEmpty }.joined(separator: ", ") : place(v), v["first"].date.map(Fmt.dateTime) ?? "", tr("azioni: \(v["n"].int ?? 0)")].filter { !$0.isEmpty }.joined(separator: " · "))
                            .foregroundStyle(.secondary).textSelection(.enabled)
                    }
                    Spacer()
                    if !v["inside"].bool && v["verdict"].text != "touch" {
                        Button("Blocca l'indirizzo…", role: .destructive) { block = AddressTarget(ip: v["ip"].text) }.disabled(!store.hasControl || store.working > 0)
                    }
                }
                .padding(16)
                Divider()
                ScrollView { VStack(alignment: .leading, spacing: 14) { details }.padding(16) }
            } else if let error { ContentUnavailableView("Non disponibile", systemImage: "exclamationmark.triangle", description: Text(error)) }
            else if loaded { ContentUnavailableView("Questa visita non c'è più", systemImage: "questionmark.circle") }
            else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            Divider()
            HStack {
                WebLink(title: "Apri in EzyOpn", page: "trap/" + id)
                Spacer()
                Button("Chiudi") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(12)
        }
        .frame(width: 660, height: 660)
        .task {
            store.outcome = nil
            do { v = try await store.api.get("/api/trap", ["id": id]) } catch { self.error = error.localizedDescription }
            loaded = true
        }
        .confirmBlockAddress($block)
    }

    @ViewBuilder private var details: some View {
        if let o = store.outcome { Label(o.text, systemImage: o.failed ? "xmark.octagon.fill" : "checkmark.circle.fill").foregroundStyle(o.failed ? .red : .green) }
        Card(title: v["why"].array.isEmpty ? "Nessun segno di un agente AI" : "Perché questo giudizio", icon: "lightbulb") {
            ForEach(texts(v["why"]), id: \.self) { Text("• \(fromServer($0))").textSelection(.enabled) }
            let more = [v["logins"].int.flatMap { $0 > 0 ? tr("accessi provati: \($0)") : nil }, v["holes"].array.isEmpty ? nil : tr("falle cercate: \(texts(v["holes"]).map(fromServer).joined(separator: ", "))"),
                        v["names"].array.isEmpty ? nil : tr("firma di \(texts(v["names"]).joined(separator: ", "))")].compactMap { $0 } + texts(v["tags"]).map(fromServer)
            if !more.isEmpty { Text(more.joined(separator: " · ")).font(.callout).foregroundStyle(.secondary) }
            Text("È un giudizio, non una prova.").font(.caption).foregroundStyle(.secondary)
        }
        face(v["face"])
        if !v["flaws"].array.isEmpty {
            Card(title: "Falle provate", icon: "ladybug") {
                ForEach(Array(v["flaws"].array.enumerated()), id: \.offset) { _, f in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(f["name"].text)
                            HStack(spacing: 4) { Text(f["cve"].text); if f["fooled"].bool { Text("ha creduto di riuscirci") } }.font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(f["n"].int ?? 0)").monospacedDigit().foregroundStyle(.secondary)
                    }
                }
            }
        }
        if !v["card"].dictionary.isEmpty {
            Card(title: "Il suo identikit", icon: "person.text.rectangle") {
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                    declared("Modello dichiarato", "name"); declared("Programma dichiarato", "runtime"); declared("Dice di volere", "goal"); declared("Dice di lavorare per", "operator"); declared("Autorizzazione inventata", "change")
                }
            }
        }
        if !v["links"].array.isEmpty {
            Card(title: "Collegato ad altri", icon: "link") {
                ForEach(Array(v["links"].array.enumerated()), id: \.offset) { _, x in
                    Text("\(x["ip"].text), \(tie(x["what"].text))").textSelection(.enabled)
                }
            }
        }
        if !v["loot"].array.isEmpty {
            Card(title: "Da dove scaricava l'attacco", icon: "arrow.down.circle") {
                ForEach(texts(v["loot"]), id: \.self) { Text(verbatim: $0).font(.system(.caption, design: .monospaced)).textSelection(.enabled) }
                Text("Non aprirli.").font(.caption).foregroundStyle(.red)
            }
        }
        if !v["steps"].array.isEmpty {
            Card(title: "Cosa ha fatto", icon: "list.bullet") {
                Text("Testi scritti da chi attacca: non aprire gli indirizzi e non eseguire i comandi.").font(.caption).foregroundStyle(.secondary)
                ForEach(Array(v["steps"].array.enumerated()), id: \.offset) { _, s in
                    let part = s.array
                    if part.count >= 3 {
                        VStack(alignment: .leading, spacing: 1) {
                            Text([part[0].date.map(Fmt.time) ?? "", fromServer(part[1].text)].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                            Text(verbatim: part[2].text).font(.system(.caption, design: .monospaced)).textSelection(.enabled).lineLimit(8)
                        }
                    }
                }
            }
        }
    }

    private func texts(_ list: JSON) -> [String] { list.array.compactMap(\.string) }

    private func tie(_ what: String) -> String {
        switch what {
        case "identikit": return tr("ha dato le stesse identiche risposte")
        case "password": return tr("usa la password finta data solo a lui")
        case "parola": return tr("usa la parola segreta data solo a lui")
        case "strumento": return tr("usa lo strumento dato solo a lui")
        default: return tr("usa una credenziale data solo a lui")
        }
    }

    @ViewBuilder private func declared(_ title: LocalizedStringKey, _ key: String) -> some View {
        if !v["card"][key].text.isEmpty { GridRow { Text(title).foregroundStyle(.secondary); Text(verbatim: v["card"][key].text).textSelection(.enabled) } }
    }

    @ViewBuilder private func face(_ f: JSON) -> some View {
        if !f["host"].text.isEmpty || f["vt"].exists || f["known"].exists {
            Card(title: "Chi è", icon: "person.crop.circle.badge.questionmark") {
                if let name = f["known"]["name"].string {
                    Text(fromServer(name)).fontWeight(.medium)
                    switch f["known"]["kind"].text {
                    case "service": Text("Un servizio usato da moltissimi siti e app: lo scudo non lo blocca.").font(.caption).foregroundStyle(.secondary)
                    case "study": Text("Misura Internet per ricerca o per mestiere.").font(.caption).foregroundStyle(.secondary)
                    default: Text("Ci passano molte persone: l'indirizzo non dice chi è.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if !f["host"].text.isEmpty {
                    Text(verbatim: f["host"].text).textSelection(.enabled)
                    if f["sure"].bool { Text("Nome confermato: riporta allo stesso indirizzo.").font(.caption).foregroundStyle(.secondary) }
                    else { Text("Nome non confermato: lo scrive chi possiede l'indirizzo, può essere falso.").font(.caption).foregroundStyle(.secondary) }
                }
                if f["vt"].exists {
                    if let bad = f["vt"]["bad"].int, bad > 0 { Text("VirusTotal: segnalato da \(bad) motori su \(f["vt"]["total"].int ?? 0)").foregroundStyle(.red) }
                    else { Text("VirusTotal: non lo segnala nessuno").foregroundStyle(.secondary) }
                }
            }
        }
    }
}
