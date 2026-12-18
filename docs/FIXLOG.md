# Fix log

## 2026-12-18 MenuBarExtra cost ~3 % CPU
Symptom: MacMon used 3–4 % CPU with the window hidden.
Cause: every change of a SwiftUI MenuBarExtra label redraws the status item into a bitmap per menu bar (~12 ms each on two displays).
Fix: plain NSStatusItem with one cached template bitmap per value, changed at most every 5 s.
Rule: never change the menu bar item more often than the person needs; measure with tools/measure.sh.

## 2026-12-18 Spinner animating in a hidden window
Symptom: ~1.6 % CPU while hidden, before any data.
Cause: the empty list's ProgressView kept animating in an invisible window.
Fix: show the spinner only while the window is visible.
Rule: no animation or observed-state write while the window is hidden.

## 2026-12-18 No menu bar item after relaunch
Symptom: quit with the window closed, relaunch: no window and no menu bar item.
Cause: startup runs when the window first appears; SwiftUI restored the window as closed.
Fix: `.defaultLaunchBehavior(.presented)` and `.restorationBehavior(.disabled)` on the main window.
Rule: startup must not depend on a window that restoration can keep closed.

## 2026-12-18 Snapshots and self-test hang from the agent shell
Symptom: snap.sh and selftest.sh printed nothing and timed out.
Cause: launched straight from a sandboxed shell, the app had no window server connection, so no window and no startup.
Fix: tools launch through `open -n -W --stdout`.
Rule: launch the app through LaunchServices in tools, never the bare binary.

## 2026-12-18 Self-test assumed the saved sort
Symptom: "CPU sort is highest first" failed after the user sorted by Memory.
Cause: the test read the saved sort key.
Fix: the self-test sets the sort it checks and restores the saved one.
Rule: self-tests set every setting they depend on.

## 2026-12-18 CPU total sometimes missing
Symptom: the `systemTotals` unit test failed about 1 run in 5: no CPU reading after 0.2 s.
Cause: the kernel adds `HOST_CPU_LOAD_INFO` ticks up in batches; for up to ~0.6 s the counters don't move, and the sampler returned nil. The counters are also 32-bit and wrap after weeks of uptime, which the old `total > lastTotal` check turned into nil forever-ish.
Fix: wrapping subtraction on UInt32, and keep the last reading when no tick moved.
Rule: deltas of kernel counters use wrapping math on their real width, and "no change yet" keeps the last value.

## 2026-12-18 Menu bar panel ignored Escape and outside clicks
Symptom: with another app in front, the panel stayed open on Escape and on a click elsewhere; only a second click on the menu bar item closed it.
Cause: since macOS 14 `NSApp.activate()` is a request. The app in front kept the keyboard, so Escape went to it, and a transient popover in an app that never became active hears no outside click.
Fix: `NSApp.activate(ignoringOtherApps: true)` when the panel opens, plus MacMon closes the panel itself on a click in another app (global mouse monitor), on Escape (local monitor), and when it loses focus.
Rule: a menu bar panel never relies on activation alone to close; check it with another app in front.

## 2026-12-18 Memory bar lower than the others under memory pressure
Symptom: with memory pressure at Warning, the Memory bar in the window header sat lower than CPU and GPU.
Cause: "Memory pressure: Warning" shared the title line; in the fixed 192 pt column (M5) it wrapped to three lines and pushed the bar down. Seed data always had Normal pressure, so no snapshot showed it.
Fix: the note moved under the bar, one line; title lines never wrap. New snapshot page `window-pressure`.
Rule: every state that adds text (warnings, notes) gets a seed snapshot page.
