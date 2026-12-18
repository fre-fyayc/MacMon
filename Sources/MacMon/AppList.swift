import MacMonKit
import SwiftUI

/// What the list shows besides the data: selection, open apps, search.
/// Shared with the menu commands and snapshot mode.
@Observable
final class ListState {
    static let shared = ListState()

    /// `RowID` of the selected row.
    var selection: String?
    /// App ids whose processes are shown.
    var expanded: Set<String> = []
    var search = ""
    /// Set by Edit > Find (⌘F); the search field takes focus and resets it.
    var findRequested = false
    /// Waiting for the Force Quit alert (S-010).
    var forceQuit: AppActions.ForceQuitTarget?
    /// A problem to show in an alert, like a missing permission.
    var problem: String?

    func toggle(_ appID: String) {
        if expanded.contains(appID) { expanded.remove(appID) } else { expanded.insert(appID) }
    }
}

/// Row ids: apps and processes share one list and one selection.
enum RowID {
    static func app(_ id: String) -> String { "app:" + id }
    static func process(_ pid: Int32) -> String { "pid:\(pid)" }
}

// MARK: - Rows

/// One line in the list: an app, or one of its processes under it.
enum ListRow: Identifiable, Equatable {
    case app(AppRowModel)
    case process(ProcessRowModel)

    var id: String {
        switch self {
        case .app(let row): RowID.app(row.id)
        case .process(let row): RowID.process(row.process.pid)
        }
    }
}

struct AppRowModel: Equatable {
    let id: String
    let app: AppGroup
    let name: String
    let processCount: Int
    let cpuText: String
    let cpuBar: CGFloat
    let cpuLoad: LoadLevel
    let memoryText: String
    let memoryBar: CGFloat
    let memoryLoad: LoadLevel
    let gpuText: String
    let gpuBar: CGFloat
    let gpuLoad: LoadLevel
    let striped: Bool
    let expanded: Bool
    let selected: Bool

    /// Only what is drawn; the samples inside `app` change every tick.
    static func == (a: Self, b: Self) -> Bool {
        a.id == b.id && a.name == b.name && a.processCount == b.processCount
            && a.cpuText == b.cpuText && a.cpuBar == b.cpuBar && a.cpuLoad == b.cpuLoad
            && a.memoryText == b.memoryText && a.memoryBar == b.memoryBar && a.memoryLoad == b.memoryLoad
            && a.gpuText == b.gpuText && a.gpuBar == b.gpuBar && a.gpuLoad == b.gpuLoad
            && a.striped == b.striped && a.expanded == b.expanded && a.selected == b.selected
    }
}

struct ProcessRowModel: Equatable {
    let process: ProcessSample
    let cpuText: String
    let cpuBar: CGFloat
    let memoryText: String
    let memoryBar: CGFloat
    let gpuText: String
    let gpuBar: CGFloat
    let selected: Bool

    static func == (a: Self, b: Self) -> Bool {
        a.process.pid == b.process.pid && a.process.name == b.process.name
            && a.cpuText == b.cpuText && a.cpuBar == b.cpuBar
            && a.memoryText == b.memoryText && a.memoryBar == b.memoryBar
            && a.gpuText == b.gpuText && a.gpuBar == b.gpuBar && a.selected == b.selected
    }
}

extension ListRow {
    /// The rows for the current data: rounded to what can be seen, so a row
    /// that looks the same as last time is equal and SwiftUI skips it.
    /// Process rows exist only for open apps.
    @MainActor
    static func build(apps: [AppGroup], memoryTotal total: UInt64, state: ListState, showSystem: Bool) -> [ListRow] {
        let query = state.search.trimmingCharacters(in: .whitespaces)
        var rows: [ListRow] = []
        var index = 0
        for app in apps {
            if app.isSystem, !showSystem { continue }
            let name = AppInfo.name(for: app)
            var open = state.expanded.contains(app.id)
            var processes = app.processes
            if !query.isEmpty, !name.localizedStandardContains(query) {
                // An app with a matching process stays, opened on the matches.
                processes = processes.filter { $0.name.localizedStandardContains(query) }
                if processes.isEmpty { continue }
                open = true
            }
            func fraction(_ bytes: UInt64) -> Double { total == 0 ? 0 : Double(bytes) / Double(total) }
            rows.append(.app(AppRowModel(
                id: app.id, app: app, name: name,
                processCount: app.processes.count,
                cpuText: Format.cpu(app.cpuPercent),
                cpuBar: Meter.points((app.cpuPercent ?? 0) / 100),
                cpuLoad: app.isSystem ? .normal : LoadLevel.cpu(app.cpuPercent),
                memoryText: Format.memory(app.memory),
                memoryBar: Meter.points(fraction(app.memory)),
                memoryLoad: app.isSystem ? .normal : LoadLevel.memory(app.memory, of: total),
                gpuText: Format.cpu(app.gpuPercent),
                gpuBar: Meter.points((app.gpuPercent ?? 0) / 100),
                gpuLoad: LoadLevel.cpu(app.gpuPercent),
                striped: !index.isMultiple(of: 2),
                expanded: open && app.processes.count > 1,
                selected: state.selection == RowID.app(app.id))))
            index += 1
            guard open, app.processes.count > 1 || !query.isEmpty else { continue }
            for p in processes {
                rows.append(.process(ProcessRowModel(
                    process: p,
                    cpuText: Format.cpu(p.cpuPercent),
                    cpuBar: Meter.points((p.cpuPercent ?? 0) / 100),
                    memoryText: Format.memory(p.memory),
                    memoryBar: Meter.points(fraction(p.memory)),
                    gpuText: Format.cpu(p.gpuPercent),
                    gpuBar: Meter.points((p.gpuPercent ?? 0) / 100),
                    selected: state.selection == RowID.process(p.pid))))
            }
        }
        return rows
    }
}

