# Architecture review, 2026-12-18 (end of M2)

Survey: 2,700 lines of Swift. Largest file `AppList.swift` (411). Two targets:
`MacMonKit` (sampling, grouping, load levels; no UI; unit-tested) and `MacMon`
(SwiftUI + AppKit). Churn is in `SelfTest.swift`, `ContentView.swift`,
`App.swift`: each story adds a self-test step and a command, as intended.
No duplicated private structs, no pass-through wrappers, no slow work on the
main thread (a full sample is ~6 ms every 2 s, only while the window shows).

Result: the code is in good shape for M3. No `Strong` candidate, so nothing
was refactored unattended.

## List rules in MacMonKit  [Worth exploring]

Files: Sources/MacMon/AppList.swift (`ListRow.build`, 60 lines)
Signal: pure logic inside the app target, testable only by the self-test.
Problem: search matching, the System toggle, auto-opening an app on a process
match, and striping live next to SwiftUI types. Changing the search rule
(say, matching the bundle id) needs a full app run to test.
Proposal:
```swift
// MacMonKit
public struct ListQuery: Sendable { public var search: String; public var showSystem: Bool; public var expanded: Set<String> }
public struct VisibleApp: Sendable { public let app: AppGroup; public let processes: [ProcessSample]; public let open: Bool }
public enum ListRules { public static func visible(_ apps: [AppGroup], query: ListQuery, name: (AppGroup) -> String) -> [VisibleApp] }
```
`ListRow.build` keeps only formatting (text, bars, selection).
Benefits: search and filter rules get unit tests; `ListRow.build` shrinks to a map.
Proof of same behavior: self-test checks S-008, S-011, S-012; snapshots window, window-expanded, window-search, window-noresults byte-compared before and after.
Plan: 1) add ListRules + tests, 2) call it from ListRow.build, 3) delete the moved code.

## Menu bar timer out of Monitor  [Speculative]

Files: Sources/MacMon/Monitor.swift (207), StatusItem.swift (131)
Signal: Monitor owns two timers and two SystemSamplers; one feeds only the status item.
Proposal: a `MenuBarSampler` owned by `StatusItemController`, so Monitor is window-only.
Why not now: M3 (menu bar popover) will add a third consumer of the menu bar
data; decide the split when that shape is known.

## Considered, not recommended
- A protocol over `ProcessSampler` for tests: the real sampler is fast and deterministic enough for tests on this Mac; a fake adds a seam with no second user.
- Splitting `AppList.swift` now: 411 lines, one feature. Split at 600.
- Replacing the `ListState.shared` singleton with environment-only access: rows use it in tap handlers to stay `Equatable` without closures; the singleton is the cheaper choice here.

**Top recommendation:** List rules in MacMonKit, before M3 grows search further. Worth exploring, not Strong.
