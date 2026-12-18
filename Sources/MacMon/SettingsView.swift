import SwiftUI

/// The Settings window (Command-Comma). One tab per topic. Each tab is a
/// grouped Form that sizes to its content.
struct SettingsView: View {
    @Bindable private var state = SettingsState.shared

    var body: some View {
        TabView(selection: $state.tab) {
            ForEach(SettingsTab.allCases) { tab in
                page(tab)
                    .tabItem { Label(tab.title, systemImage: tab.symbol) }
                    .tag(tab)
            }
        }
        .noInitialFocus()
    }

    @ViewBuilder
    private func page(_ tab: SettingsTab) -> some View {
        Form {
            switch tab {
            case .general: GeneralSettings()
            case .appearance: AppearanceSettings()
            }
        }
        .formStyle(.grouped)
        .fitsContent()
        .frame(width: 520)
    }
}

/// Which Settings tab is open. It reopens on the last one.
@Observable
final class SettingsState {
    static let shared = SettingsState()
    var tab: SettingsTab = SettingsTab(rawValue: UserDefaults.standard.string(forKey: "settings.tab") ?? "") ?? .general {
        didSet { UserDefaults.standard.set(tab.rawValue, forKey: "settings.tab") }
    }
}

/// The Settings tabs. Snapshot mode walks through every case.
enum SettingsTab: String, CaseIterable, Identifiable {
    case general, appearance

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .appearance: "Appearance"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "paintpalette"
        }
    }
}

struct GeneralSettings: View {
    @Environment(Monitor.self) private var monitor
    @AppStorage("menuBarStyle") private var menuBarStyle: MenuBarStyle = .numbers

    var body: some View {
        @Bindable var monitor = monitor
        Section {
            Picker("Refresh every", selection: $monitor.interval) {
                Text("1 second").tag(1.0)
                Text("2 seconds").tag(2.0)
                Text("5 seconds").tag(5.0)
            }
        } footer: {
            Text("How often the window and the menu bar panel update. Less often uses less energy.")
                .foregroundStyle(.secondary)
        }
        Section {
            Picker("Shows", selection: $menuBarStyle) {
                Text("CPU and memory").tag(MenuBarStyle.numbers)
                Text("CPU only").tag(MenuBarStyle.cpuOnly)
                Text("CPU graph and memory").tag(MenuBarStyle.graph)
                Text("Icon only").tag(MenuBarStyle.iconOnly)
            }
            .onChange(of: menuBarStyle) { _, style in StatusItemController.shared.style = style }
            Picker("Top apps in the panel", selection: $monitor.panelCount) {
                ForEach(Monitor.panelCounts, id: \.self) { Text("\($0)").tag($0) }
            }
        } header: {
            Text("Menu bar")
        } footer: {
            Text("The Mac's total CPU and memory, updated every 5 seconds. The graph shows the last 2½ minutes of CPU. Click the menu bar item to see the top apps.")
                .foregroundStyle(.secondary)
        }
        Section {
            Toggle("Show system processes", isOn: $monitor.showSystem)
            Toggle("Show network", isOn: $monitor.showNetwork)
        } footer: {
            Text("System: processes that belong to no app, like background services and the kernel; the totals always count them. Network: data in and out over Wi-Fi and Ethernet, for the whole Mac.")
                .foregroundStyle(.secondary)
        }
        LoginSection()
    }
}

/// S-016: Open MacMon at login, showing the system's real state.
private struct LoginSection: View {
    @Bindable private var login = LoginItem.shared

    var body: some View {
        Section {
            Toggle("Open MacMon at login", isOn: Binding { login.isOn } set: { login.set($0) })
        } footer: {
            VStack(alignment: .leading, spacing: Space.sm) {
                if let problem = login.problem {
                    Text(problem).foregroundStyle(.red)
                } else if login.needsApproval {
                    Text("Waiting for your approval in System Settings > General > Login Items.")
                        .foregroundStyle(.secondary)
                    Button("Open Login Items Settings") { login.openSystemSettings() }
                        .controlSize(.small)
                } else {
                    Text("Opens MacMon each time you log in to your Mac.")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .onAppear { login.refresh() }
    }
}