// MARK: - The list (S-003, S-004, S-008)

/// One row per app, and its processes under it when open. A plain stack of
/// fixed-height rows instead of a Table: a Table reworks its NSTableView on
/// every refresh, which cost MacMon about 3 % CPU.
struct AppTable: View {
    @Environment(Monitor.self) private var monitor
    @Environment(ListState.self) private var state
    static let rowHeight: CGFloat = 28
    static let processRowHeight: CGFloat = 24
    static let numberColumn: CGFloat = 140
    /// Chevron column before the icon.
    static let disclosure: CGFloat = 16

    var body: some View {
        let rows = ListRow.build(apps: monitor.apps, memoryTotal: monitor.totals.memoryTotal,
                                 state: state, showSystem: monitor.showSystem)
        VStack(spacing: 0) {
            header
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(rows) { row in
                            switch row {
                            case .app(let model): AppRow(row: model).equatable()
                            case .process(let model): ProcessRow(row: model).equatable()
                            }
                        }
                    }
                }
                .focusable()
                .focusEffectDisabled()
                .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow]) { press in
                    handle(press.key, rows: rows, proxy: proxy)
                }
            }
            .overlay { overlay(empty: rows.isEmpty) }
        }
        .transaction { $0.animation = nil }
    }

    @ViewBuilder
    private func overlay(empty: Bool) -> some View {
        if monitor.apps.isEmpty {
            // Only while visible: a spinner animates even in a hidden window.
            if monitor.windowVisible { ProgressView().controlSize(.small) }
        } else if empty, !state.search.isEmpty {
            ContentUnavailableView.search(text: state.search)
        }
    }

    /// ↑ ↓ move the selection; → opens the selected app, ← closes it (or
    /// jumps from a process to its app).
    private func handle(_ key: KeyEquivalent, rows: [ListRow], proxy: ScrollViewProxy) -> KeyPress.Result {
        let ids = rows.map(\.id)
        let current = state.selection.flatMap { ids.firstIndex(of: $0) }
        switch key {
        case .downArrow, .upArrow:
            let next = key == .downArrow ? (current.map { $0 + 1 } ?? 0) : (current.map { $0 - 1 } ?? 0)
            guard ids.indices.contains(next) else { return .handled }
            state.selection = ids[next]
            proxy.scrollTo(ids[next])
        case .rightArrow, .leftArrow:
            guard let current else { return .ignored }
            switch rows[current] {
            case .app(let app):
                if key == .rightArrow, !app.expanded, app.processCount > 1 { state.expanded.insert(app.id) }
                if key == .leftArrow, app.expanded { state.expanded.remove(app.id) }
            case .process:
                // ← from a process selects its app.
                if key == .leftArrow, let owner = rows[..<current].last(where: { if case .app = $0 { true } else { false } }) {
                    state.selection = owner.id
                    proxy.scrollTo(owner.id)
                }
            }
        default:
            return .ignored
        }
        return .handled
    }

    private var header: some View {
        HStack(spacing: 0) {
            Text("App")
                .padding(.leading, Self.disclosure)
                .frame(maxWidth: .infinity, alignment: .leading)
            SortHeader(title: "CPU", key: .cpu, shortcut: "⌘1")
                .frame(width: Self.numberColumn, alignment: .leading)
            SortHeader(title: "Memory", key: .memory, shortcut: "⌘2")
                .frame(width: Self.numberColumn, alignment: .leading)
            SortHeader(title: "GPU", key: .gpu, shortcut: "⌘3")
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
    @State private var hovering = false

    var body: some View {
        let active = monitor.sortKey == key
        Button {
            monitor.sortKey = key
        } label: {
            HStack(spacing: Space.xs) {
                Text(title)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.bold))
                    // Hover shows where a click would sort; never shifts the layout.
                    .opacity(active ? 1 : hovering ? 0.5 : 0)
            }
            .frame(width: 72, alignment: .trailing)
            .foregroundStyle(active ? Palette.accentText : hovering ? .primary : .secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Sort by \(title), highest first (\(shortcut))")
        .accessibilityLabel(active ? "\(title), sorted, highest first" : title)
    }
}

// MARK: - Row views

private struct AppRow: View, Equatable {
    let row: AppRowModel

    var body: some View {
        HStack(spacing: 0) {
            Disclosure(open: row.expanded, visible: row.processCount > 1, appID: row.id)
            AppNameCell(row: row)
                .frame(maxWidth: .infinity, alignment: .leading)
            NumberCell(text: row.cpuText, bar: row.cpuBar, load: row.cpuLoad)
                .help(row.app.isSystem ? "Includes processes MacMon can't read without admin rights." : "")
            NumberCell(text: row.memoryText, bar: row.memoryBar, load: row.memoryLoad)
            NumberCell(text: row.gpuText, bar: row.gpuBar, load: row.gpuLoad)
        }
        .padding(.horizontal, Space.margin)
        .frame(height: AppTable.rowHeight)
        .rowBackground(selected: row.selected, striped: row.striped)
        .contentShape(Rectangle())
        .onTapGesture { ListState.shared.selection = RowID.app(row.id) }
        .contextMenu { AppActionsMenu(app: row.app) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.name), CPU \(row.cpuText), Memory \(row.memoryText), GPU \(row.gpuText)"
            + (row.processCount > 1 ? ", \(row.processCount) processes, \(row.expanded ? "open" : "closed")" : ""))
        .accessibilityAddTraits(row.selected ? .isSelected : [])
    }
}

