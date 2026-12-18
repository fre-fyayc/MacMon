# Architecture review, 2026-12-18 (end of M4)

Survey: `StatusItem.swift` grew again (four label styles, the app glyph,
dismiss monitors) and is now the largest file next to `AppList.swift`. M4
touched 9 files, one target. Own cost: 0.33 % open, 0.42 % menu bar only, 44 MB.

Result: no `Strong` candidate; nothing refactored unattended.

## Menu bar label drawing in its own file  [Worth exploring, stronger]
The M3 card (`architecture-review-2026-12-18-m3.md`), now with four styles
and the app glyph in the same type as the popover and its dismiss monitors.
Do it before M5 adds disk and network to the menu bar.

## Menu bar panel controller apart from the status item  [Speculative]
Files: Sources/MacMon/StatusItem.swift
The popover, its dismiss monitors, and `panelOpen` could become a
`MenuBarPanelController` owned by the status item. One caller today; do it
together with the card above if that split happens.

## List rules in MacMonKit  [Worth exploring]
Unchanged from M2 and M3.

**Top recommendation:** Menu bar label drawing in its own file.
