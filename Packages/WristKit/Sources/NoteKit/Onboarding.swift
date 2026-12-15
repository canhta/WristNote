import Foundation

/// The Wearer's first run on the iPhone: notifications, the Engine, then
/// Calendar and Reminders, which are optional. Once the last step is done the
/// Wearer is not shown it again. A Wearer who later has no Engine while Notes
/// wait for one is asked to set it up again.
public struct Onboarding {
  /// What the iPhone puts in front of the Wearer when it opens.
  public enum Prompt: Sendable {
    case onboarding
    /// The Engine setup, with its disclosure.
    case engineSetup
  }

  public enum Step: CaseIterable, Sendable {
    case permissions
    case engine
    case calendarAndReminders

    /// Whether the Wearer can go on without doing anything here.
    public var isOptional: Bool { self == .calendarAndReminders }

    /// Whether the step's Continue opens a system permission alert. Such a
    /// step offers no other button (HIG, privacy: pre-alert screens), so the
    /// Wearer can always go on; the answer to the alert does not matter.
    public var asksPermissionOnContinue: Bool { self == .permissions }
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

  /// Whether the Wearer may move on from the current step: a step that is
  /// not optional must be done first, unless its Continue is what asks.
  public func canAdvance(stepDone: Bool) -> Bool {
    stepDone || step?.isOptional == true || step?.asksPermissionOnContinue == true
  }

  /// What to show when the app opens: onboarding until it is finished, then
  /// the Engine setup whenever no Engine is ready and Notes wait for one.
  public func prompt(engineReady: Bool, hasQueuedNotes: Bool) -> Prompt? {
    if !isFinished { return .onboarding }
    return !engineReady && hasQueuedNotes ? .engineSetup : nil
  }

  /// Moves on from the current step. Finishing the last one ends onboarding
  /// for good.
  public mutating func advance() {
    guard !isFinished else { return }
    index += 1
    if isFinished { defaults.set(true, forKey: Self.finishedKey) }
  }
}
