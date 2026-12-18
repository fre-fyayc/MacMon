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

    /// What Force Quit… is about to kill, waiting for the alert's answer.
    struct ForceQuitTarget: Identifiable {
        let name: String
        let pid: Int32
        /// For an app: macOS kills the app; its helpers follow.
        let app: NSRunningApplication?
        var id: Int32 { pid }

        var message: String {
            app == nil ? "Unsaved changes in this process will be lost. Process \(pid)."
                       : "Unsaved changes in this app will be lost."
        }
    }

    static func forceQuitTarget(_ app: AppGroup) -> ForceQuitTarget? {
        if let running = runningApp(app) {
            return ForceQuitTarget(name: AppInfo.name(for: app), pid: running.processIdentifier, app: running)
        }
        return nil
    }

    static func forceQuitTarget(_ process: ProcessSample) -> ForceQuitTarget {
        ForceQuitTarget(name: process.name, pid: process.pid, app: nil)
    }

    /// Kills at once. Returns a message for the person when macOS refuses.
    @discardableResult
    static func forceQuit(_ target: ForceQuitTarget) -> String? {
        if let app = target.app {
            if app.forceTerminate() { return nil }
        }
        if kill(target.pid, SIGKILL) == 0 || errno == ESRCH { return nil }
        return errno == EPERM
            ? "You don't have permission to quit “\(target.name)”."
            : "Unable to quit “\(target.name)”."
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
        if let target = AppActions.forceQuitTarget(app) {
            Button("Force Quit…") { ListState.shared.forceQuit = target }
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
        Button("Force Quit…") { ListState.shared.forceQuit = AppActions.forceQuitTarget(process) }
        if !process.path.isEmpty {
            Divider()
            Button("Show in Finder") { AppActions.showInFinder(process.path) }
        }
    }
}

/// The Apps menu in the menu bar: actions on the selected row.
/// Reads only the selection, never the live data: the menu would otherwise
/// be rebuilt on every refresh. The row is looked up when an item is chosen.
struct AppsCommands: Commands {
    let monitor: Monitor
    let state: ListState

    var body: some Commands {
        CommandMenu("Apps") {
            let isApp = state.selection?.hasPrefix("app:") == true && state.selection != RowID.app(AppGroup.systemID)
            Button("Quit App") {
                if case .app(let app) = current { AppActions.quit(app) }
            }
            .keyboardShortcut(.delete, modifiers: .command)
            .disabled(!isApp)
            Button("Force Quit…") {
                switch current {
                case .app(let app): state.forceQuit = AppActions.forceQuitTarget(app)
                case .process(let p): state.forceQuit = AppActions.forceQuitTarget(p)
                case nil: break
                }
            }
            .keyboardShortcut(.delete, modifiers: [.command, .option])
            .disabled(state.selection == nil || state.selection == RowID.app(AppGroup.systemID))
            Divider()
            Button("Show in Finder") {
                if let path = current?.finderPath { AppActions.showInFinder(path) }
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])
            .disabled(state.selection == nil || state.selection == RowID.app(AppGroup.systemID))
        }
    }

    @MainActor private var current: AppActions.Selected? {
        AppActions.selected(in: monitor.apps, state: state)
    }
}
