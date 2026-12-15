import SwiftUI

/// Spacing steps (DESIGN.md, Spacing and shape). Groups are tight, separation
/// between groups is generous.
public enum Spacing {
  public static let xxs: CGFloat = 2
  public static let xs: CGFloat = 4
  public static let s: CGFloat = 8
  public static let m: CGFloat = 12
  public static let l: CGFloat = 16
  public static let xl: CGFloat = 24
  public static let xxl: CGFloat = 32
}

/// Corner radii. Buttons and pills are capsules and need none.
public enum Radius {
  /// Mode tiles and Item glyph wells.
  public static let tile: CGFloat = 8
  /// The few cards: the next event, onboarding panels.
  public static let card: CGFloat = 16

  /// The radius of a shape nested `padding` inside a container of radius
  /// `outer`, so the two curves share a centre.
  public static func concentric(in outer: CGFloat, padding: CGFloat) -> CGFloat {
    max(outer - padding, 0)
  }
}

/// Type styles beyond the system's text styles (DESIGN.md, Type).
public enum Typography {
  /// Numbers that are time running: elapsed time, durations, the Undo
  /// countdown. SF Rounded like the Watch's own live numbers; monospaced
  /// digits so they do not jitter. Still a text style, so it scales.
  public static func liveNumerals(_ style: Font.TextStyle) -> Font {
    .system(style, design: .rounded).weight(.semibold).monospacedDigit()
  }
}
