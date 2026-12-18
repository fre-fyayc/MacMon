import AppKit
import MacMonKit
import SwiftUI

// MacMon
//   MacMon                      the app
//   APP_SNAPSHOT=<dir> MacMon   save PNGs of the window and every Settings tab in light and dark mode, then quit
//   APP_SEED=1 MacMon           show fixed sample apps instead of live data (tools/snap.sh)
//   MacMon --selftest           run the self-test and quit with 0 or 1 (tools/selftest.sh)
//   APP_ACCENT=<id> MacMon      run with another accent from Theme.all (UI/Theme.swift)
//   APP_GRID=1 MacMon           draw the grid and the layout probes over the window
//   APP_CLOSE_WINDOW=1 MacMon   close the window after 4 s, to measure the menu bar state (tools/measure.sh)

@main
struct MacMonApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var monitor = Monitor()

    var body: some Scene {
        // The title names the content (Apps); the Window menu lists it the same way.
        Window("Apps", id: "main") {
            ContentView()
                .environment(monitor)
                .environment(ListState.shared)
                .themed()
                .noInitialFocus()
                .overlay { if GridOverlay.enabled { GridOverlay() } }
                .frame(minWidth: monitor.showNetwork ? 776 : 680, minHeight: 360)
                .modifier(StartOnce(monitor: monitor))
        }
        .defaultSize(width: 760, height: 600)
        // Always open at launch: startup (sampling, the menu bar item) runs
        // when this window first appears. A window closed at quit would
        // otherwise stay closed, and MacMon would start without a menu bar item.
        .defaultLaunchBehavior(.presented)
        .restorationBehavior(.disabled)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .newItem) {}
            AppsCommands(monitor: monitor, state: ListState.shared)
            CommandGroup(after: .pasteboard) {
                Divider()
                Button("Find") { ListState.shared.findRequested = true }
                    .keyboardShortcut("f")
            }
            CommandGroup(after: .toolbar) {
                Picker("Sort by", selection: Binding { monitor.sortKey } set: { monitor.sortKey = $0 }) {
                    Text("CPU").tag(SortKey.cpu).keyboardShortcut("1")
                    Text("Memory").tag(SortKey.memory).keyboardShortcut("2")
                    Text("GPU").tag(SortKey.gpu).keyboardShortcut("3")
                }
                Toggle("Show System Processes", isOn: Binding { monitor.showSystem } set: { monitor.showSystem = $0 })
                Toggle("Show Network", isOn: Binding { monitor.showNetwork } set: { monitor.showNetwork = $0 })
                    .keyboardShortcut("n", modifiers: [.command, .option])
            }
        }

        Settings {
            SettingsView()
                .environment(monitor)
                .themed()
        }
        .windowResizability(.contentSize)
    }
}

/// Starts sampling, the self-test, or snapshot mode, once per launch.
private struct StartOnce: ViewModifier {
    let monitor: Monitor
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow
    @MainActor private static var started = false

    func body(content: Content) -> some View {
        content.task {
            guard !Self.started else { return }
            Self.started = true
            let openWindow = openWindow, openSettings = openSettings
            StatusItemController.shared.install(
                monitor: monitor,
                openMain: { AppDelegate.showMainWindow(openWindow) },
                openSettings: { openSettings() })
            if SeedData.requested {
                SeedData.show(in: monitor)
            } else {
                monitor.start()
            }
            // tools/measure.sh: close the window, to measure MacMon sitting in the menu bar.
            if ProcessInfo.processInfo.environment["APP_CLOSE_WINDOW"] == "1" {
                Task { try? await Task.sleep(for: .seconds(4)); NSApp.windows.first(where: AppDelegate.isMain)?.close() }
            }
            SelfTest.runIfRequested(monitor: monitor)
            Snapshot.runIfRequested(monitor: monitor, openSettings: openSettings)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var closeToken: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Started from a terminal, the process is not a foreground app yet.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        // Closing the main window leaves MacMon in the menu bar, without a Dock icon.
        closeToken = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: nil, queue: .main
        ) { note in
            // Delivered on the main queue, so the window stays on the main thread.
            nonisolated(unsafe) let object = note.object
            MainActor.assumeIsolated {
                guard let window = object as? NSWindow, AppDelegate.isMain(window) else { return }
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Clicking the Dock icon with no window open brings the window back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { true }

    /// The self-test's result becomes the exit code, after a normal quit.
    func applicationWillTerminate(_ notification: Notification) {
        if SelfTest.requested { exit(SelfTest.exitCode) }
    }

    static func isMain(_ window: NSWindow) -> Bool {
        window.identifier?.rawValue.hasPrefix("main") == true
    }

    static func showMainWindow(_ openWindow: OpenWindowAction) {
        NSApp.setActivationPolicy(.regular)
        openWindow(id: "main")
        NSApp.activate()
    }
}
