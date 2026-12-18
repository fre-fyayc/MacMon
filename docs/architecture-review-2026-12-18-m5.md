# Architecture review, 2026-12-18 (end of M5: GPU and network)

Survey: 3,030 lines. Two new samplers in MacMonKit (`GPUSampler`,
`NetworkSampler`), each with unit tests. GPU per app reached 6 files
(sampler, sample, grouping, monitor, list, panel), all along the existing
path: sample → group → row model. Own cost: 0.57 % open, 0.45 % menu bar only, 46 MB.

Result: no `Strong` candidate; nothing refactored unattended.

## One metric list instead of three hand-written columns  [Worth exploring]
Files: AppList.swift (427), MenuBarPanel.swift, AppGrouping.swift, ContentView.swift
Signal: adding GPU repeated the same five edits per view (row model field,
`==`, build, header, cell) for CPU, Memory, and GPU.
Proposal: a `Metric` enum (cpu, memory, gpu) in MacMonKit with `value(of:)`,
`load(...)`, and a formatter; row models hold `[Metric: Cell]`; headers and
cells loop over `Metric.allCases`.
Benefits: a fourth metric (disk, later) is one enum case.
Risk: rows stay `Equatable` and cheap only if the dictionary compare stays
small; measure with tools/measure.sh.

## Menu bar label drawing in its own file  [Worth exploring]
Unchanged from M3/M4; StatusItem.swift is 433 lines.

## List rules in MacMonKit  [Worth exploring]
Unchanged from M2.

**Top recommendation:** One metric list, if disk per app comes back; otherwise the menu bar label split.

## Done (2026-12-18, at the user's request)
- Menu bar label drawing → `MenuBarLabel.swift` (e405623). StatusItem.swift 433 → 231 lines.
- List rules → `ListRules` in MacMonKit with unit tests (e5d6c4a).
- One metric list → `SortKey` values, bars, and loads in MacMonKit, `MetricCell` and `Metrics.swift` in the app (3ce70fd).
Proof for each: snapshots compared with a baseline (bytes, or < 0.5 % pixels for blinking cursors), self-test 26 checks, tools/measure.sh unchanged.
