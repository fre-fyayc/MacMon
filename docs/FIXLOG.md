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
