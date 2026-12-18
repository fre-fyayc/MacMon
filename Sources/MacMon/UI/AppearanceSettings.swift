import MacMonKit
import SwiftUI

/// Settings > Appearance: the accent color. Light and dark mode follow the Mac.
struct AppearanceSettings: View {
    @Bindable private var store = ThemeStore.shared

    var body: some View {
        Section {
            AccentPreview()
                .padding(.vertical, Space.xs)
            LabeledContent("Accent color") {
                VStack(alignment: .trailing, spacing: Space.xs) {
                    HStack(spacing: Space.sm) {
                        ForEach(Theme.all) { theme in
                            AccentSwatch(theme: theme, selected: store.themeID == theme.id) {
                                store.themeID = theme.id
                            }
                        }
                    }
                    Text(store.theme.name)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// A small MacMon window in the chosen accent: the totals and three apps,
/// one of them under heavy load, so people see the accent next to the load
/// color. It redraws as people pick a color.
private struct AccentPreview: View {
    private let shape = RoundedRectangle(cornerRadius: Radius.md, style: .continuous)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.xs) {
                ForEach(0..<3, id: \.self) { _ in
                    Circle().fill(.quaternary).frame(width: 8, height: 8)
                }
                Text("Apps").font(.caption.weight(.semibold)).padding(.leading, Space.sm)
            }
            .padding(.bottom, Space.md)
            HStack(spacing: Space.xl) {
                total("CPU", "38 %", 0.38)
                total("Memory", "14 of 32 GB", 0.44)
            }
            .padding(.bottom, Space.md)
            Divider()
            row("Xcode", symbol: "hammer.fill", cpu: "31,0 %", fraction: 0.31, load: .high)
            row("Safari", symbol: "safari.fill", cpu: "4,2 %", fraction: 0.042, load: .normal)
            row("Music", symbol: "music.note", cpu: "1,1 %", fraction: 0.011, load: .normal)
        }
        .padding(Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: shape)
        .clipShape(shape)
        .overlay(shape.strokeBorder(.separator, lineWidth: 1))
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Preview of the accent color")
    }

    private func total(_ title: String, _ value: String, _ fraction: Double) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: Space.xs) {
                Text(title).font(.caption.weight(.semibold))
                Text(value).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            Meter(fraction: fraction, tint: Palette.accent, height: 4)
        }
    }

    private func row(_ name: String, symbol: String, cpu: String, fraction: Double, load: LoadLevel) -> some View {
        HStack(spacing: Space.sm) {
            Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 16)
            Text(name)
            Spacer()
            Text(cpu)
                .monospacedDigit()
                .fontWeight(LoadColor.weight(load))
            Meter(filled: Meter.points(fraction), tint: LoadColor.of(load), height: 4, width: Meter.rowWidth)
        }
        .font(.callout)
        .frame(height: 24)
    }
}

/// One color dot, like the accent row in System Settings.
private struct AccentSwatch: View {
    let theme: Theme
    let selected: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            Circle()
                .fill(fill)
                .frame(width: 16, height: 16)
                .overlay {
                    if selected {
                        Circle().fill(theme.onAccent).frame(width: 6, height: 6) // grid: ok
                    }
                }
                .overlay(Circle().strokeBorder(.primary.opacity(0.15), lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(theme.name)
        .accessibilityLabel(theme.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var fill: AnyShapeStyle {
        if let tint = theme.tint {
            AnyShapeStyle(tint)
        } else {
            AnyShapeStyle(AngularGradient(colors: [.red, .orange, .yellow, .green, .blue, .purple, .pink, .red],
                                          center: .center))
        }
    }
}
