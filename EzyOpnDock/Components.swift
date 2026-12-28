import Charts
import SwiftUI

struct Card<Content: View>: View {
    var title: String?
    var icon: String = ""
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title { Label(title, systemImage: icon).font(.headline) }
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12).fill(.background.secondary))
    }
}

struct StatTile: View {
    let value: String
    let title: String
    let icon: String
    var tint: Color = .primary
    var action: (() -> Void)?

    var body: some View {
        Button { action?() } label: {
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: icon).foregroundStyle(tint == .primary ? .secondary : tint)
                Text(value).font(.system(.title2, design: .rounded).weight(.semibold)).foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.6)
                Text(title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(.background.secondary))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(action != nil)
    }
}

/// Coloured dot with its meaning for VoiceOver
struct StateDot: View {
    let state: String

    var body: some View {
        Circle().fill(color).frame(width: 9, height: 9).accessibilityLabel(Self.words[state] ?? state)
    }
    private var color: Color {
        switch state {
        case "ok", "call": return .green
        case "bad": return .red
        case "warn", "busy": return .orange
        case "info": return .blue
        default: return .gray.opacity(0.6)
        }
    }
    static let words = ["ok": "Attiva", "bad": "Ferma", "warn": "Da controllare", "off": "Spenta", "wait": "In attesa", "info": "Nota", "busy": "Occupato", "unknown": "Sconosciuto", "call": "In chiamata"]
}

struct TrafficChart: View {
    let hours: [TrafficHour]

    var body: some View {
        Chart(hours) { h in
            BarMark(x: .value("Ora", h.date, unit: .hour), y: .value("Byte", h.down)).foregroundStyle(by: .value("Verso", "Scaricati"))
            BarMark(x: .value("Ora", h.date, unit: .hour), y: .value("Byte", h.up)).foregroundStyle(by: .value("Verso", "Inviati"))
        }
        .chartForegroundStyleScale(["Scaricati": Color.accentColor, "Inviati": Color.orange])
        .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { if let b = v.as(Double.self) { Text(Fmt.bytes(b)) } } } }
        .chartXAxis { AxisMarks(values: .stride(by: .hour, count: 4)) { _ in AxisGridLine(); AxisValueLabel(format: Date.FormatStyle(locale: Fmt.locale).hour()) } }
        .frame(height: 180)
    }
}

/// Loads a page of EzyOpn while the section is visible, and tells when it can't.
struct PageView<Content: View>: View {
    @EnvironmentObject var store: Store
    let page: Page
    @ViewBuilder var content: (JSON) -> Content

    var body: some View {
        Group {
            if let json = store.pages[page] {
                if let error = store.pageErrors[page] { Label(error, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange) }
                content(json)
            } else if let error = store.pageErrors[page] {
                ContentUnavailableView("Non disponibile", systemImage: "exclamationmark.triangle", description: Text(error))
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 80)
            }
        }
        .onAppear {
            store.show(page)
            Task { await store.load(page) }
        }
        .onDisappear { store.hide(page) }
    }
}

struct Section_<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) { content }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }
}

struct WebLink: View {
    @EnvironmentObject var store: Store
    let title: String
    var page = ""
    var body: some View {
        if let url = store.webURL(page) {
            Link(destination: url) { Label(title, systemImage: "arrow.up.right.square") }.help("Si apre nel browser")
        }
    }
}

/// Pause, block, free: the same menu wherever a device appears.
struct DeviceActions: View {
    @EnvironmentObject var store: Store
    let mac: String
    let name: String
    let held: Bool
    var untouchable = false
    let askBlock: () -> Void

    var body: some View {
        if held { Button("Libera", systemImage: "play.fill") { Task { await store.hold(mac, nil) } } }
        Menu("Pausa Internet", systemImage: "pause.fill") {
            ForEach([15, 30, 60, 120, 480], id: \.self) { m in
                Button(Fmt.minutes(m)) { Task { await store.hold(mac, .pause, minutes: m) } }
            }
            Button("Senza scadenza") { Task { await store.hold(mac, .pause) } }
        }
        .disabled(untouchable || !store.hasControl)
        Button("Blocca…", systemImage: "hand.raised.fill", role: .destructive, action: askBlock)
            .disabled(untouchable || !store.hasControl)
    }
}

extension View {
    /// Asks before blocking a device: the block has no end.
    func confirmBlock(_ target: Binding<BlockTarget?>, store: Store) -> some View {
        confirmationDialog("Bloccare \(target.wrappedValue?.name ?? "")?", isPresented: Binding(get: { target.wrappedValue != nil }, set: { if !$0 { target.wrappedValue = nil } }),
                           presenting: target.wrappedValue) { t in
            Button("Blocca", role: .destructive) { Task { await store.hold(t.mac, .block) } }
            Button("Annulla", role: .cancel) {}
        } message: { _ in Text("Resta senza Internet finché non lo liberi.") }
    }
}

struct BlockTarget: Identifiable {
    var mac, name: String
    var id: String { mac }
}