private struct ProcessRow: View, Equatable {
    let row: ProcessRowModel

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: Space.sm) {
                Text(row.process.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(row.process.name)
                Text(verbatim: "\(row.process.pid)")
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
            }
            // Indented past the chevron and the app icon.
            .padding(.leading, AppTable.disclosure + Space.xl + Space.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            NumberCell(text: row.cpuText, bar: row.cpuBar)
            NumberCell(text: row.memoryText, bar: row.memoryBar)
            NumberCell(text: row.gpuText, bar: row.gpuBar)
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(.horizontal, Space.margin)
        .frame(height: AppTable.processRowHeight)
        .rowBackground(selected: row.selected, striped: false)
        .contentShape(Rectangle())
        .onTapGesture { ListState.shared.selection = RowID.process(row.process.pid) }
        .contextMenu { ProcessActionsMenu(process: row.process) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.process.name), process \(row.process.pid), CPU \(row.cpuText), Memory \(row.memoryText), GPU \(row.gpuText)")
        .accessibilityAddTraits(row.selected ? .isSelected : [])
    }
}

/// The chevron that shows or hides an app's processes.
private struct Disclosure: View {
    let open: Bool
    let visible: Bool
    let appID: String

    var body: some View {
        Button {
            ListState.shared.toggle(appID)
        } label: {
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .rotationEffect(.degrees(open ? 90 : 0))
                .frame(width: AppTable.disclosure, height: AppTable.rowHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(visible ? 1 : 0)
        .disabled(!visible)
        .help(open ? "Hide processes (←)" : "Show processes (→)")
        .accessibilityLabel(open ? "Hide processes" : "Show processes")
    }
}

private struct AppNameCell: View {
    let row: AppRowModel

    var body: some View {
        HStack(spacing: Space.sm) {
            Group {
                if let icon = AppInfo.icon(for: row.app) {
                    Image(nsImage: icon).resizable()
                } else {
                    Image(systemName: "gearshape.2").foregroundStyle(.secondary)
                }
            }
            .frame(width: 20, height: 20)
            .accessibilityHidden(true)
            Text(row.name)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(row.name)
            if row.processCount > 1 {
                Text("\(row.processCount)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.tertiary)
                    .help("\(row.processCount) processes")
            }
        }
    }
}

/// A number and its bar, in one fixed-width column.
private struct NumberCell: View {
    let text: String
    let bar: CGFloat
    var load: LoadLevel = .normal

    var body: some View {
        HStack(spacing: Space.sm) {
            Text(text)
                .monospacedDigit()
                .fontWeight(LoadColor.weight(load))
                .frame(width: 72, alignment: .trailing)
            Meter(filled: bar, tint: LoadColor.of(load), height: 4, width: Meter.rowWidth)
                .accessibilityHidden(true)
        }
        .frame(width: AppTable.numberColumn, alignment: .leading)
    }
}

private extension View {
    func rowBackground(selected: Bool, striped: Bool) -> some View {
        background {
            if selected {
                RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                    .fill(Surface.selection)
                    .padding(.horizontal, Space.sm)
            } else if striped {
                Surface.stripe
            }
        }
    }
}
