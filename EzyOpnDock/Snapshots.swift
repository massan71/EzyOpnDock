#if DEBUG
import AppKit
import SwiftUI

/// Debug builds only: with EZYOPN_SNAPSHOTS set, saves a picture of every section in the
/// app's temporary folder and quits. Used to check the interface against a demo server.
@MainActor
enum Snapshots {
    static func runIfAsked() async {
        guard ProcessInfo.processInfo.environment["EZYOPN_SNAPSHOTS"] != nil else { return }
        let store = Store.shared
        for _ in 0..<100 where !store.home.exists { try? await Task.sleep(for: .milliseconds(100)) }
        for (i, item) in SidebarItem.allCases.enumerated() {
            store.requestedSection = item
            try? await Task.sleep(for: .seconds(1.5))
            if let view = NSApp.windows.first(where: { $0.isVisible && $0.styleMask.contains(.titled) })?.contentView { save(view, "\(i)-\(item)") }
        }
        await picture(DeviceDetailView(mac: store.devices.first?.mac ?? ""), "device")
        if let id = store.pages[.trap]?["visits"].array.first(where: { $0["verdict"].text == "ai" })?["id"].string { await picture(VisitView(id: id), "visit") }
        await picture(MenuBarView(), "menubar")
        await picture(SettingsView(), "settings")
        print("SNAPSHOTS", NSTemporaryDirectory(), store.errorMessage ?? "-")
        NSApp.terminate(nil)
    }

    private static func picture(_ view: some View, _ name: String) async {
        let host = NSHostingView(rootView: view.environmentObject(Store.shared).environment(\.locale, Fmt.locale))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        try? await Task.sleep(for: .seconds(2))
        save(host, name)
        window.close()
    }

    private static func save(_ view: NSView, _ name: String) {
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: NSTemporaryDirectory() + name + ".png"))
    }
}
#endif
