import ServiceManagement

/// Open MacMon at login (S-016), through `SMAppService.mainApp`. The status
/// is read from the system each time Settings opens, so a change made in
/// System Settings > General > Login Items shows up here too.
@Observable
final class LoginItem {
    static let shared = LoginItem()

    private(set) var status: SMAppService.Status = SMAppService.mainApp.status
    /// The last error, in words for the Settings footer.
    private(set) var problem: String?

    var isOn: Bool { status == .enabled || status == .requiresApproval }
    var needsApproval: Bool { status == .requiresApproval }

    func refresh() { status = SMAppService.mainApp.status }

    func set(_ on: Bool) {
        problem = nil
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            problem = "Unable to change Open at Login: \(error.localizedDescription)"
        }
        refresh()
    }

    func openSystemSettings() { SMAppService.openSystemSettingsLoginItems() }
}
