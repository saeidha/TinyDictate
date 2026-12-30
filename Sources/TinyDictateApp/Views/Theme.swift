import SwiftUI

/// The tokens described in DESIGN.md. The app is dark only.
enum Theme {

    enum Palette {

        static let accent = Color(hex: 0x3DD6F5)
        static let onAccent = Color(hex: 0x04232B)
        static let background = Color(hex: 0x0E1013)
        static let sidebar = Color(hex: 0x0B0D10)
        static let stroke = Color.white.opacity(0.10)
        static let fill = Color.white.opacity(0.07)
        static let danger = Color(hex: 0xFF6B6B)
        static let warning = Color(hex: 0xF5B54A)
        static let success = Color(hex: 0x5BD99A)
    }

    enum Spacing {

        static let xxs: CGFloat = 4
        static let xs: CGFloat = 8
        static let s: CGFloat = 12
        static let m: CGFloat = 16
        static let l: CGFloat = 24
        static let xl: CGFloat = 32
    }

    enum Radius {

        static let control: CGFloat = 6
        static let card: CGFloat = 10
        static let zone: CGFloat = 14
    }
}

extension Color {

    init(hex: UInt32) {

        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

extension View {

    func darkAppearance() -> some View {

        self.preferredColorScheme(.dark).tint(Theme.Palette.accent)
    }

    /// Translucent material with a hairline edge.
    func glassCard(radius: CGFloat = Theme.Radius.card) -> some View {

        self.background(.ultraThinMaterial, in: .rect(cornerRadius: radius))
            .overlay {

                RoundedRectangle(cornerRadius: radius).strokeBorder(Theme.Palette.stroke, lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }
}

struct Hairline: View {

    var axis: Axis = .horizontal

    var body: some View {

        Theme.Palette.stroke
            .frame(width: self.axis == .vertical ? 1 : nil, height: self.axis == .horizontal ? 1 : nil)
    }
}

/// The single filled button: record, stop, download.
struct AccentButtonStyle: ButtonStyle {

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {

        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(Theme.Palette.onAccent)
            .padding(.horizontal, Theme.Spacing.s)
            .padding(.vertical, Theme.Spacing.xxs + 2)
            .background(Theme.Palette.accent, in: .capsule)
            .opacity(!self.isEnabled ? 0.35 : configuration.isPressed ? 0.75 : 1)
    }
}

/// Borderless secondary action.
struct QuietButtonStyle: ButtonStyle {

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {

        configuration.label
            .padding(.horizontal, Theme.Spacing.xs)
            .padding(.vertical, Theme.Spacing.xxs)
            .background(configuration.isPressed ? Theme.Palette.fill : .clear,
                        in: .rect(cornerRadius: Theme.Radius.control))
            .contentShape(.rect)
            .opacity(self.isEnabled ? 1 : 0.35)
    }
}
