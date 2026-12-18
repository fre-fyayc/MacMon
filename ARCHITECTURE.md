# MacMon architecture

## Targets
- `MacMonKit` (no UI): `ProcessSampler` (libproc, per-process CPU and memory), `SystemSampler` (Mach totals), `AppGrouping` (processes → apps), `LoadLevel`, `RingBuffer`, `ListRules` (which apps and processes the list and the panel show: search, System, open apps, top N), `GPUSampler` (IOKit: the accelerator's Device Utilization %, and per-pid `accumulatedGPUTime` from its GPU clients; ~1.5 ms, only with the per-process samples), `NetworkSampler` (getifaddrs, physical interfaces, wrapping 32-bit deltas). Unit tests in `Tests/MacMonKitTests`.
- `MacMon` (app): depends on MacMonKit. Never the other way.

## App layers
- `Monitor` (@Observable): two timers. Menu bar timer, always, every 5 s → `StatusItemController`. Detail timer, only while the window is visible or the menu bar panel is open (`detailWanted`), at the Settings interval → `apps` and `totals`, the only per-tick observed state.
- `StatusItemController`: plain AppKit `NSStatusItem` (cheaper than `MenuBarExtra`): the item, its menu, the panel, and when to redraw. `MenuBarLabel` draws the picture: numbers (CPU and memory, or CPU only; cached per value), the hand-drawn app glyph (Icon only), or a CPU graph from a 30-value `RingBuffer` (MacMonKit), redrawn only when a pixel changes. Click opens the menu bar panel (`NSPopover` hosting `MenuBarPanel`, created on open and released on close); right-click shows the menu. The panel closes itself on Escape, any outside click (global mouse monitor), or losing focus, because activation can be refused.
- `ListState` (@Observable, shared): selection, open apps, search, pending Force Quit. Read by the list, the Apps menu, and snapshot mode.
- `LoginItem` (@Observable): Open at Login through `SMAppService.mainApp`, status read from the system when Settings opens.
- Views: `ContentView` (totals header, search, alerts), `AppList.swift` (rows: formats `ListRules` output into `Equatable` row models, fixed-height stack, no Table), `AppActions.swift` (quit, force quit, Finder, the Apps menu), `SettingsView`.
- Agent hooks in the app target by design: `SelfTest` (`--selftest`), `Snapshot` (`APP_SNAPSHOT`), `SeedData` (`APP_SEED`), `APP_CLOSE_WINDOW` for `tools/measure.sh`.

## Metrics
- `SortKey` (MacMonKit) is the list of metrics, in column order: CPU, Memory, GPU. It gives each metric's value, bar fraction, and load level; `Metrics.swift` adds its title, shortcut, and text. Rows hold one `MetricCell` per metric, and the columns, the sort menu, the panel switch, and the rows loop over `SortKey.allCases`. A new metric is one case plus its title and text.

## Rules
- Cost first: anything that runs per tick is measured with `tools/measure.sh`.
- Nothing updates or animates while the window is hidden and the panel is closed.
- The Apps menu reads only the selection, never live data.
