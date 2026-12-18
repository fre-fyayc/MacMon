import MacMonKit
import SwiftUI

/// The main window: Mac totals, then one row per app (S-003, S-004, S-005).
struct ContentView: View {
    @Environment(Monitor.self) private var monitor
    @Environment(ListState.self) private var state
    @FocusState private var searchFocused: Bool

    var body: some View {
        @Bindable var state = state
        VStack(spacing: 0) {
            TotalsHeader(totals: monitor.totals, showNetwork: monitor.showNetwork)
            Divider()
            AppTable()
        }
        // S-011: live filter by app or process name; Escape clears.
        .searchable(text: $state.search, placement: .toolbar, prompt: "Search apps and processes")
        .searchFocused($searchFocused)
        .onChange(of: state.findRequested) { _, requested in
            if requested { searchFocused = true; state.findRequested = false }
        }
        .windowVisibility { monitor.windowVisible = $0 }
        .modifier(ForceQuitAlert())
    }
}

/// "Force Quit “Safari”?" Cancel is the default button, so Return and
/// Escape never kill anything; Force Quit needs a click (S-010).
private struct ForceQuitAlert: ViewModifier {
    @Environment(ListState.self) private var state

    func body(content: Content) -> some View {
        @Bindable var state = state
        content
            .alert("Force Quit “\(state.forceQuit?.name ?? "")”?",
                   isPresented: Binding { state.forceQuit != nil } set: { if !$0 { state.forceQuit = nil } },
                   presenting: state.forceQuit) { target in
                Button("Cancel", role: .cancel) {}
                    .keyboardShortcut(.defaultAction)
                Button("Force Quit", role: .destructive) {
                    if let problem = AppActions.forceQuit(target) { state.problem = problem }
                }
            } message: { target in
                Text(target.message)
            }
            .alert(state.problem ?? "",
                   isPresented: Binding { state.problem != nil } set: { if !$0 { state.problem = nil } }) {
                Button("OK", role: .cancel) {}
            }
    }
}

// MARK: - Totals (S-005)

struct TotalsHeader: View {
    let totals: SystemTotals
    /// S-021: a fourth total, network in and out.
    var showNetwork = false

    /// The panel's totals are their own grid area, apart from the window's.
    private var area: String { stacked ? "panel-totals" : "totals" }

    /// Each total's width in the window; the panel stretches them. Narrower
    /// with four, so the window stays under 800 pt.
    private var totalWidth: CGFloat? { stacked ? nil : showNetwork ? 160 : 192 }
    /// The menu bar panel stacks the totals, with its narrower 16 pt inset.
    var stacked = false

