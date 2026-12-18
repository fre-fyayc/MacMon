# MacMon stories

Source: `docs/BRIEF.md`. No reference app, so `Screens:` names the snapshot pages
that show each story. Priority from the user: CPU and memory first.

Snapshot pages: `window` (main window, light + dark), `window-expanded` (one group
open), `popover` (menu bar popover), `menubar` (menu bar label variants),
`settings`. Snapshot mode uses a fixed set of seed samples (Safari, Xcode, Slack,
Music, Finder, WindowServer, kernel_task and a few helpers), with CPU and memory
values only, because those are all the app measures in M1 to M4.

---

## M1 Core loop: see which app uses CPU and memory

### S-001 Sample every process's CPU and memory
As the user, I want MacMon to read CPU time and memory footprint for every process
cheaply, so the numbers are right and MacMon stays light.
Screens: none (engine)
Acceptance:
- [unit] The sampler lists pids with `proc_listpids` and reads `proc_pid_rusage`
  (`ri_user_time + ri_system_time`, `ri_phys_footprint`) and never starts `ps` or `top`.
- [unit] CPU % = delta CPU time / delta wall time × 100, per process. A new pid
  shows 0 % on its first tick, never a spike.
- [unit] A pid that exits between list and read is skipped without an error.
- [unit] Sample buffers are reused between ticks (no growth over 1,000 ticks in a test).
- [unit] Processes owned by root or other users can't be read without admin rights (`ps`/`top` are setuid root). MacMon skips them and gives the System row the CPU that is left over: total CPU minus every readable process. Its tooltip says "Includes processes MacMon can't read without admin rights." (Found 2026-12-18: about 180 of 551 processes are owned by root or other users.)
- [manual] With the window open at a 2 s refresh, MacMon uses under 1 % CPU and under 40 MB of memory in Activity Monitor.
Status: done

### S-002 Group processes under the app they belong to
As the user, I see Chrome's renderers and helpers counted as "Chrome", not as 30 rows.
Screens: none (engine)
Depends: S-001
Acceptance:
- [unit] A process whose executable path is inside `X.app/` belongs to the outermost
  `X.app` (so `Chrome Helper (Renderer).app` inside `Google Chrome.app` → Google Chrome).
- [unit] A process with no app bundle goes up its parent chain to the first ancestor
  that has one; if none (launchd children, daemons) it belongs to the "System" group.
- [unit] Group CPU % and memory are the sum of their processes.
- [unit] The app name and icon come from the bundle (`NSWorkspace` icon cached per bundle path, loaded once).
Status: done

### S-003 See the apps that use the most, in the main window
As the user, I open MacMon and see one row per app: icon, name, CPU %, memory,
with a small bar for each, sorted by CPU.
Screens: window
Depends: S-002
Acceptance:
- [snap] Each row shows the app icon (20 pt), name, CPU % to one decimal, and memory in MB/GB, with a thin bar under or beside each number.
- [snap] Rows are sorted by CPU, highest first; looks right in light and dark.
- [self] Rows update on every tick without the list jumping: a row moves only when its rank changes.
- [manual] Scrolling the list while it updates stays smooth.
UX:
- Flow: launch MacMon, or menu bar > Open MacMon -> window shows Totals and the App list, sorted by CPU -> rows update in place each tick
- Surface: the main window, one page, no sidebar (a place people come back to; one list needs no sidebar)
- States: first tick shows Memory and "–" for CPU (S-019); hundreds of processes collapse into ~40 App rows; long names truncate in the middle with the full name in a tooltip; an app that quits fades out
- Words: column headers "App", "CPU", "Memory"; values "12.4 %", "1.3 GB", "640 MB"; window title "MacMon"
- Access: arrow keys move the selection; VoiceOver reads a row as "Safari, CPU 12.4 percent, Memory 1.3 gigabytes"; bars are decorative (hidden from VoiceOver), the number carries the meaning
Status: done

