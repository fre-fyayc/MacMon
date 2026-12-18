# MacMon

A simple, good-looking resource monitor for one Mac user. It groups processes by
the app they belong to, so you can see at a glance which app is using your CPU,
memory (GPU and network come later). MacMon itself stays close to zero CPU use.

Bundle id: `com.fre.macmon`

## Replaces
Activity Monitor, which lists hundreds of separate processes (helpers, renderers,
XPC services) and makes it hard to tell which *app* is the real cost.

## Main jobs
1. **See which apps cost the most right now**: a list of app groups (icon, name,
   CPU %, memory), sorted by CPU or memory. CPU and memory come first; GPU and
   network are a later milestone.
2. **Look inside an app**: expand a group to see its processes (helpers, renderers)
   and quit the app or force quit a single process.
3. **Keep an eye on it from the menu bar**: the menu bar item shows an icon plus
   total CPU %. Clicking it opens a popover with system totals and the top 5 apps.

## Data
Nothing is saved except settings. Everything is live samples kept in memory.
- **AppGroup**: bundle id, name, icon, pids, cpu %, memory bytes
  (later: disk read/write bytes/s, network in/out bytes/s)
- **ProcessSample**: pid, parent pid, name, cpu time, cpu %, memory footprint
- **Settings** (UserDefaults): refresh interval (1 / 2 / 5 s, default 2 s),
  menu bar display (icon + CPU % / sparkline / icon only), show system processes
  (on/off), number of apps in the popover, launch at login, sort metric

## Shape
Menu bar item + one main window, macOS 26 or later. Closing the window keeps
MacMon running in the menu bar. The Dock icon shows only while the window is
open. Local only, works offline, no accounts.

## Low resource rules (decided by the agent)
- Sample with `libproc` (`proc_listpids`, `proc_pid_rusage`); never shell out to `ps` or `top`.
- Group processes by walking up to the owning app (`NSRunningApplication`, the
  responsible pid, or the `.app` bundle path).
- Sample only while the window or popover is visible. When both are closed, read
  only the total CPU for the menu bar label (one `host_statistics` call).
- Diff the data in place; no per-tick allocations of large arrays; no Core Data.
- Later milestone: disk per app from `proc_pid_rusage`; network per app only if a
  public API supports it, otherwise system-wide totals.

## System hooks
Menu bar item (`MenuBarExtra`), launch at login (`SMAppService`), quit and force
quit through `NSRunningApplication` / `kill`.

## Reference
Activity Monitor (its data, not its look). No app to clone.

## Look
Native Mac look with the system accent color (decided by the agent): clean list,
real app icons, small inline bars for CPU and memory, Liquid Glass popover.
"Beautiful" here means calm: very little chrome, clear numbers, and colour only
when something is under heavy load.

## Not in version one
- GPU per app and network (next milestone, after CPU and memory are solid); disk later
- History graphs over hours or days, and exporting data
- GPU, temperature, fan and battery sensors
- Alerts or notifications when an app goes over a limit

## Design plan
1. **Archetype**: menu bar item + one main window + Settings window. No sidebar: navigation is one level.
2. **Information architecture**: one page, "Apps": totals header, then the app list. Expanding an app (M2) shows its processes inline; no second page.
3. **Command map**:
   | Action | Where | Shortcut |
   | --- | --- | --- |
   | Sort by CPU / Memory | View > Sort by, column headers | ⌘1 / ⌘2 |
   | Open MacMon | menu bar item menu | ⌘O (no documents, so ⌘O is free) |
   | Settings… | app menu, menu bar item menu | ⌘, |
   | Close window (keeps running) | Window menu, red button | ⌘W |
   | Quit MacMon | app menu, menu bar item menu | ⌘Q |
   | Find (M2) | toolbar search, Edit > Find | ⌘F |
   | Quit app / Force Quit… (M2) | row context menu | ⌘⌫ / ⌥⌘⌫ |
4. **Empty states**: the list is never empty after the first second; before it, a small spinner (only while the window is visible). A search with no match (M2) shows `ContentUnavailableView.search`.
5. **Feeling**: calm. Numbers in monospaced digits that don't jump, rows that move only when their rank changes, no animation on updates, color only for load or pressure.