    var body: some View {
        let layout = stacked ? AnyLayout(VStackLayout(spacing: Space.md)) : AnyLayout(HStackLayout(alignment: .top, spacing: Space.section))
        layout {
            Total(title: "CPU",
                  value: Format.cpu(totals.cpuPercent),
                  fraction: (totals.cpuPercent ?? 0) / 100,
                  load: LoadLevel.totalCPU(totals.cpuPercent),
                  accessibility: "Total CPU \(Format.cpu(totals.cpuPercent))",
                  width: totalWidth)
                .gridProbe("cpu", area: area, edge: nil)
            Total(title: "Memory",
                  value: "\(Format.gigabytes(totals.memoryUsed)) of \(Format.gigabytes(totals.memoryTotal, digits: 0)) GB",
                  fraction: totals.memoryTotal == 0 ? 0 : Double(totals.memoryUsed) / Double(totals.memoryTotal),
                  load: LoadLevel(totals.pressure),
                  note: totals.pressure == .normal ? nil : "Memory pressure: \(pressureName)",
                  accessibility: "Memory \(Format.gigabytes(totals.memoryUsed)) of \(Format.gigabytes(totals.memoryTotal, digits: 0)) gigabytes used, pressure \(pressureName.lowercased())",
                  width: totalWidth)
                .help("Memory pressure: \(pressureName)")
                .gridProbe("memory", area: area, edge: nil)
            Total(title: "GPU",
                  value: Format.cpu(totals.gpuPercent),
                  fraction: (totals.gpuPercent ?? 0) / 100,
                  load: LoadLevel.totalCPU(totals.gpuPercent),
                  accessibility: "Total GPU \(Format.cpu(totals.gpuPercent))",
                  width: totalWidth)
                .gridProbe("gpu", area: area, edge: nil)
            if showNetwork {
                NetworkTotal(inRate: totals.networkIn, outRate: totals.networkOut, stacked: stacked, width: totalWidth)
                    .gridProbe("network", area: area, edge: nil)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, stacked ? Space.lg : Space.margin)
        .padding(.vertical, Space.lg)
        .gridArea(area, inset: stacked ? Space.lg : Space.margin)
    }

    private var pressureName: String {
        switch totals.pressure {
        case .normal: "Normal"
        case .warning: "Warning"
        case .critical: "Critical"
        }
    }

}

private struct Total: View {
    let title: String
    let value: String
    let fraction: Double
    let load: LoadLevel
    var note: String?
    let accessibility: String
    /// Fixed in the window, so the bars sit on the grid at any window width.
    var width: CGFloat?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                Text(title).font(.headline)
                Text(value)
                    .font(.body.monospacedDigit().weight(LoadColor.weight(load)))
                    .foregroundStyle(load == .normal ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
            }
            .lineLimit(1)
            Meter(fraction: fraction, tint: LoadColor.of(load), height: 8)
            // Under the bar, so every bar stays on one line across the header.
            if let note {
                Text(note)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(LoadColor.of(load))
                    .lineLimit(1)
            }
        }
        .frame(width: width, alignment: .leading)
        .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibility)
    }
}

/// Network in and out (S-021). No bar: there is no 100 % for bytes per
/// second. In the window "in" and "out" stack beside the title; in the panel
/// both fit on one line.
private struct NetworkTotal: View {
    let inRate: Double?
    let outRate: Double?
    let stacked: Bool
    let width: CGFloat?

    var body: some View {
        let down = "↓ " + Format.rate(inRate), up = "↑ " + Format.rate(outRate)
        HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
            Text("Network").font(.headline)
            Group {
                if stacked {
                    Text(down + "   " + up)
                } else {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(down)
                        Text(up)
                    }
                }
            }
            .font(.body.monospacedDigit())
            .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .frame(width: width, alignment: .leading)
        .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Network, in \(Format.rate(inRate)), out \(Format.rate(outRate))")
    }
}

/// A thin bar: a track with a filled part. Decorative; the number next to it
/// carries the meaning. Give `width` when it is known (list rows): then no
/// GeometryReader is needed.
struct Meter: View {
    static let rowWidth: CGFloat = 40

    var fraction: Double = 0
    /// Filled points for a fixed-width bar (list rows), from `Meter.points`.
    var filled: CGFloat?
    let tint: Color
    var height: CGFloat = 4
    var width: CGFloat?

    init(fraction: Double, tint: Color, height: CGFloat = 4) {
        self.fraction = fraction
        self.tint = tint
        self.height = height
    }

    init(filled: CGFloat, tint: Color, height: CGFloat, width: CGFloat) {
        self.filled = filled
        self.tint = tint
        self.height = height
        self.width = width
    }

    /// The filled length of a row bar, rounded to whole points, at least a dot when above zero.
    static func points(_ fraction: Double, width: CGFloat = rowWidth, height: CGFloat = 4) -> CGFloat {
        guard fraction > 0 else { return 0 }
        return max(height, (width * min(1, fraction)).rounded())
    }

    var body: some View {
        if let width, let filled {
            bar(width, filled: filled)
        } else {
            GeometryReader { geo in
                bar(geo.size.width, filled: Self.points(fraction, width: geo.size.width, height: height))
            }
            .frame(height: height)
        }
    }

    private func bar(_ width: CGFloat, filled: CGFloat) -> some View {
        Capsule().fill(.quaternary)
            .frame(width: width, height: height)
            .overlay(alignment: .leading) {
                Capsule().fill(tint).frame(width: filled)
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
