import AppKit
import MacMonKit
import SwiftUI

/// What people can do to an app or a process (S-009, S-010).
@MainActor
enum AppActions {
    /// The app as macOS runs it, if it is one (not a daemon, not System).
    static func runningApp(_ app: AppGroup) -> NSRunningApplication? {
        guard let path = app.bundlePath else { return nil }
        return NSWorkspace.shared.runningApplications.first { $0.bundleURL?.path == path }
    }

    /// Asks the app to quit, like Quit in its own menu. It may ask to save.
    static func quit(_ app: AppGroup) {
        runningApp(app)?.terminate()
    }

    static func showInFinder(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    /// The selected row, resolved against the current data.
    enum Selected {
        case app(AppGroup)
        case process(ProcessSample)

        var name: String {
            switch self {
            case .app(let app): AppInfo.name(for: app)
            case .process(let p): p.name
            }
        }

        var finderPath: String? {
            switch self {
            case .app(let app): app.bundlePath
            case .process(let p): p.path.isEmpty ? nil : p.path
            }
        }
    }

    static func selected(in apps: [AppGroup], state: ListState) -> Selected? {
        guard let id = state.selection else { return nil }
        for app in apps {
            if RowID.app(app.id) == id { return .app(app) }
            if let p = app.processes.first(where: { RowID.process($0.pid) == id }) { return .process(p) }
        }
        return nil
    }
}

/// Right-click menu on an app row. Shows only what applies.
struct AppActionsMenu: View {
    let app: AppGroup

    var body: some View {
        if AppActions.runningApp(app) != nil {
            Button("Quit") { AppActions.quit(app) }
        }
        if let path = app.bundlePath {
            Divider()
            Button("Show in Finder") { AppActions.showInFinder(path) }
        }
    }
}

/// Right-click menu on a process row.
struct ProcessActionsMenu: View {
    let process: ProcessSample

    var body: some View {
        if !process.path.isEmpty {
            Button("Show in Finder") { AppActions.showInFinder(process.path) }
        }
    }
}

/// The Apps menu in the menu bar: actions on the selected row.
struct AppsCommands: Commands {
    let monitor: Monitor
    let state: ListState

    var body: some Commands {
        CommandMenu("Apps") {
            let selected = AppActions.selected(in: monitor.apps, state: state)
            let app: AppGroup? = if case .app(let a) = selected { a } else { nil }
            Button(selected.map { "Quit “\($0.name)”" } ?? "Quit") {
                if let app { AppActions.quit(app) }
            }
            .keyboardShortcut(.delete, modifiers: .command)
            .disabled(app.flatMap(AppActions.runningApp) == nil)
            Divider()
            Button("Show in Finder") {
                if let path = selected?.finderPath { AppActions.showInFinder(path) }
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])
            .disabled(selected?.finderPath == nil)
        }
    }
}
