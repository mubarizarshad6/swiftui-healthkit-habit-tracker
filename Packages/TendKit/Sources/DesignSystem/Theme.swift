import Domain
import SwiftUI
import UIKit

/// Tend's palette. Cool fog surfaces keep the habit colors in front; one ember accent marks actions.
public enum Palette {
    public static let background = dynamic(light: 0xF3F4F8, dark: 0x0E1014)
    public static let surface = dynamic(light: 0xFFFFFF, dark: 0x181B21)
    public static let raised = dynamic(light: 0xEBEDF3, dark: 0x22262E)
    public static let ink = dynamic(light: 0x161A23, dark: 0xF2F3F6)
    public static let secondaryInk = dynamic(light: 0x5B6170, dark: 0xA3A9B6)
    public static let tertiaryInk = dynamic(light: 0x8C92A0, dark: 0x6E7482)
    public static let hairline = dynamic(light: 0xDFE2EA, dark: 0x2B3039)
    public static let accent = dynamic(light: 0xF2592A, dark: 0xFF7448)
    public static let onAccent = Color.white
    public static let success = dynamic(light: 0x1F9D6B, dark: 0x3CCB8E)

    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

public extension HabitColor {
    var color: Color {
        switch self {
        case .tangerine: Palette.dynamic(light: 0xF97A1F, dark: 0xFF9A4D)
        case .berry: Palette.dynamic(light: 0xE0365F, dark: 0xFF5C82)
        case .plum: Palette.dynamic(light: 0x7C4DEB, dark: 0x9F7BFF)
        case .ocean: Palette.dynamic(light: 0x2A6FE8, dark: 0x5B95FF)
        case .lagoon: Palette.dynamic(light: 0x0E9F8F, dark: 0x2DD4BF)
        case .moss: Palette.dynamic(light: 0x4D8C12, dark: 0x84CC16)
        case .sun: Palette.dynamic(light: 0xD69E00, dark: 0xFACC15)
        case .slate: Palette.dynamic(light: 0x55627A, dark: 0x94A3B8)
        }
    }

    /// A pale tint of the color for icon tiles and chart backgrounds.
    var tint: Color { color.opacity(0.16) }

    var name: String { rawValue.capitalized }
}

/// Type scale. Numbers use the rounded design so streaks and counts read as friendly figures.
public enum Typography {
    public static let largeNumber = Font.system(size: 44, weight: .bold, design: .rounded)
    public static let number = Font.system(size: 22, weight: .bold, design: .rounded)
    public static let smallNumber = Font.system(size: 15, weight: .semibold, design: .rounded)
    public static let title = Font.system(size: 28, weight: .bold)
    public static let headline = Font.system(size: 17, weight: .semibold)
    public static let body = Font.system(size: 17)
    public static let caption = Font.system(size: 13, weight: .medium)
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

public extension View {
    /// The standard grouped card: surface color, continuous corners, a hairline in dark mode.
    func card(padding: CGFloat = 16) -> some View {
        self
            .padding(padding)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Palette.hairline.opacity(0.6), lineWidth: 0.5))
    }
}

public struct PrimaryButtonStyle: ButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Palette.onAccent)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Palette.accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}

public extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
}
