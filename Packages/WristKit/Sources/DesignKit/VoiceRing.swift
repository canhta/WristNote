import Foundation
import SwiftUI

/// How the voice ring shows the microphone's input level.
public enum LevelPresentation: Equatable, Sendable {
  /// The ring's stroke swells with the level.
  case live
  /// Reduce Motion: the ring holds still; the level shows in steps elsewhere
  /// (a variable-colour `waveform` symbol).
  case stepped
  /// Always On: the ring rests at its base width.
  case resting

  public init(reduceMotion: Bool, luminanceReduced: Bool) {
    if luminanceReduced {
      self = .resting
    } else {
      self = reduceMotion ? .stepped : .live
    }
  }
}

/// WristNote's one shape: a circle that carries a Recording from the first
/// word to the finished Note (DESIGN.md, The voice ring). It swells with the
/// level while recording, drains during Undo and fills while sending.
public struct VoiceRing: View {
  /// Stroke width at silence, and how much a full-scale voice adds to it.
  nonisolated public static let baseLineWidth: CGFloat = 4
  public static let swell: CGFloat = 8
  /// The ring around `applewatch` in an empty state (DESIGN.md, Empty states).
  public static let emptyStateDiameter: CGFloat = 72
  /// The ring at rest in the rectangular complication and the Smart Stack.
  public static let complicationDiameter: CGFloat = 36
  /// The small ring (or spinner) beside "Sending to iPhone" on the Watch.
  public static let syncStatusDiameter: CGFloat = 20

  /// The stroke width for an input level from 0 (silence) to 1, over a
  /// stroke of `base` at silence.
  public static func lineWidth(
    level: Double, presentation: LevelPresentation, base: CGFloat = baseLineWidth
  ) -> CGFloat {
    guard presentation == .live else { return base }
    return base + swell * CGFloat(min(max(level, 0), 1))
  }

  /// The level rounded down to quarters, for a display that moves in steps.
  public static func steppedLevel(_ level: Double) -> Double {
    (min(max(level, 0), 1) * 4).rounded(.down) / 4
  }

  public enum Content: Equatable, Sendable {
    /// A closed ring whose stroke follows the input level.
    case level(Double)
    /// A ring drawn to `fraction` of its circumference, from the top,
    /// clockwise, over a faint full track.
    case progress(Double)
  }

  let content: Content
  let tint: AnyShapeStyle
  let presentation: LevelPresentation
  let baseWidth: CGFloat

  /// `lineWidth` is the stroke at silence: a Watch style's ring (`WatchStyle.ring`).
  public init(
    _ content: Content, tint: some ShapeStyle, presentation: LevelPresentation = .live,
    lineWidth: CGFloat = baseLineWidth
  ) {
    self.content = content
    self.tint = AnyShapeStyle(tint)
    self.presentation = presentation
    self.baseWidth = lineWidth
  }

  /// One drawing for both kinds of content, a faint track under an arc, so
  /// a ring that turns from level to progress (Stop, then the Undo window)
  /// animates its tint, stroke and length instead of being replaced.
  public var body: some View {
    let fraction: Double
    let width: CGFloat
    let trackOpacity: Double
    switch content {
    case .level(let level):
      // Full strength even at rest: the ring is the identity, and Always On
      // dims the whole screen already.
      fraction = 1
      width = Self.lineWidth(level: level, presentation: presentation, base: baseWidth)
      trackOpacity = 0
    case .progress(let value):
      fraction = min(max(value, 0), 1)
      width = baseWidth
      trackOpacity = 0.25
    }
    return ZStack {
      Circle()
        .strokeBorder(tint.opacity(trackOpacity), lineWidth: baseWidth)
      Circle()
        .inset(by: width / 2)
        .trim(from: 0, to: fraction)
        .stroke(tint, style: StrokeStyle(lineWidth: width, lineCap: .round))
        .rotationEffect(.degrees(-90))
    }
    .accessibilityHidden(true)
  }
}

/// The 3-second Undo window after Stop, as the fraction of the ring left and
/// the whole seconds left.
public struct UndoDrain: Equatable, Sendable {
  public let until: Date
  public let window: TimeInterval

  public init(until: Date, window: TimeInterval) {
    self.until = until
    self.window = window
  }

  /// From 1 when the window opens to 0 when it closes.
  public func remaining(at now: Date) -> Double {
    guard window > 0 else { return 0 }
    return min(max(until.timeIntervalSince(now) / window, 0), 1)
  }

  /// Seconds left, rounded up: 3, 2, 1, then 0 once the window has closed.
  public func secondsLeft(at now: Date) -> Int {
    max(Int(until.timeIntervalSince(now).rounded(.up)), 0)
  }
}

/// A Recording's elapsed time as the Watch shows it.
public enum ElapsedTime {
  /// "1:15" or "1:02:05" while the Wearer looks; whole minutes in Always On,
  /// which updates the screen only about once a minute.
  public static func text(seconds: Int, luminanceReduced: Bool) -> String {
    let seconds = max(seconds, 0)
    let hours = seconds / 3_600
    let minutes = (seconds % 3_600) / 60
    if luminanceReduced {
      if hours > 0 { return "\(hours) h \(minutes) min" }
      return minutes == 0 ? "<1 min" : "\(minutes) min"
    }
    let rest = String(format: "%02d", seconds % 60)
    if hours > 0 { return "\(hours):\(String(format: "%02d", minutes)):\(rest)" }
    return "\(minutes):\(rest)"
  }
}
