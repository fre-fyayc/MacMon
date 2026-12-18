import MacMonKit
import SwiftUI

/// The main window: Mac totals, then one row per app (S-003, S-004, S-005).
struct ContentView: View {
    @Environment(Monitor.self) private var monitor

    var body: some View {
        VStack(spacing: 0) {
            TotalsHeader(totals: monitor.totals)
            Divider()
            AppTable()
        }
        .windowVisibility { monitor.windowVisible = $0 }
    }
}

// MARK: - Totals (S-005)

struct TotalsHeader: View {
    let totals: SystemTotals

    var body: some View {
        HStack(spacing: Space.section) {
            Total(title: "CPU",
                  value: Format.cpu(totals.cpuPercent),
                  fraction: (totals.cpuPercent ?? 0) / 100,
                  tint: Palette.accent,
                  accessibility: "Total CPU \(Format.cpu(totals.cpuPercent))")
                .gridProbe("cpu", area: "totals", edge: nil)
            Total(title: "Memory",
                  value: "\(Format.gigabytes(totals.memoryUsed)) of \(Format.gigabytes(totals.memoryTotal, digits: 0)) GB",
                  fraction: totals.memoryTotal == 0 ? 0 : Double(totals.memoryUsed) / Double(totals.memoryTotal),
                  tint: pressureTint,
                  note: totals.pressure == .normal ? nil : "Memory pressure: \(pressureName)",
                  accessibility: "Memory \(Format.gigabytes(totals.memoryUsed)) of \(Format.gigabytes(totals.memoryTotal, digits: 0)) gigabytes used, pressure \(pressureName.lowercased())")
                .help("Memory pressure: \(pressureName)")
                .gridProbe("memory", area: "totals", edge: nil)
        }
        .padding(.horizontal, Space.margin)
        .padding(.vertical, Space.lg)
        .gridArea("totals")
    }

    private var pressureName: String {
        switch totals.pressure {
        case .normal: "Normal"
        case .warning: "Warning"
        case .critical: "Critical"
        }
    }

    private var pressureTint: Color {
        switch totals.pressure {
        case .normal: Palette.accent
        case .warning: .yellow
        case .critical: .red
        }
    }
}

private struct Total: View {
    let title: String
    let value: String
    let fraction: Double
    let tint: Color
    var note: String?
    let accessibility: String

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                Text(title).font(.headline)
                Text(value).font(.body.monospacedDigit()).foregroundStyle(.secondary)
                if let note {
                    Text(note).font(.callout.weight(.semibold)).foregroundStyle(tint)
                }
            }
            Meter(fraction: fraction, tint: tint, height: 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibility)
    }
}

// MARK: - App list (S-003, S-004)

/// One row per app. A plain stack of fixed-height rows instead of a Table:
/// a Table reworks its NSTableView on every refresh, which cost MacMon
/// about 3 % CPU. This draws only the rows on screen and nothing else.
struct AppTable: View {
    @Environment(Monitor.self) private var monitor
    static let rowHeight: CGFloat = 28
    static let numberColumn: CGFloat = 140

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(monitor.apps.enumerated()), id: \.element.id) { index, app in
                        AppRow(app: app, memoryTotal: monitor.totals.memoryTotal)
                            .frame(height: Self.rowHeight)
                            .padding(.horizontal, Space.margin)
                            .background(index.isMultiple(of: 2) ? Color.clear : Color.primary.opacity(0.035))
                    }
                }
            }
            .overlay {
                // Only while visible: a spinner animates even in a hidden window.
                if monitor.apps.isEmpty, monitor.windowVisible { ProgressView().controlSize(.small) }
            }
        }
        .transaction { $0.animation = nil }
    }

    private var header: some View {
        HStack(spacing: 0) {
            Text("App")
                .frame(maxWidth: .infinity, alignment: .leading)
            SortHeader(title: "CPU", key: .cpu, shortcut: "⌘1")
                .frame(width: Self.numberColumn, alignment: .leading)
            SortHeader(title: "Memory", key: .memory, shortcut: "⌘2")
                .frame(width: Self.numberColumn, alignment: .leading)
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, Space.margin)
        .frame(height: 28)
    }
}

/// A column header that sorts the list by its column, highest first (S-004).
private struct SortHeader: View {
    @Environment(Monitor.self) private var monitor
    let title: String
    let key: SortKey
    let shortcut: String