### S-004 Sort the list by CPU or memory
As the user, I click the "CPU" or "Memory" column header (or use View > Sort by
in the menu) to sort by it.
Screens: window
Depends: S-003
Acceptance:
- [snap] The active sort is visible (header highlight or selected segment).
- [self] Choosing Memory reorders rows by memory, highest first.
- [unit] The sort choice is saved and comes back after a relaunch.
UX:
- Flow: click the "CPU" or "Memory" column header, or View > Sort by > CPU (⌘1) / Memory (⌘2) -> list reorders, highest first -> clicking again does nothing (always descending; simpler than toggling)
- Surface: inline, column headers (change one value on screen); no extra toolbar control
- States: the active header shows in the accent color with a down chevron
- Words: menu "Sort by" with "CPU" and "Memory"; header tooltip "Sort by CPU, highest first (⌘1)"
- Access: ⌘1 / ⌘2; VoiceOver reads the header as "CPU, sorted, highest first"
Status: done

### S-005 See system totals at the top of the window
As the user, I see total CPU use and memory used out of installed memory, with memory pressure, above the app list.
Screens: window
Depends: S-001
Acceptance:
- [snap] A header shows "CPU 23 %" and "Memory 14.2 of 32 GB" with a bar each.
- [unit] Total CPU comes from `host_processor_info` / `host_statistics` deltas; memory used = active + wired + compressed pages.
- [snap] The memory bar turns yellow under warning pressure and red under critical pressure; otherwise it uses the accent color.
UX:
- Flow: always visible above the list; nothing to click
- Surface: inline header in the window (information that needs no action)
- States: under Warning or Critical memory pressure, the label "Memory pressure: Warning" appears next to the bar, so color is never the only signal
- Words: "CPU 23 %", "Memory 14.2 of 32 GB"; tooltip on memory "Memory pressure: Normal"
- Access: VoiceOver reads "Total CPU 23 percent" and "Memory 14.2 of 32 gigabytes used, pressure normal"
Status: done

### S-006 Keep MacMon in the menu bar with total CPU and memory
As the user, closing the window leaves MacMon running: the menu bar shows the Mac's total CPU % and memory % (gauge 23%, memory chip 44%), updated every 5 seconds. Clicking it, then "Open MacMon", brings the window back.
Screens: menubar
Depends: S-005
Acceptance:
- [snap] The menu bar label shows a gauge with CPU % and a memory chip with memory % in monospaced digits; the width never changes (menubar-light/dark.png).
- [unit] The menu bar updates every 5 s on its own timer, whatever the window's refresh interval (decided by the user, 2026-12-18).
- [self] Closing the main window does not quit the app; the Dock icon goes away while no window is open.
- [self] "Open MacMon" in the menu reopens and focuses the window; "Quit MacMon" quits.
UX:
- Flow: ⌘W or the red button closes the window -> MacMon stays in the menu bar -> click the menu bar item -> Open MacMon (⌘O) -> window comes back with its last size and position; Quit MacMon (⌘Q) ends it
- Surface: menu bar menu in M1 (a few commands); it becomes the popover in S-013
- States: the first time the window closes, no alert; the menu bar item is the explanation
- Words: "Open MacMon", "Settings…", "Quit MacMon"; label "23%  44%" with a gauge and a memory chip
- Access: VoiceOver reads the menu bar item as "MacMon, CPU 23%, Memory 44%"
Status: done (manual check passed 2026-12-18)

