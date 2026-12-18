# Architecture review, 2026-12-18 (end of M3)

Survey: 2,530 lines. Largest files `AppList.swift` (411) and `StatusItem.swift`
(321, up from 131). M3 touched 8 files in one target. Churn sits in
`SelfTest.swift` and `Snapshot.swift`, one check and one page per story, as
intended. Own cost improved: 0.67 % open, 0.43 % menu bar only.

Result: no `Strong` candidate; nothing refactored unattended.

## Menu bar label drawing in its own file  [Worth exploring]

Files: Sources/MacMon/StatusItem.swift (321)
Signal: one type with three jobs: the item and its menu, the panel popover, and bitmap drawing (numbers, graph, metrics, cache).
Problem: a change to the drawing (a memory graph, say) means reading past popover and menu code; the drawing can't be checked without the status item.
Proposal:
```swift
/// Pure drawing; no NSStatusItem.
@MainActor enum MenuBarLabel {
    static func numbers(cpu: String, memory: String) -> NSImage        // cached
    static func graph(_ history: RingBuffer, memory: String) -> NSImage
    static func graphKey(_ history: RingBuffer) -> String
    static func preview(_ template: NSImage, dark: Bool) -> Data?       // snapshot PNG
}
```
`StatusItemController` keeps the item, the menu, the panel, and when to redraw.
Benefits: locality for drawing changes; StatusItem.swift drops to ~150 lines.
Proof of same behavior: menubar-*.png and menubar-graph-*.png byte-compared before and after; self-test S-006, S-015.
Plan: 1) move the drawing into MenuBarLabel.swift, 2) call it from the controller.

## List rules in MacMonKit  [Worth exploring]

Unchanged from the M2 review (`docs/architecture-review-2026-12-18.md`). The
panel's top-5 list now filters System and sorts too (MenuBarPanel.rows), a
second caller of the same rules, which makes this card a little stronger.

## Considered, not recommended
- Menu bar timer out of Monitor (M2 card): M3 showed the panel needs the detail data, not the menu bar data; the menu bar tick stays two Mach calls in Monitor. Dropped.
- A protocol over the popover for tests: the self-test drives the real popover; no second adapter needed.

**Top recommendation:** Menu bar label drawing in its own file, before M5 adds disk and network to the menu bar. Worth exploring, not Strong.
