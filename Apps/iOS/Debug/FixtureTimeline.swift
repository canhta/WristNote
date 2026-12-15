#if DEBUG
  import Foundation
  import NoteKit
  import PipelineKit
  import SwiftData

  /// Simulator checks of the home screen without a Watch: a week of Notes in
  /// every Mode, some in Series, and an event starting soon.
  /// `-seedTimelineNotes`, `-searchNotes <text>` and
  /// `-noteFilter <all|memos|meetings|lectures|series>`.
  enum FixtureTimeline {
    static let launchArgument = "-seedTimelineNotes"

    @MainActor static func seed(in context: ModelContext) {
      guard (try? context.fetchCount(FetchDescriptor<Note>())) == 0 else { return }
      let calendar = Calendar.current
      let designSync = Series(eventID: "fixture-design-sync", title: "Design sync")
      let standup = Series(eventID: "fixture-standup", title: "Team standup")
      context.insert(designSync)
      context.insert(standup)
      func make(
        _ title: String, _ oneLiner: String, _ mode: Mode, daysAgo: Int, hour: Int,
        series: Series? = nil, said: String
      ) {
        let day = calendar.date(byAdding: .day, value: -daysAgo, to: .now) ?? .now
        let at = calendar.date(bySettingHour: hour, minute: 15, second: 0, of: day) ?? day
        let note = Note(id: UUID(), recordedAt: at)
        context.insert(note)
        note.title = title
        note.oneLiner = oneLiner
        note.mode = mode
        note.status = .ready
        note.segments = [
          Segment(id: 0, startMilliseconds: 0, durationMilliseconds: 4_000, text: said)
        ]
        note.series = series
      }
      make(
        "Revised deck for Lan", "Send Lan the revised deck before the design review.", .memo,
        daysAgo: 0, hour: 9, said: "I'll send Lan the revised deck before Friday's design review.")
      make(
        "Pricing slide decision", "Launch moves to May; pricing slide still open.", .meeting,
        daysAgo: 0, hour: 11, series: designSync,
        said: "We agreed the launch moves to May, and the pricing slide is still open.")
      make(
        "Standup", "Minh needs the Q1 budget numbers by Thursday.", .meeting, daysAgo: 1, hour: 9,
        series: standup, said: "Minh asked for the Q1 budget numbers by Thursday.")
      make(
        "Entropy", "Entropy never decreases in a closed system.", .lecture, daysAgo: 1, hour: 14,
        said: "Entropy never decreases in a closed system, which is the second law.")
      make(
        "Groceries", "Buy rice, eggs and coffee.", .memo, daysAgo: 3, hour: 18,
        said: "Remember to buy rice, eggs and coffee on the way home.")
      make(
        "Hero image review", "Lan wants a lighter hero image.", .meeting, daysAgo: 8, hour: 10,
        series: designSync, said: "Lan wants a lighter hero image before the review.")
      make(
        "Standup", "Hoa is waiting on the room booking.", .meeting, daysAgo: 8, hour: 9,
        series: standup, said: "Hoa is still waiting on the room booking.")
      try? context.save()
    }
  }

  /// `-fixtureNextEvent` puts an event starting in 25 minutes on a calendar
  /// that is already switched on, for a screenshot of the Notes' top card.
  enum FixtureNextEvent {
    static func setup() -> CalendarSetup? {
      guard ProcessInfo.processInfo.arguments.contains("-fixtureNextEvent") else { return nil }
      let settings = CalendarSettings(suiteName: "fixtureNextEvent")
      settings.isEnabled = true
      return CalendarSetup(source: UpcomingEventCalendar(), settings: settings)
    }
  }

  private struct UpcomingEventCalendar: CalendarSource {
    func requestAccess() async throws -> Bool { true }

    func events(from start: Date, to end: Date) async -> [CalendarEvent] {
      [
        CalendarEvent(
          title: "Design sync", start: start.addingTimeInterval(1_500),
          end: start.addingTimeInterval(3_300), isAllDay: false,
          attendees: ["Lan Nguyen", "Sam Ortiz"], seriesID: "fixture-design-sync")
      ]
    }
  }
#endif