### S-007 Use almost nothing while hidden
As the user, I want MacMon to cost nearly nothing when I'm not looking at it.
Screens: none (engine)
Depends: S-001, S-006
Acceptance:
- [unit] With no window or popover visible, each tick makes one host CPU call and no per-process sampling.
- [unit] When the window or popover opens, per-process sampling starts on the next tick; it stops when both are hidden.
- [unit] The timer uses a tolerance of at least 10 % of the interval so macOS can coalesce wakeups.
- [manual] Hidden in the menu bar, MacMon shows 0.0–0.2 % CPU in Activity Monitor and a low energy impact.
- Note (2026-12-18, tools/measure.sh): with the label frozen, menu bar only is 0.15 %. Each change of the menu bar number costs macOS ~12 ms to redraw (2 displays), so updating it every 2 s adds ~0.6 %. MenuBarExtra was worse (~3 %), so the item is plain AppKit with a cached bitmap per value.
- Note (2026-12-18, later): menu bar now updates every 5 s on its own timer; the window timer runs only while the window is visible. Unreadable pids are skipped (retried every 30 ticks), app bundles are cached per process, and rows are Equatable, so unchanged rows are skipped. Result: menu bar only 0.5 %, window open 1.4 %.
Status: doing (tools/measure.sh: menu bar only 0.5 %, window open 1.4 %; targets 0.2 % and 1 %)

---

## M2 Inspect: look inside an app and act on it

### S-008 Expand an app to see its processes
As the user, I click the disclosure arrow on an app row to see its processes, each with name, pid, CPU % and memory.
Screens: window-expanded
Depends: S-003
Acceptance:
- [snap] Child rows are indented, smaller, without icons, sorted by the same metric.
- [self] An expanded group stays expanded across ticks and re-sorts.
UX:
- Flow: click the chevron before the icon, or select the row and press → (← closes) -> its processes appear under it -> stays open across refreshes until closed
- Surface: inline rows under the app (shows detail without leaving the list)
- States: an app with one process has no chevron; a process with no readable CPU yet shows "–"; long process names truncate in the middle with a tooltip
- Words: process row "Google Chrome Helper (Renderer)" + pid "1234" in tertiary; chevron tooltip "Show processes (→)" / "Hide processes (←)"
- Access: ↑ ↓ move the selection, → ← open and close; VoiceOver reads "Safari, 3 processes, collapsed"
Status: done

### S-009 Quit an app from its row
As the user, I right-click an app row and choose "Quit", or select it and press Command-Delete, to ask the app to quit.
Screens: window
Depends: S-003
Acceptance:
- [self] "Quit" calls `NSRunningApplication.terminate()`; the row disappears within two ticks once the app has quit.
- [snap] The context menu shows Quit, Force Quit, Show in Finder.
- [manual] "Quit" on the System group is not available.
UX:
- Flow: right-click an app row > Quit, or select it and press ⌘⌫ -> the app is asked to quit (it may ask to save) -> its row leaves within two refreshes
- Surface: context menu + Edit-style command in the app's "App" menu (an action on the selection)
- States: Quit is disabled for System and for apps macOS doesn't list as running apps; an app that refuses keeps its row, no error
- Words: "Quit", "Force Quit…", "Show in Finder"; menu "Apps" with "Quit App" (⌘⌫), "Force Quit…" (⌥⌘⌫), "Show in Finder" (⇧⌘R). Generic titles on purpose: a title with the app's name would rebuild the menu on every refresh.
- Access: works on the selected row from the keyboard
Status: done (context menu not in snapshots: check by hand)

### S-010 Force quit a process
As the user, I right-click a process row and choose "Force Quit…", confirm, and it is killed.
Screens: window-expanded
Depends: S-008
Acceptance:
- [self] A confirmation alert names the process and pid; Force Quit sends SIGKILL, Cancel does nothing.
- [self] A process MacMon may not kill shows "You don't have permission to quit this process." instead of failing silently.
UX:
- Flow: right-click an app or process row > Force Quit…, or ⌥⌘⌫ -> alert "Force Quit “Safari”?" -> Force Quit kills it at once; Cancel or Escape does nothing
- Surface: confirmation alert (destroys unsaved work, cannot be undone)
- States: no permission -> alert "You don't have permission to quit “launchd”." with OK
- Words: title "Force Quit “Google Chrome Helper”?", message "Unsaved changes in this process will be lost. Process 1234.", buttons "Force Quit" (destructive) and "Cancel"
- Access: the default button is Cancel (Return and Escape both cancel); Force Quit needs a click or Tab then Space, so it never happens by accident
Status: done (alert not in snapshots: check by hand)

