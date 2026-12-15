import Foundation

/// The Wearer's first run on the iPhone: notifications, the Engine, then
/// Calendar and Reminders, which are optional. Once the last step is done the
/// Wearer is not shown it again.
public struct Onboarding {
  public enum Step: CaseIterable, Sendable {
    case permissions
    case engine
    case calendarAndReminders

    /// Whether the Wearer can go on without doing anything here.
    public var isOptional: Bool { self == .calendarAndReminders }
  }

  private static let finishedKey = "onboarding.finished"

  private let defaults: UserDefaults
  private var index = 0

  public init(in defaults: UserDefaults = .standard) {
    self.defaults = defaults
    if defaults.bool(forKey: Self.finishedKey) { index = Step.allCases.count }
  }

  /// The step on screen; nil once onboarding is finished.
  public var step: Step? {
    Step.allCases.indices.contains(index) ? Step.allCases[index] : nil
  }

  public var isFinished: Bool { step == nil }

  /// Moves on from the current step. Finishing the last one ends onboarding
  /// for good.
  public mutating func advance() {
    guard !isFinished else { return }
    index += 1
    if isFinished { defaults.set(true, forKey: Self.finishedKey) }
  }
}
