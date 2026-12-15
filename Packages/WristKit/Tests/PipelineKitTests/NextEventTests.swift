import Foundation
import Testing

@testable import PipelineKit

/// The iPhone home's top card: which calendar event comes next.
@Suite struct NextEventTests {
  let now = Date(timeIntervalSince1970: 1_800_000_000)

  func setup(_ events: [CalendarEvent], on: Bool = true, grants: Bool = true) async throws
    -> CalendarSetup
  {
    let suite = "NextEventTests-\(UUID().uuidString)"
    let setup = CalendarSetup(
      source: FakeCalendar(events, grantsAccess: grants),
      settings: CalendarSettings(suiteName: suite))
    if on { _ = try await setup.turnOn() }
    return setup
  }

  @Test func isTheEarliestEventThatHasNotEnded() async throws {
    let later = CalendarEvent.make("Later", from: now.addingTimeInterval(7200))
    let soon = CalendarEvent.make("Soon", from: now.addingTimeInterval(1800))
    let over = CalendarEvent.make("Over", from: now.addingTimeInterval(-7200))

    let next = try await setup([later, over, soon]).nextEvent(now: now)

    #expect(next?.title == "Soon")
  }

  @Test func anEventUnderwayCounts() async throws {
    let underway = CalendarEvent.make("Underway", from: now.addingTimeInterval(-600), minutes: 30)
    let later = CalendarEvent.make("Later", from: now.addingTimeInterval(3600))

    let next = try await setup([later, underway]).nextEvent(now: now)

    #expect(next?.title == "Underway")
  }

  @Test func allDayEventsAreNotTheNextEvent() async throws {
    let holiday = CalendarEvent.make(
      "Holiday", from: now.addingTimeInterval(-3600), minutes: 1440, allDay: true)
    let standup = CalendarEvent.make("Standup", from: now.addingTimeInterval(3600))

    let next = try await setup([holiday, standup]).nextEvent(now: now)

    #expect(next?.title == "Standup")
  }

  @Test func asksTheCalendarOnlyForTheNextDay() async throws {
    let fake = FakeCalendar()
    let setup = CalendarSetup(
      source: fake, settings: CalendarSettings(suiteName: "NextEventTests-\(UUID())"))
    _ = try await setup.turnOn()

    _ = await setup.nextEvent(now: now)

    #expect(fake.queries == [DateInterval(start: now, end: now.addingTimeInterval(86400))])
  }

  @Test func isNothingWhileTheCalendarIsOffOrNotAllowed() async throws {
    let event = CalendarEvent.make("Soon", from: now.addingTimeInterval(1800))

    #expect(try await setup([event], on: false).nextEvent(now: now) == nil)
    #expect(try await setup([event], grants: false).nextEvent(now: now) == nil)
  }

  @Test func isNothingWhenNothingIsComingUp() async throws {
    #expect(try await setup([]).nextEvent(now: now) == nil)
  }
}
