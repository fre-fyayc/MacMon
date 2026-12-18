import MacMonKit
import SwiftUI

/// Colors MacMon adds to Apple's look. See design/DESIGN-SYSTEM.md.
enum Surface {
    /// Every other list row. Barely there: it guides the eye across wide rows.
    static let stripe = Color.primary.opacity(0.035)
    /// The selected row: a soft accent fill, so text, numbers, and load
    /// colors on the row keep their meaning.
    static var selection: Color { Palette.accent.opacity(0.18) }
}

/// Load colors: the accent while things are normal, orange under heavy load,
/// red when critical. System colors, so they adapt to dark mode and
/// Increase Contrast on their own. Always paired with a word or a heavier
/// number, never color alone.
enum LoadColor {
    static func of(_ level: LoadLevel) -> Color {
        switch level {
        case .normal: Palette.accent
        case .high: .orange
        case .critical: .red
        }
    }

    /// Numbers under load get heavier, so the signal is not color alone.
    static func weight(_ level: LoadLevel) -> Font.Weight {
        level == .normal ? .regular : .semibold
    }
}
