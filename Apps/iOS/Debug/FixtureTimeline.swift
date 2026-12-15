#if DEBUG
  import EngineKit
  import Foundation
  import NoteKit
  import PipelineKit
  import SwiftData

  /// Simulator checks of the home screen without a Watch: a week of Notes in
  /// every Mode, some in Series, and an event starting soon.
  /// `-seedTimelineNotes`, `-searchNotes <text>` and
  /// `-noteFilter <all|memos|meetings|lectures|series>`. The Notes carry
  /// OpenAI usage and one Question was asked, for the Privacy sheet.
  /// `-seedStatusNotes` adds a queued, a processing and a failed Note.
  /// `-seedOrphanRule` also stores a Rule for a Series that does not exist.
  /// `-seedTemplates` stores a Template of the Wearer's own, a Mode default,
  /// a Rule that picks a Template, and gives the meeting Note a section and a
  /// Template that has changed since.
  enum FixtureTimeline {
    static let launchArgument = "-seedTimelineNotes"

    private static func pick(_ english: String, _ vietnamese: String) -> String {
      FixtureLanguage.pick(english, vietnamese)
    }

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
        note.processedAt = at
        note.usage = Usage(
          audioSeconds: 95,
          tokensByModel: [
            EngineKit.ModelConfiguration.current.answer.id: TokenUsage(
              input: 1_200, cachedInput: 0, output: 180)
          ])
      }
      make(
        pick("Revised deck for Lan", "Bản trình bày đã sửa cho Lan"),
        pick(
          "Send Lan the revised deck before the design review.",
          "Gửi Lan bản trình bày đã sửa trước buổi xem xét thiết kế."), .memo,
        daysAgo: 0, hour: 9,
        said: pick(
          "I'll send Lan the revised deck before Friday's design review.",
          "Tôi sẽ gửi Lan bản trình bày đã sửa trước buổi xem xét thiết kế thứ Sáu."))
      make(
        pick("Pricing slide decision", "Quyết định về trang giá"),
        pick(
          "Launch moves to May; pricing slide still open.",
          "Ra mắt dời sang tháng Năm; trang giá vẫn chưa chốt."), .meeting,
        daysAgo: 0, hour: 11, series: designSync,
        said: pick(
          "We agreed the launch moves to May, and the pricing slide is still open.",
          "Chúng tôi thống nhất dời ra mắt sang tháng Năm, và trang giá vẫn chưa chốt."))
      make(
        pick("Standup", "Họp nhanh"),
        pick(
          "Minh needs the Q1 budget numbers by Thursday.",
          "Minh cần số liệu ngân sách quý một trước thứ Năm."), .meeting, daysAgo: 1, hour: 9,
        series: standup,
        said: pick(
          "Minh asked for the Q1 budget numbers by Thursday.",
          "Minh xin số liệu ngân sách quý một trước thứ Năm."))
      make(
        pick("Entropy", "Entropi"),
        pick(
          "Entropy never decreases in a closed system.",
          "Entropi không bao giờ giảm trong một hệ kín."), .lecture, daysAgo: 1, hour: 14,
        said: pick(
          "Entropy never decreases in a closed system, which is the second law.",
          "Entropi không bao giờ giảm trong một hệ kín, đó là định luật thứ hai."))
      make(
        pick("Groceries", "Đi chợ"),
        pick("Buy rice, eggs and coffee.", "Mua gạo, trứng và cà phê."), .memo, daysAgo: 3,
        hour: 18,
        said: pick(
          "Remember to buy rice, eggs and coffee on the way home.",
          "Nhớ mua gạo, trứng và cà phê trên đường về nhà."))
      make(
        pick("Hero image review", "Xem lại ảnh chính"),
        pick("Lan wants a lighter hero image.", "Lan muốn ảnh chính sáng hơn."), .meeting,
        daysAgo: 8, hour: 10, series: designSync,
        said: pick(
          "Lan wants a lighter hero image before the review.",
          "Lan muốn ảnh chính sáng hơn trước buổi xem xét."))
      make(
        pick("Standup", "Họp nhanh"),
        pick("Hoa is waiting on the room booking.", "Hoa đang chờ đặt phòng họp."), .meeting,
        daysAgo: 8, hour: 9, series: standup,
        said: pick(
          "Hoa is still waiting on the room booking.", "Hoa vẫn đang chờ đặt phòng họp."))
      if ProcessInfo.processInfo.arguments.contains("-seedStatusNotes") {
        for (status, hour) in [(NoteStatus.queued, 8), (.processing, 7), (.failed, 6)] {
          let note = Note(
            id: UUID(),
            recordedAt: calendar.date(bySettingHour: hour, minute: 5, second: 0, of: .now) ?? .now)
          context.insert(note)
          note.mode = .memo
          note.status = status
        }
      }
      context.insert(
        QuestionUsage(
          noteID: UUID(), askedAt: .now,
          usage: Usage(
            audioSeconds: 0,
            tokensByModel: [
              EngineKit.ModelConfiguration.current.answer.id: TokenUsage(
                input: 700, cachedInput: 0, output: 60)
            ])))
      if ProcessInfo.processInfo.arguments.contains("-seedTemplates") {
        let notes = (try? context.fetch(FetchDescriptor<Note>())) ?? []
        if let meeting = notes.first(where: { $0.title == "Pricing slide decision" }) {
          let written = Template(
            id: FixtureTemplates.client.id, name: FixtureTemplates.client.name,
            instructions: "Focus on the budget.")
          meeting.appliedTemplate = ResolvedTemplate(template: written, source: .note).applied
          meeting.sections = [
            NoteSection(heading: "Budget", text: "- The pricing slide is still open.")
          ]
        }
      }
      try? context.save()
    }

    static func seedOrphanRule() {
      guard ProcessInfo.processInfo.arguments.contains("-seedOrphanRule") else { return }
      Rule.store([
        Rule(when: .mode(.meeting), sendTo: .reminders),
        Rule(when: .series(UUID()), sendTo: .reminders),
      ])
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

  /// `-seedTemplates`: a Template of the Wearer's own, a default for
  /// meetings and a Rule on the title of an event, for screenshots.
  enum FixtureTemplates {
    static let client = Template(
      id: TemplateID("custom.5E5D7C1A-0000-4000-8000-000000000076"),
      name: "Client check-in", summary: "A short call with a client.",
      instructions: "Focus on the budget and on what was promised to the client.",
      sections: [
        TemplateSection(heading: "Budget", focus: "Numbers and decisions about money."),
        TemplateSection(heading: "Promises"),
      ])

    static func seedIfAsked() {
      guard ProcessInfo.processInfo.arguments.contains("-seedTemplates") else { return }
      var settings = TemplateSettings()
      settings.save(client)
      settings.modeDefaults[.meeting] = .oneOnOne
      settings.store()
      Rule.store([
        Rule(when: .eventWord("stand-up"), useTemplate: .standUp),
        Rule(when: .attendee("Lan"), useTemplate: client.id),
        Rule(when: .mode(.meeting), sendTo: .reminders),
      ])
    }
  }
#endif