    var body: some View {
        let active = monitor.sortKey == key
        Button {
            monitor.sortKey = key
        } label: {
            HStack(spacing: Space.xs) {
                Text(title)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.bold))
                    .opacity(active ? 1 : 0)
            }
            .frame(minWidth: 64, alignment: .trailing)
            .foregroundStyle(active ? Palette.accentText : .secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Sort by \(title), highest first (\(shortcut))")
        .accessibilityLabel(active ? "\(title), sorted, highest first" : title)
    }
}

private struct AppRow: View {
    let app: AppGroup
    let memoryTotal: UInt64

    var body: some View {
        HStack(spacing: 0) {
            AppNameCell(app: app)
                .frame(maxWidth: .infinity, alignment: .leading)
            NumberCell(text: Format.cpu(app.cpuPercent), fraction: (app.cpuPercent ?? 0) / 100)
                .frame(width: AppTable.numberColumn, alignment: .leading)
                .help(app.isSystem ? "Includes processes MacMon can't read without admin rights." : "")
            NumberCell(text: Format.memory(app.memory),
                       fraction: memoryTotal == 0 ? 0 : Double(app.memory) / Double(memoryTotal))
                .frame(width: AppTable.numberColumn, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(AppInfo.name(for: app)), CPU \(Format.cpu(app.cpuPercent)), Memory \(Format.memory(app.memory))")
    }
}

private struct AppNameCell: View {
    let app: AppGroup

    var body: some View {
        let name = AppInfo.name(for: app)
        HStack(spacing: Space.sm) {
            Group {
                if let icon = AppInfo.icon(for: app) {
                    Image(nsImage: icon).resizable()
                } else {
                    Image(systemName: "gearshape.2").foregroundStyle(.secondary)
                }
            }
            .frame(width: 20, height: 20)
            .accessibilityHidden(true)
            Text(name)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(name)
            if app.processes.count > 1 {
                Text("\(app.processes.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.tertiary)
                    .help("\(app.processes.count) processes")
            }
        }
    }
}

private struct NumberCell: View {
    let text: String
    let fraction: Double

    var body: some View {
        HStack(spacing: Space.sm) {
            Text(text)
                .font(.body.monospacedDigit())
                .frame(minWidth: 64, alignment: .trailing)
            Meter(fraction: fraction, tint: Palette.accent, height: 4, width: 40)
                .accessibilityHidden(true)
        }
    }
}

/// A thin bar: a track with a filled part. Decorative; the number next to it
/// carries the meaning. Give `width` when it is known (list rows): then no
/// GeometryReader is needed.
struct Meter: View {
    let fraction: Double
    let tint: Color
    var height: CGFloat = 4
    var width: CGFloat?

    var body: some View {
        if let width {
            bar(width)
        } else {
            GeometryReader { geo in bar(geo.size.width) }.frame(height: height)
        }
    }

    private func bar(_ width: CGFloat) -> some View {
        Capsule().fill(.quaternary)
            .frame(width: width, height: height)
            .overlay(alignment: .leading) {
                Capsule().fill(tint)
                    .frame(width: max(fraction > 0 ? height : 0, width * min(1, max(0, fraction))))
            }
    }
}

// MARK: - Window visibility (S-007)

extension View {
    /// Reports whether the window is on screen: false when closed, minimized,
    /// on another Space, or fully covered. Sampling stops while it is false.
    func windowVisibility(_ action: @escaping (Bool) -> Void) -> some View {
        background(VisibilityHook(action: action))
            .onDisappear { action(false) }
    }
}

private struct VisibilityHook: NSViewRepresentable {
    let action: (Bool) -> Void

    func makeNSView(context: Context) -> NSView { Probe(action: action) }
    func updateNSView(_ nsView: NSView, context: Context) {}

    final class Probe: NSView {
        let action: (Bool) -> Void
        private var token: NSObjectProtocol?

        init(action: @escaping (Bool) -> Void) {
            self.action = action
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError() }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let token { NotificationCenter.default.removeObserver(token) }
            token = nil
            guard let window else { return }
            token = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.report() }
            }
            report()
        }

        private func report() {
            guard let window else { return }
            action(window.isVisible && window.occlusionState.contains(.visible))
        }
    }
}
