import Foundation

/// The Wearer's first run on the iPhone: notifications, the Engine, then
/// Calendar and Reminders. Every step can be passed: the Engine's key can wait
/// ("Not Now"), and Calendar and Reminders are optional. Once the last step is
/// done the Wearer is not shown it again. A Wearer who later has no Engine
/// while Notes wait for one is asked to set it up again.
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

    /// Whether the step's Continue opens a system permission alert. Such a
    /// step offers no other button (HIG, privacy: pre-alert screens); the
    /// answer to the alert does not matter.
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

  /// Whether the step on screen is the last: its button finishes.
  public var isOnLastStep: Bool { step == Step.allCases.last }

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
