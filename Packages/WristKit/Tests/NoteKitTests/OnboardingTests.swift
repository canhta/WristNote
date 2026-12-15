import Foundation
import Testing

@testable import NoteKit

@Suite struct OnboardingTests {
  func defaults() throws -> UserDefaults {
    try #require(UserDefaults(suiteName: "OnboardingTests-\(UUID())"))
  }

  @Test func theStepsAreNotificationsThenEngineThenOptionalCalendarAndReminders() throws {
    let onboarding = Onboarding(in: try defaults())

    #expect(Onboarding.Step.allCases == [.permissions, .engine, .calendarAndReminders])
    #expect(Onboarding.Step.allCases.filter(\.isOptional) == [.calendarAndReminders])
    #expect(onboarding.step == .permissions)
  }

  @Test func advancingWalksTheStepsAndTheLastOneFinishesOnboarding() throws {
    var onboarding = Onboarding(in: try defaults())

    onboarding.advance()
    #expect(onboarding.step == .engine)
    #expect(!onboarding.isFinished)

    onboarding.advance()
    #expect(onboarding.step == .calendarAndReminders)
    #expect(!onboarding.isFinished)

    onboarding.advance()
    #expect(onboarding.isFinished)
    #expect(onboarding.step == nil)
  }

  @Test func onboardingStaysFinishedOnceTheWearerHasBeenThroughIt() throws {
    let defaults = try defaults()
    #expect(!Onboarding(in: defaults).isFinished)

    var onboarding = Onboarding(in: defaults)
    for _ in Onboarding.Step.allCases { onboarding.advance() }

    #expect(Onboarding(in: defaults).isFinished)
  }

  @Test func leavingBeforeTheLastStepDoesNotFinishOnboarding() throws {
    let defaults = try defaults()
    var onboarding = Onboarding(in: defaults)
    onboarding.advance()

    #expect(!Onboarding(in: defaults).isFinished)
    #expect(Onboarding(in: defaults).step == .permissions)
  }

  /// The HIG's screen before a system alert has one button, Continue, and
  /// that button opens the alert: the Wearer never has to do something first.
  @Test func thePermissionsStepAsksOnContinueSoItAlwaysMovesOn() throws {
    let onboarding = Onboarding(in: try defaults())

    #expect(onboarding.step == .permissions)
    #expect(onboarding.step?.asksPermissionOnContinue == true)
    #expect(onboarding.canAdvance(stepDone: false))
    #expect(
      Onboarding.Step.allCases.filter(\.asksPermissionOnContinue) == [.permissions])
  }

  @Test func theEngineStepMovesOnOnlyOnceDoneAndTheOptionalOneAnyway() throws {
    var onboarding = Onboarding(in: try defaults())

    onboarding.advance()
    #expect(onboarding.step == .engine)
    #expect(!onboarding.canAdvance(stepDone: false))
    #expect(onboarding.canAdvance(stepDone: true))

    onboarding.advance()
    #expect(onboarding.step == .calendarAndReminders)
    #expect(onboarding.canAdvance(stepDone: false))
  }

  @Test func aNewWearerIsShownOnboarding() throws {
    let onboarding = Onboarding(in: try defaults())

    #expect(onboarding.prompt(engineReady: false, hasQueuedNotes: false) == .onboarding)
    #expect(onboarding.prompt(engineReady: true, hasQueuedNotes: true) == .onboarding)
  }

  @Test func afterOnboardingAWearerWithoutAnEngineIsAskedAgainOnlyWhileNotesWait() throws {
    var onboarding = Onboarding(in: try defaults())
    for _ in Onboarding.Step.allCases { onboarding.advance() }

    #expect(onboarding.prompt(engineReady: false, hasQueuedNotes: true) == .engineSetup)
    #expect(onboarding.prompt(engineReady: false, hasQueuedNotes: false) == nil)
    #expect(onboarding.prompt(engineReady: true, hasQueuedNotes: true) == nil)
  }
}
