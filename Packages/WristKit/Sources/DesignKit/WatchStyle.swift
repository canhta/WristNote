import Foundation
import NoteKit
import SwiftUI

/// What a Watch screen is showing, as far as its style cares: the state the
/// Recording is in, or the kind of Note page (DESIGN.md, Watch styles).
public enum WatchScene: Hashable, Sendable {
  /// At rest, ready to record; also while the latest Recording is sending.
  case home
  /// The microphone is on.
  case recording
  /// Paused or interrupted.
  case paused
  /// The Undo window after Stop.
  case undo
  /// A Note that failed, and the screen that says so.
  case failed
  /// A Note page led by Items of this kind; nil for a page of no kind
  /// (the summary, Flagged, Actions).
  case page(ItemKind?)
  /// Settings, sheets and anything that is not a state.
  case neutral
}

/// A look the Wearer picks for the Watch app in Settings. Every style has the
/// same controls in the same places and the same VoiceOver order; they differ
/// only in the tokens below (DESIGN.md, Watch styles).
public enum WatchStyle: String, CaseIterable, Identifiable, Sendable {
  /// A gradient per state behind the screen, as Timers, Noise and Activity do.
  case stateWash
  /// Black everywhere, a thin ring, colour on controls only.
  case instrument
  /// Type a step larger, a thicker ring, large toolbar buttons.
  case bigNumbers

  public static let defaultsKey = "watchStyle"
  public static let `default` = WatchStyle.stateWash

  public var id: Self { self }

  /// The style's name in Settings.
  public func name(in locale: Locale = .current) -> String {
    switch self {
    case .stateWash: localized("State wash", table: "DesignKit", in: locale)
    case .instrument: localized("Instrument", table: "DesignKit", in: locale)
    case .bigNumbers: localized("Big numbers", table: "DesignKit", in: locale)
    }
  }

  // MARK: colorUse

  /// Where the style spends colour.
  public enum ColorUse: Sendable {
    /// The background says the state; controls keep their own colours.
    case backgrounds
    /// Only controls, the ring and state glyphs are coloured.
    case controls
  }

  public var colorUse: ColorUse {
    switch self {
    case .stateWash: .backgrounds
    case .instrument, .bigNumbers: .controls
    }
  }

  // MARK: background(state)

  /// The colour washed behind a scene, or nil for black. Increase Contrast
  /// turns every wash off: the state still has its glyph and word.
  public func wash(for scene: WatchScene, increasedContrast: Bool = false) -> RGB? {
    guard colorUse == .backgrounds, !increasedContrast else { return nil }
    return switch scene {
    case .home, .undo: Palette.Wash.lime
    case .paused: Palette.Wash.grey
    case .failed: Palette.Wash.attention
    case .page(let kind): kind.map(Palette.Wash.kind) ?? Palette.Wash.lime
    // The microphone is on: the screen stays black, red only on the ring
    // (HIG: no full-screen colour on a view that stays on screen).
    case .recording, .neutral: nil
    }
  }

  // MARK: ringStyle

  public struct RingStyle: Equatable, Sendable {
    /// The ring's widest size; it shrinks to fit a small screen.
    public let diameter: CGFloat
    /// The stroke at silence.
    public let lineWidth: CGFloat

    /// How far the system's glass draws a circular button outside its label
    /// (measured on watchOS 27).
    public static let glassOutset: CGFloat = 10
    /// The glass outset plus the black hairline left between the button and
    /// the stroke.
    public static let controlMargin: CGFloat = glassOutset + 4

    /// The drawn button's diameter for a label `diameter` wide.
    public static func controlFace(label diameter: CGFloat) -> CGFloat {
      diameter + 2 * glassOutset
    }

    /// The label size of the control inside a ring drawn `diameter` wide:
    /// the button fills the ring but for a hairline, whatever the stroke.
    public func controlDiameter(inRing diameter: CGFloat) -> CGFloat {
      max(diameter - 2 * (lineWidth + Self.controlMargin), 0)
    }
  }

  public var ring: RingStyle {
    switch self {
    case .stateWash: RingStyle(diameter: 100, lineWidth: VoiceRing.baseLineWidth)
    case .instrument: RingStyle(diameter: 100, lineWidth: 2)
    case .bigNumbers: RingStyle(diameter: 80, lineWidth: 5)
    }
  }

  // MARK: controlFill

  /// The drawn diameter of the record screen's corner buttons (Mark, Pause,
  /// Stop on a break): a regular bottom toolbar button's, and a step larger
  /// in Big numbers.
  public var cornerControlDiameter: CGFloat {
    self == .bigNumbers ? 40 : 33
  }

  /// How far below the bottom safe area watchOS draws a bottom toolbar's
  /// buttons, into the screen's corners (measured on watchOS 27, 44 mm). The
  /// record screen's corner buttons sit there too, so the ring keeps the
  /// height above them.
  public static let cornerControlOverhang: CGFloat = 9

