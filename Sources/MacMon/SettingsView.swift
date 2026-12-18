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

    var body: some View {
        @Bindable var monitor = monitor
        Section {
            Picker("Refresh every", selection: $monitor.interval) {
                Text("1 second").tag(1.0)
                Text("2 seconds").tag(2.0)
                Text("5 seconds").tag(5.0)
            }
        } footer: {
            Text("How often the window updates. Less often uses less energy. The menu bar shows the Mac's total CPU and memory and updates every 5 seconds.")
                .foregroundStyle(.secondary)
        }
        Section {
            Toggle("Show system processes", isOn: $monitor.showSystem)
        } footer: {
            Text("Processes that belong to no app: background services and the kernel. The totals always count them.")
                .foregroundStyle(.secondary)
        }
    }
}