### S-011 Find an app by name
As the user, I type in the toolbar search field to filter the list to matching apps or processes.
Screens: window
Depends: S-003
Acceptance:
- [snap] Typing "saf" leaves only Safari; a group with a matching process stays visible and expands.
- [self] Command-F focuses the search field; Escape clears it.
UX:
- Flow: ⌘F or click the search field in the toolbar -> type -> the list shows only matching apps, plus apps with a matching process (opened) -> Escape clears
- Surface: toolbar search field (trailing), filters live as you type
- States: no match -> "No Results for “xyz”" (ContentUnavailableView.search); totals header still shows the whole Mac
- Words: placeholder "Search apps and processes"
- Access: ⌘F focuses the field; ↓ from the field moves into the list
Status: done (window-search, window-noresults snapshots)

### S-012 Hide or show system processes
As the user, I choose whether daemons and other processes without an app appear as a "System" group.
Screens: window
Depends: S-002
Acceptance:
- [snap] With the option off, the System group is gone; system totals in the header still count everything.
- [unit] The choice is saved.
UX:
- Flow: View > Show System Processes, or Settings > General > "Show system processes" -> the System row appears or leaves at once
- Surface: menu toggle + Settings toggle (one value, two homes; the menu is where people look while using the window)
- States: hidden System still counts in the totals header
- Words: "Show System Processes" (menu, title case), "Show system processes" (Settings, sentence case), footer "Processes that belong to no app: background services and the kernel."
- Access: a normal toggle, VoiceOver reads its state
Status: done

---

## M3 Menu bar: check without opening the window

### S-013 See totals and the top apps in a menu bar popover
As the user, I click the menu bar item and get a small panel with CPU and memory totals and the top 5 apps by CPU.
Screens: popover
Depends: S-006, S-003
Acceptance:
- [snap] The panel shows the two total bars, then 5 rows (icon, name, CPU %, memory) and an "Open MacMon" button, in light and dark.
- [self] The panel updates live while open and stops per-process sampling when closed (see S-007).
UX:
- Flow: click the menu bar item -> panel opens under it -> Escape or a click outside closes it. Right-click (or Control-click) shows the menu: Open MacMon, Settings…, Quit MacMon.
- Surface: popover (a few related things tied to one control, the menu bar item).
- Layout: CPU and Memory totals with bars (same words as the window), a divider, "Top Apps" with 5 rows (icon, name, CPU %, memory), a divider, "Open MacMon" (⌘O) and a More menu (Settings… ⌘,, Quit MacMon ⌘Q).
- States: before the first reading the numbers show "–"; fewer than 5 apps show fewer rows; System follows "Show system processes".
- Words: "Top Apps", "Open MacMon", tooltip "More". VoiceOver reads each row as "Xcode, CPU 30,7 %, Memory 3,8 GB".
Status: done (manual check passed 2026-12-18: Escape and outside click close the panel)

### S-014 Switch the top list between CPU and memory in the popover
As the user, I flip the popover's list between "CPU" and "Memory" with a small segmented control.
Screens: popover
Depends: S-013
Acceptance:
- [snap] The control sits above the list; the choice is remembered.
UX:
- Flow: click CPU or Memory in the control next to "Top Apps" -> the rows re-sort at once. Remembered across launches, separate from the window's Sort by.
- Words: "CPU", "Memory"; VoiceOver "Sort top apps by".
Status: done

### S-015 Show a sparkline in the menu bar instead of a number
As the user, I can choose a tiny CPU graph of the last 30 ticks instead of the number.
Screens: menubar
Depends: S-006
Acceptance:
- [snap] The sparkline is 32 pt wide, template-tinted, and readable on light and dark menu bars.
- [unit] It is drawn from a fixed 30-value ring buffer; no allocation per tick.
Status: done

