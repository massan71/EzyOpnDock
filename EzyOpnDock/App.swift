import AppKit
import SwiftUI

@main
struct EzyOpnDockApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    /// Not observed here: every refresh would rebuild all scenes. Views observe it as environmentObject.
    private let store = Store.shared
    @AppStorage(SettingsKey.showMenuBar) private var showMenuBar = true

    var body: some Scene {
        Window("EzyOpn", id: "main") {
            ContentView()
                .environmentObject(store)
                .environment(\.locale, Fmt.locale)
                .frame(minWidth: 900, minHeight: 560)
        }
        .defaultSize(width: 1080, height: 720)
        .commands {
            CommandGroup(after: .toolbar) {
                Button("Aggiorna") { store.manualRefresh() }.keyboardShortcut("r")
            }
        }

        Settings {
            SettingsView().environmentObject(store).environment(\.locale, Fmt.locale)
        }

        MenuBarExtra(isInserted: $showMenuBar) {
            MenuBarView().environmentObject(store).environment(\.locale, Fmt.locale)
        } label: {
            MenuBarLabel().environmentObject(store)
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        if !DockIcon.shouldShow { NSApp.setActivationPolicy(.accessory) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in
            Store.shared.start()
            #if DEBUG
            await Snapshots.runIfAsked()
            #endif
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false // stays in the Dock / menu bar and keeps the badge up to date
    }

    /// Menu shown when right-clicking the Dock icon.
    @MainActor
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let store = Store.shared
        let menu = NSMenu()
        func info(_ title: String, _ symbol: String) {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.isEnabled = false
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            menu.addItem(item)
        }
        guard store.isConfigured else {
            info(tr("Da configurare: apri le Impostazioni"), "gearshape")
            return menu
        }
        if let error = store.errorMessage { info(String(error.prefix(90)), "exclamationmark.triangle") }
        if store.home.exists {
            info(store.firewallDown ? tr("OPNsense non collegato") : tr("OPNsense collegato"), store.firewallDown ? "xmark.octagon" : "checkmark.circle")
            if store.has("line") { info(store.lineDown ? tr("Internet non funziona") : tr("Internet funziona"), store.lineDown ? "wifi.exclamationmark" : "wifi") }
            info(tr("Dispositivi in rete: \(store.onlineCount)"), "laptopcomputer.and.iphone")
            info(tr("Allarmi da vedere: \(store.openAlarmCount)"), "bell")
            for a in store.openAlarms.prefix(5) { info(a.deviceName.isEmpty ? a.title : "\(a.title): \(a.deviceName)", a.icon) }
        }
        menu.addItem(.separator())
        let refresh = NSMenuItem(title: tr("Aggiorna adesso"), action: #selector(refreshNow), keyEquivalent: "")
        refresh.target = self
        menu.addItem(refresh)
        return menu
    }

    @objc func refreshNow() { Task { @MainActor in Store.shared.manualRefresh() } }
}
