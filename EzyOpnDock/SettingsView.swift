import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @State private var url = ""
    @State private var password = ""
    @State private var result: (text: String, ok: Bool)?
    @State private var testing = false
    @AppStorage(SettingsKey.showMenuBar) private var showMenuBar = true
    @AppStorage(SettingsKey.showDockIcon) private var showDockIcon = true
    @State private var openAtLogin = LoginItem.isEnabled
    @State private var loginNeedsApproval = LoginItem.needsApproval
    @State private var loginError: String?
    @State private var language = AppLanguage.chosen
    /// The choice in force since launch
    private static let atLaunch = AppLanguage.chosen
    private var startLanguage: AppLanguage { Self.atLaunch }

    var body: some View {
        Form {
            Section("EzyOpn") {
                TextField("Indirizzo", text: $url, prompt: Text("https://192.168.1.20:8787"))
                SecureField("Password dell'app", text: $password)
                Text("È la password con cui entri in EzyOpn dal browser. Resta nel Portachiavi di questo Mac. Se manca, la porta è la 8787; si usa solo https.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Salva e prova") { attempt { await store.connect(url: url, password: password) } }
                        .buttonStyle(.borderedProminent)
                        .disabled(testing || url.isEmpty || password.isEmpty)
                    if testing { ProgressView().controlSize(.small) }
                }
                if let result {
                    Label(result.text, systemImage: result.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.callout).foregroundStyle(result.ok ? .green : .orange).textSelection(.enabled)
                }
            }

            Section("Certificato") {
                if let fingerprint = store.untrustedFingerprint {
                    Text("EzyOpn usa un certificato autofirmato. Prima di approvarlo, confronta questa impronta SHA-256 con quella che ottieni nella shell di Proxmox (metti l'ID del container):")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("pct exec ID -- openssl x509 -in /etc/ezyopn/cert.pem -noout -fingerprint -sha256")
                        .font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    Text(fingerprint).font(.system(.caption, design: .monospaced).weight(.semibold)).textSelection(.enabled)
                    Button("È uguale: approva il certificato") { attempt { await store.trustPresentedCertificate() } }
                } else if let pinned = store.pinnedFingerprint {
                    Text("Certificato approvato (SHA-256):").font(.caption).foregroundStyle(.secondary)
                    Text(pinned).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    HStack {
                        Text("Se cambia, l'app si ferma e ti chiede di controllare quello nuovo.").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Dimentica") { store.forgetCertificate() }
                    }
                } else {
                    Text("Un certificato autofirmato va approvato una volta, dopo «Salva e prova».").font(.caption).foregroundStyle(.secondary)
                }
            }

            Section("Lingua") {
                Picker("Lingua dell'app", selection: $language) {
                    Text("Come il Mac").tag(AppLanguage.system)
                    Text(verbatim: "Italiano").tag(AppLanguage.italian)
                    Text(verbatim: "English").tag(AppLanguage.english)
                }
                if language != startLanguage {
                    HStack {
                        Text("La lingua cambia al prossimo avvio.").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Riavvia adesso") { AppLanguage.relaunch() }
                    }
                }
                Text("Allarmi, regole e altri testi scritti da EzyOpn restano in italiano.").font(.caption).foregroundStyle(.secondary)
            }

            Section("Comportamento") {
                Picker("Aggiorna ogni", selection: $store.refreshSeconds) {
                    Text("30 secondi").tag(30); Text("1 minuto").tag(60); Text("2 minuti").tag(120); Text("5 minuti").tag(300); Text("15 minuti").tag(900)
                }
                Toggle("Notifiche del Mac per allarmi, Internet e OPNsense", isOn: $store.notify)
                Text("Per gli avvisi sui siti la notifica non dice né il sito né il dispositivo.").font(.caption).foregroundStyle(.secondary)
            }

            Section("Barra dei menu e Dock") {
                Toggle("Mostra nella barra dei menu", isOn: $showMenuBar)
                Toggle("Numero di allarmi accanto all'icona", isOn: $store.menuBarShowsCount).disabled(!showMenuBar)
                Toggle("Mostra l'icona nel Dock", isOn: $showDockIcon).disabled(!showMenuBar)
                Toggle("Apri all'accesso", isOn: $openAtLogin)
                if loginNeedsApproval {
                    HStack {
                        Text("macOS chiede la tua approvazione negli Elementi login.").font(.caption).foregroundStyle(.orange)
                        Spacer()
                        Button("Apri Elementi login") { LoginItem.openSystemSettings() }
                    }
                }
                if let loginError { Text(loginError).font(.caption).foregroundStyle(.red) }
            }
        }
        .formStyle(.grouped)
        .frame(width: 560, height: 640)
        .onChange(of: language) { _, l in AppLanguage.chosen = l }
        .onChange(of: showMenuBar) { _, on in if !on && !showDockIcon { showDockIcon = true } }
        .onChange(of: showDockIcon) { _, on in DockIcon.apply(on) }
        .onChange(of: openAtLogin) { _, on in
            guard on != LoginItem.isEnabled else { return }
            do { try LoginItem.set(on); loginError = nil } catch {
                loginError = tr("Non riesco a cambiare l'apertura all'accesso: \(error.localizedDescription)")
                openAtLogin = LoginItem.isEnabled
            }
            loginNeedsApproval = LoginItem.needsApproval
        }
        .onAppear {
            url = store.baseURL
            password = store.password
            openAtLogin = LoginItem.isEnabled
            loginNeedsApproval = LoginItem.needsApproval
        }
    }

    private func attempt(_ work: @escaping () async -> String?) {
        testing = true
        result = nil
        Task {
            let error = await work()
            url = store.baseURL
            testing = false
            result = error.map { ($0, false) } ?? (tr("Collegato a EzyOpn"), true)
        }
    }
}
