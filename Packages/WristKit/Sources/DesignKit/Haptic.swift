import SwiftUI

/// The iPhone's haptics, each by its documented meaning (DESIGN.md, Haptics).
/// The Watch's live in the Watch app's `RecordingHaptic`.
public enum Haptic: Sendable {
  /// A Note became ready while the Wearer looks at the list.
  case noteReady
  /// The Wearer asked to try a failed Note again.
  case retry
  /// A Rule, word or key was saved.
  case saved
  /// Something failed and the screen says what.
  case problem
  /// The Wearer ticked a to-do off, or back on.
  case toDoTicked
  case toDoUnticked
  /// The Wearer deleted Notes.
  case deleted

  public var feedback: SensoryFeedback {
    switch self {
    case .noteReady, .saved, .toDoTicked: .success
    case .toDoUnticked: .selection
    case .retry: .impact(weight: .light)
    case .deleted: .impact(weight: .medium)
    case .problem: .warning
    }
  }
}
