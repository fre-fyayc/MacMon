# MacMon architecture

## Targets
- `MacMonKit` (no UI): `ProcessSampler` (libproc, per-process CPU and memory), `SystemSampler` (Mach totals), `AppGrouping` (processes → apps), `LoadLevel`. Unit tests in `Tests/MacMonKitTests`.
- `MacMon` (app): depends on MacMonKit. Never the other way.

## App layers
- `Monitor` (@Observable): two timers. Menu bar timer, always, every 5 s → `StatusItemController`. Window timer, only while the window is visible, at the Settings interval → `apps` and `totals`, the only per-tick observed state.
- `StatusItemController`: plain AppKit `NSStatusItem` with cached bitmap labels (cheaper than `MenuBarExtra`).
- `ListState` (@Observable, shared): selection, open apps, search, pending Force Quit. Read by the list, the Apps menu, and snapshot mode.
- Views: `ContentView` (totals header, search, alerts), `AppList.swift` (rows: `Equatable` row models, fixed-height stack, no Table), `AppActions.swift` (quit, force quit, Finder, the Apps menu), `SettingsView`.
- Agent hooks in the app target by design: `SelfTest` (`--selftest`), `Snapshot` (`APP_SNAPSHOT`), `SeedData` (`APP_SEED`), `APP_CLOSE_WINDOW` for `tools/measure.sh`.

## Rules
- Cost first: anything that runs per tick is measured with `tools/measure.sh`.
- Nothing updates or animates while the window is hidden.
- The Apps menu reads only the selection, never live data.
