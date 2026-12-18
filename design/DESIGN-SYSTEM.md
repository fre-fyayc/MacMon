# MacMon design system

MacMon keeps Apple's look. It adds only an accent (the Mac's own by default),
load colors, a row stripe, and two radii. Feeling: **calm**. Color means load;
everything else is gray and the accent.

## Theme.swift: accent
- `ThemeStore.defaultID = "system"`: MacMon follows the Mac's accent. People can pick another in Settings > Appearance.
- `Palette.accent` for fills and bars at normal load. `Palette.accentText` for accent-colored text (the active sort header). `Palette.onAccent` for text on an accent fill; never a fixed white.
- Never hard-code a hex accent. Light and dark follow the Mac; there is no app-only appearance setting.

## Surfaces.swift: load colors and the stripe
- `LoadColor.of(level)`: `.normal` → accent, `.high` → orange, `.critical` → red. System colors, so dark mode and Increase Contrast come for free.
- `LoadColor.weight(level)`: numbers under load turn semibold. Color is never the only signal; the memory header also says "Memory pressure: Warning".
- Levels come from `LoadLevel` in MacMonKit (tested):
  | What | High | Critical |
  | --- | --- | --- |
  | An app's CPU (share of the whole Mac) | 25 % | 50 % |
  | An app's memory (share of installed) | 10 % | 20 % |
  | The Mac's total CPU | 70 % | 90 % |
  | An app's GPU | 25 % | 50 % |
  | The Mac's total GPU | 70 % | 90 % |
  | Memory pressure | Warning | Critical |
- The System row never gets a load color: its CPU includes an estimate for processes MacMon can't read.
- `Surface.stripe` for every other list row. Nothing else gets a background.

## Radius.swift
- `Radius.sm` 8: controls and selections in previews. `Radius.md` 12: cards (the Appearance preview).
- Bars are capsules (`Meter`). Inner corners are concentric: inner = outer − inset.

## Grid.swift: spacing
- `Space` on a 4 pt grid: `margin` 20 for window edges, `sm` 8 between related parts, `section` 32 between the two totals. Row height 28, number column 140, number text 72, row bar 40 (`AppTable`, `Meter.rowWidth`).

## Motion
- None. Live numbers never animate: the list updates without transitions (`.transaction { $0.animation = nil }`), and rows move only when their rank changes. Animating every refresh would cost CPU and pull the eye.
- If motion is ever added, it goes through a `Motion.swift` token and stops under Reduce Motion.

## Numbers
- Always `.monospacedDigit()`, right-aligned in a fixed-width column, so digits don't jump.
- CPU with one decimal ("12,4 %"), "–" before the first reading. Memory in MB below 1 GB, then GB with one decimal. Formatting lives in `Format`.

## Menu bar item
- One cached template bitmap per value (StatusItem.swift): gauge + CPU %, memory chip + memory %; or CPU only, the CPU graph, or "Icon only": the app icon's three bars drawn by hand (`appGlyph`). Fixed width per style. The menu bar tints it; never draw it in color.

## Cost rules (part of the design)
- No GeometryReader in list rows: give `Meter` a fixed width.
- Rows are `Equatable` on what they draw (`AppRowModel`); keep new row fields in `==`.
- Nothing animates or updates while the window is hidden.
