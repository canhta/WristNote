import SwiftUI

/// Motion tokens (DESIGN.md, Motion). Short springs, always interruptible.
public enum Motion {
  /// A screen's state changes: ready → recording → stopped.
  public static let state = Animation.snappy(duration: 0.3)
  /// A Mark lands, a state changes.
  public static let feedback = Animation.bouncy(duration: 0.35, extraBounce: 0.1)
  /// The voice ring following the input level, about ten updates a second.
  public static let level = Animation.linear(duration: 0.1)
  /// A Note arriving in the list.
  public static let reveal = Animation.smooth(duration: 0.45)
  /// What a state change becomes under Reduce Motion: a fade, no movement.
  public static let crossFade = Animation.easeInOut(duration: 0.2)

  public enum Kind: Sendable {
    case state
    case feedback
    case level
    case reveal
  }
}

/// Whether and how to animate, from the Wearer's Reduce Motion setting. Under
/// Reduce Motion state changes cross-fade, and feedback, level and symbol
/// motion stop: the HIG asks to cut "automatic and repetitive animations,
/// including zooming, scaling, and peripheral motion".
public struct MotionPolicy: Equatable, Sendable {
  public let reduceMotion: Bool

  public init(reduceMotion: Bool) {
    self.reduceMotion = reduceMotion
  }

  /// The animation for a kind of change, or nil to change without one.
  public func animation(_ kind: Motion.Kind) -> Animation? {
    switch (kind, reduceMotion) {
    case (.state, false): Motion.state
    case (.feedback, false): Motion.feedback
    case (.level, false): Motion.level
    case (.reveal, false): Motion.reveal
    case (.state, true), (.reveal, true): Motion.crossFade
    case (.feedback, true), (.level, true): nil
    }
  }

  /// Symbol effects (breathe, bounce, draw on) play only without Reduce Motion.
  public var playsSymbolEffects: Bool { !reduceMotion }

  /// A Note opens with a zoom from its row, or with the standard push.
  public var zoomsIntoNotes: Bool { !reduceMotion }

  /// The transition for a view that appears or disappears with a state change.
  public var transition: AnyTransition {
    reduceMotion ? .opacity : .scale(scale: 0.9).combined(with: .opacity)
  }
}

extension EnvironmentValues {
  /// The motion policy for the Wearer's current Reduce Motion setting.
  public var motionPolicy: MotionPolicy { MotionPolicy(reduceMotion: accessibilityReduceMotion) }
}
