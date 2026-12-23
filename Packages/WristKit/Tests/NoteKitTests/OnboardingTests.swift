import Foundation
import Testing

@testable import NoteKit

@Suite struct OnboardingTests {
  func defaults() throws -> UserDefaults {
    try #require(UserDefaults(suiteName: "OnboardingTests-\(UUID())"))
  }

  @Test func theStepsAreNotificationsThenEngineThenCalendarAndReminders() throws {
    var onboarding = Onboarding(in: try defaults())

    #expect(Onboarding.Step.allCases == [.permissions, .engine, .calendarAndReminders])
    #expect(onboarding.step == .permissions)
    #expect(!onboarding.isOnLastStep)
    onboarding.advance()
    onboarding.advance()
    #expect(onboarding.isOnLastStep)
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
  @Test func thePermissionsStepAsksOnContinue() throws {
    let onboarding = Onboarding(in: try defaults())

    #expect(onboarding.step == .permissions)
    #expect(onboarding.step?.asksPermissionOnContinue == true)
    #expect(
      Onboarding.Step.allCases.filter(\.asksPermissionOnContinue) == [.permissions])
  }

  func finished(in defaults: UserDefaults) -> Onboarding {
    var onboarding = Onboarding(in: defaults)
    for _ in Onboarding.Step.allCases { onboarding.advance() }
    return onboarding
  }

  @Test func aProblemIsAskedAboutOnceEvenAcrossLaunches() throws {
    let defaults = try defaults()
    let onboarding = finished(in: defaults)
    #expect(onboarding.asksForSetup(of: "key", mayAsk: true))
    #expect(!onboarding.asksForSetup(of: "key", mayAsk: true))

    let relaunched = Onboarding(in: defaults)
    #expect(!relaunched.asksForSetup(of: "key", mayAsk: true))
    // Another problem asks once too, and the first stays asked about.
    #expect(relaunched.asksForSetup(of: "agreement", mayAsk: true))
    #expect(!relaunched.asksForSetup(of: "agreement", mayAsk: true))
    #expect(!relaunched.asksForSetup(of: "key", mayAsk: true))
  }

  @Test func aProblemThatWasPutRightAndComesBackIsNew() throws {
    let onboarding = finished(in: try defaults())
    #expect(onboarding.asksForSetup(of: "key", mayAsk: true))

    #expect(!onboarding.asksForSetup(of: nil, mayAsk: false))
    #expect(onboarding.asksForSetup(of: "key", mayAsk: true))
  }

  @Test func aProblemThatCouldNotBeAskedAboutIsAskedAboutLater() throws {
    let onboarding = finished(in: try defaults())

    #expect(!onboarding.asksForSetup(of: "key", mayAsk: false))
    #expect(onboarding.asksForSetup(of: "key", mayAsk: true))
  }

  @Test func nothingIsAskedDuringOnboarding() throws {
    let onboarding = Onboarding(in: try defaults())
    #expect(!onboarding.asksForSetup(of: "key", mayAsk: true))
  }
}
