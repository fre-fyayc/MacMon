import Foundation

/// What the person asked the list to show (S-008, S-011, S-012).
public struct ListQuery: Sendable {
    public var search: String
    public var showSystem: Bool
    /// Ids of apps whose processes are open.
    public var expanded: Set<String>

    public init(search: String = "", showSystem: Bool = true, expanded: Set<String> = []) {
        self.search = search
        self.showSystem = showSystem
        self.expanded = expanded
    }
}

/// One app as the list shows it.
public struct VisibleApp: Sendable {
    public let app: AppGroup
    public let name: String
    /// The chevron points down: the app is open and has more than one process.
    public let open: Bool
    /// The process rows under the app; empty when none show.
    public let processes: [ProcessSample]
}

/// Which apps and processes the window and the menu bar panel show. Pure
/// rules, so they have unit tests; the views only format the result.
public enum ListRules {
    /// The window's list. An app matches the search by its name; an app with
    /// a matching process stays too, opened on just the matches.
    public static func visible(_ apps: [AppGroup], query: ListQuery,
                               name: (AppGroup) -> String) -> [VisibleApp] {
        let search = query.search.trimmingCharacters(in: .whitespaces)
        var result: [VisibleApp] = []
        for app in apps {
            if app.isSystem, !query.showSystem { continue }
            let appName = name(app)
            var open = query.expanded.contains(app.id)
            var processes = app.processes
            if !search.isEmpty, !appName.localizedStandardContains(search) {
                processes = processes.filter { $0.name.localizedStandardContains(search) }
                if processes.isEmpty { continue }
                open = true
            }
            let showsProcesses = open && (app.processes.count > 1 || !search.isEmpty)
            result.append(VisibleApp(app: app, name: appName, open: open && app.processes.count > 1,
                                     processes: showsProcesses ? processes : []))
        }
        return result
    }

    /// The menu bar panel's top apps, highest first by `key`.
    public static func top(_ apps: [AppGroup], by key: SortKey, count: Int, showSystem: Bool) -> [AppGroup] {
        Array(AppGrouping.sorted(apps.filter { showSystem || !$0.isSystem }, by: key).prefix(count))
    }
}
