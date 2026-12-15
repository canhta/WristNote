import SwiftUI

/// An sRGB colour, kept as numbers so the palette can be checked for contrast.
public struct RGB: Hashable, Sendable {
  public let red: Double
  public let green: Double
  public let blue: Double

  public init(hex: UInt32) {
    red = Double((hex >> 16) & 0xFF) / 255
    green = Double((hex >> 8) & 0xFF) / 255
    blue = Double(hex & 0xFF) / 255
  }

  public static let white = RGB(hex: 0xFFFFFF)
  public static let black = RGB(hex: 0x000000)

  public var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }

  /// WCAG relative luminance.
  public var luminance: Double {
    func channel(_ value: Double) -> Double {
      value <= 0.039_28 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * channel(red) + 0.7152 * channel(green) + 0.0722 * channel(blue)
  }

  /// WCAG contrast ratio, from 1 to 21.
  public func contrast(with other: RGB) -> Double {
    let (lighter, darker) =
      luminance > other.luminance ? (luminance, other.luminance) : (other.luminance, luminance)
    return (lighter + 0.05) / (darker + 0.05)
  }
}

/// A WristNote colour: one value for each appearance the HIG asks custom
/// colours to cover (light, dark, and increased contrast in each). As a
/// `ShapeStyle` it picks its value from the view's environment.
public struct AdaptiveColor: ShapeStyle, Hashable, Sendable {
  public let light: RGB
  public let dark: RGB
  public let lightIncreased: RGB
  public let darkIncreased: RGB

  public init(light: UInt32, dark: UInt32, lightIncreased: UInt32, darkIncreased: UInt32) {
    self.light = RGB(hex: light)
    self.dark = RGB(hex: dark)
    self.lightIncreased = RGB(hex: lightIncreased)
    self.darkIncreased = RGB(hex: darkIncreased)
  }

  public func value(scheme: ColorScheme, contrast: ColorSchemeContrast) -> RGB {
    switch (scheme, contrast) {
    case (.dark, .increased): darkIncreased
    case (.dark, _): dark
    case (_, .increased): lightIncreased
    default: light
    }
  }

  public func resolve(in environment: EnvironmentValues) -> Color {
    value(scheme: environment.colorScheme, contrast: environment.colorSchemeContrast).color
  }
}

/// WristNote's colours (DESIGN.md, Colour). Red is not here: the microphone's
/// red is the system red, `Palette.live`, and means only "the microphone is on".
public enum Palette {
  /// Ink: WristNote's identity. Tint, the voice ring at rest, Commitments,
  /// the primary action.
  public static let accent = AdaptiveColor(
    light: 0x4F3FD8, dark: 0x9B90FF, lightIncreased: 0x3A2BB8, darkIncreased: 0xB9B1FF)

  /// Ink as a fill under white text: filled (prominent) buttons. Deeper than
  /// `accent` in dark, where the light ink that reads as text on black would
  /// leave white text on it unreadable.
  public static let accentFill = AdaptiveColor(
    light: 0x4F3FD8, dark: 0x5B4BE6, lightIncreased: 0x3A2BB8, darkIncreased: 0x4A3BD0)

  /// The ink fill behind a selected filter chip.
  public static var selectedFill: some ShapeStyle { accent.opacity(0.18) }

  #if os(iOS)
    /// The solid grouped surface content sits on (DESIGN.md, Glass).
    public static let groupedBackground = Color(.systemGroupedBackground)
  #endif

  /// The microphone is on. Nothing else is ever this colour.
  public static let live = Color.red

  /// Something needs the Wearer: a failed Note, a missing key. Always with a
  /// glyph and a word.
  public static let attention = AdaptiveColor(
    light: 0xC2410C, dark: 0xFF9F5A, lightIncreased: 0x9A3412, darkIncreased: 0xFFBF8F)

  /// Asks: what someone else requested of the Wearer.
  public static let ask = AdaptiveColor(
    light: 0x0F7B8A, dark: 0x5ED3E3, lightIncreased: 0x0A5C68, darkIncreased: 0x9AEBF5)

  /// Follow-ups: what the Wearer waits on from someone else.
  public static let followUp = AdaptiveColor(
    light: 0x8A5A00, dark: 0xF2C14E, lightIncreased: 0x6B4500, darkIncreased: 0xFFD98A)

  /// Decisions.
  public static let decision = AdaptiveColor(
    light: 0x2E7D32, dark: 0x7BD88F, lightIncreased: 0x1B5E20, darkIncreased: 0xA8EDB6)
}
