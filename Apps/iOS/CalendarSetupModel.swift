import Observation
import PipelineKit
import os

/// Whether Notes take context from the Wearer's calendar, and the Wearer's
/// action on it.
@MainActor @Observable
final class CalendarSetupModel {
  private(set) var isOn: Bool
  private(set) var problem: String?

  @ObservationIgnored private let setup: CalendarSetup
  private let logger = Logger(subsystem: "com.canhta.wristnote", category: "CalendarSetup")

  init(setup: CalendarSetup) {
    self.setup = setup
    isOn = setup.isOn
  }

  /// Turns calendar context on or off. Turning it on asks for access to the
  /// calendars the first time.
  func turn(on wantsOn: Bool) async {
    problem = nil
    guard wantsOn else {
      setup.turnOff()
      isOn = false
      return
    }
    do {
      isOn = try await setup.turnOn()
    } catch {
      logger.error("Asking for calendar access failed: \(error)")
      isOn = false
    }
    if !isOn { problem = "Allow WristNote full access to Calendars in Settings." }
  }
}