---

## M4 Settings and polish

### S-016 Change settings in a small Settings window
As the user, I open Settings (Command-,) and change: refresh interval (1 / 2 / 5 s), menu bar display (CPU and memory / CPU only / Sparkline / Icon only), number of apps in the popover (3 / 5 / 10), show system processes, launch at login.
Screens: settings
Depends: S-006, S-012, S-013, S-015
Acceptance:
- [snap] One form page, grouped, native controls, light and dark.
- [self] Each change applies at once, without a restart.
- [self] Launch at login uses `SMAppService.mainApp` and reflects its real status.
Status: done

### S-017 Color only what is under heavy load
As the user, an app under heavy load stands out; everything else stays calm. Limits (changed 2026-12-18, because CPU is a share of the whole Mac): app CPU 25 % orange / 50 % red, app memory 10 % / 20 % of installed, Mac total CPU 70 % / 90 %.
Screens: window, popover
Depends: S-003
Acceptance:
- [snap] Bars use the accent color normally, orange above the high limit, red above the critical one (LoadLevel, unit-tested).
- [snap] Colors are never the only signal: the number is also shown in semibold.
Status: done

### S-018 Have a real app icon
Screens: window, menubar
Acceptance:
- [snap] The Liquid Glass icon shows in the Dock and Finder; the menu bar uses a matching template symbol.
Status: done

### S-019 See a calm loading state on first open
Screens: window
Depends: S-003
Acceptance:
- [snap] Before the second tick (no CPU deltas yet) the rows show memory and "–" for CPU, not 0 %.
Status: done

---

## M5 GPU and network (changed 2026-12-18: GPU instead of disk)

### S-020 See the Mac's total GPU use
As the user, I see how busy the GPU is next to CPU and memory.
Depends: S-005
Acceptance:
- [unit] GPU use 0–100 % from the accelerator's "Device Utilization %" (IOAccelerator PerformanceStatistics), no admin rights.
- [snap] The header shows GPU with a bar, after CPU and Memory, in the window and the menu bar panel.
UX:
- Words: "GPU", value "13,0 %", "–" when the Mac doesn't report it. VoiceOver "Total GPU 13,0 %".
- Load colors like the Mac's total CPU: 70 % high, 90 % critical.
Status: done

### S-022 See GPU per app and sort by it
As the user, I see which app uses the GPU, and sort by it.
Depends: S-020, S-003
Acceptance:
- [unit] Per-process GPU % from deltas of each GPU client's `accumulatedGPUTime` (ns), summed per pid, then per app.
- [snap] A GPU column after Memory, in app and process rows; View > Sort by > GPU (⌘3); the panel switch gets GPU, and its rows show CPU, memory, and GPU.
- [self] After two readings, apps that drew something (WindowServer under System) have a GPU value.
UX:
- Words: column "GPU", sort item "GPU", panel switch "GPU". App load colors like CPU: 25 % / 50 %.
- Cost: the GPU clients are read only while the window or the panel is open (~1.5 ms per read).
Status: done

### S-021 See network in and out
Depends: S-005
Acceptance:
- [unit] System totals from interface counters (`getifaddrs` `if_data`); per app only if a public API is found (research first).
- [snap] Network totals appear in the header when turned on.
Note: per app needs Apple's private NetworkStatistics framework; not done. Turned on with View > Show Network (⌥⌘N) or Settings > General.
Status: done

---

## Later
- History graphs over hours or days, export
- Disk read and write per app (was M5; replaced by GPU on 2026-12-18)
- Temperature, fan, battery
- Alerts when an app crosses a limit
- CLI / MCP for agents

## Dropped
- Accounts, sync, sharing: one-user local app.
- Per-user / per-thread views from Activity Monitor: adds noise; grouping by app is the point.
- Process sampling with `ps`/`top`: too expensive for the low-resource goal.
