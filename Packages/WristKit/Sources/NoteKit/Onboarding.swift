import Foundation

/// The Wearer's first run on the iPhone: notifications, the Engine, then
/// Calendar and Reminders. Every step can be passed: the Engine's key can wait
/// ("Not Now"), and Calendar and Reminders are optional. Once the last step is
/// done the Wearer is not shown it again. A Wearer who later has no Engine
/// while Notes wait for one is asked to set it up, once per problem: the
/// Notes list keeps a row for it.
public struct Onboarding {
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
  /// The problems asked about since the Engine could last run.
  private static let askedKey = "onboarding.askedProblems"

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

  /// Whether to put the setup of `problem`, what keeps the Engine from
  /// running, in front of the Wearer now: once per problem, remembered across
  /// launches, until none is left (`problem` is nil). While `mayAsk` is
  /// false, nothing is asked and the problem can still be asked about later.
  public func asksForSetup(of problem: String?, mayAsk: Bool) -> Bool {
    guard let problem else {
      defaults.removeObject(forKey: Self.askedKey)
      return false
    }
    let asked = defaults.stringArray(forKey: Self.askedKey) ?? []
    guard isFinished, mayAsk, !asked.contains(problem) else { return false }
    defaults.set(asked + [problem], forKey: Self.askedKey)
    return true
  }

  /// Moves on from the current step. Finishing the last one ends onboarding
  /// for good.
  public mutating func advance() {
    guard !isFinished else { return }
    index += 1
    if isFinished { defaults.set(true, forKey: Self.finishedKey) }
  }
}