  /// How far in from the leading and trailing safe area a bottom toolbar's
  /// buttons sit (measured on watchOS 27, 44 mm).
  public static let cornerControlInset: CGFloat = 9

  // MARK: typeScale

  /// Text styles, one step larger in Big numbers. Still text styles, so
  /// Dynamic Type and Bold Text apply on top.
  public struct TypeScale: Equatable, Sendable {
    /// The elapsed time (in live numerals).
    public let elapsed: Font.TextStyle
    /// State words: Paused, Stopped.
    public let state: Font.TextStyle
    /// A Note's title on its first page.
    public let title: Font.TextStyle
    /// A Note's title in Recent.
    public let rowTitle: Font.TextStyle
    /// Item and one-liner text.
    public let reading: Font.TextStyle
  }

  public var type: TypeScale {
    switch self {
    case .stateWash, .instrument:
      TypeScale(
        elapsed: .title2, state: .headline, title: .title3, rowTitle: .headline, reading: .body)
    case .bigNumbers:
      TypeScale(
        elapsed: .largeTitle, state: .title3, title: .title2, rowTitle: .title3, reading: .title3)
    }
  }
}

extension EnvironmentValues {
  /// The Watch style the Wearer picked.
  @Entry public var watchStyle: WatchStyle = .default
}

extension Palette {
  /// The colours a State wash puts behind a screen: near-black, each tinted
  /// toward its state, so the lime ring and Record control carry the colour.
  /// Each takes white text at 4.5:1 or better at its brightest, the top of
  /// the gradient.
  public enum Wash {
    public static let lime = RGB(hex: 0x1C2400)
    public static let grey = RGB(hex: 0x303030)
    public static let attention = RGB(hex: 0x4D1A05)
    public static let ask = RGB(hex: 0x06363D)
    public static let followUp = RGB(hex: 0x3D2A00)
    public static let decision = RGB(hex: 0x0D2246)
    public static let reference = RGB(hex: 0x2A2A2E)

    public static let all = [lime, grey, attention, ask, followUp, decision, reference]

    /// A Note page's wash, from the kind of Items it leads with.
    public static func kind(_ kind: ItemKind) -> RGB {
      switch kind {
      case .commitment, .task: lime
      case .ask: ask
      case .followUp: followUp
      case .decision: decision
      case .keyPoint, .term, .reviewQuestion, .openQuestion: reference
      }
    }
  }
}

/// What a scene's background is drawn as, once the Wearer's settings have had
/// their say (DESIGN.md, Watch styles).
public enum WashPresentation: Equatable, Sendable {
  case black
  /// The colour at the top fading to a darker shade at the bottom.
  case gradient(RGB)
  /// One flat colour: Reduce Transparency.
  case flat(RGB)
  /// Always On: the colour dimmed to this opacity over black.
  case dimmed(RGB, opacity: Double)

  public static let alwaysOnOpacity = 0.3

  public init(
    style: WatchStyle, scene: WatchScene, increasedContrast: Bool, reduceTransparency: Bool,
    luminanceReduced: Bool
  ) {
    guard let wash = style.wash(for: scene, increasedContrast: increasedContrast) else {
      self = .black
      return
    }
    if luminanceReduced {
      self = .dimmed(wash, opacity: Self.alwaysOnOpacity)
    } else if reduceTransparency {
      self = .flat(wash)
    } else {
      self = .gradient(wash)
    }
  }
}

/// The full-screen background of a Watch scene in the Wearer's style.
public struct WatchBackdrop: View {
  let scene: WatchScene
  @Environment(\.watchStyle) private var style
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.isLuminanceReduced) private var isLuminanceReduced

  public init(_ scene: WatchScene) {
    self.scene = scene
  }

  /// Always one gradient, black drawn as black to black, so a change of
  /// scene fades from one colour to the next instead of being replaced.
  public var body: some View {
    let colors: [Color] =
      switch WashPresentation(
        style: style, scene: scene, increasedContrast: contrast == .increased,
        reduceTransparency: reduceTransparency, luminanceReduced: isLuminanceReduced)
      {
      case .black: [.black, .black]
      case .gradient(let wash): [wash.color, wash.color.mix(with: .black, by: 0.6)]
      case .flat(let wash): [wash.color, wash.color]
      case .dimmed(let wash, let opacity):
        Array(repeating: wash.color.mix(with: .black, by: 1 - opacity), count: 2)
      }
    LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
  }
}

#if os(watchOS)
  extension View {
    /// Puts the Wearer's style behind a navigation screen.
    public func watchBackdrop(_ scene: WatchScene) -> some View {
      containerBackground(for: .navigation) { WatchBackdrop(scene) }
    }

    /// Puts the Wearer's style behind one page of a vertical `TabView`.
    public func watchPageBackdrop(_ scene: WatchScene) -> some View {
      containerBackground(for: .tabView) { WatchBackdrop(scene) }
    }
  }
#endif
