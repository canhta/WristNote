import Foundation
import SwiftData
import Testing

@testable import NoteKit

/// The iPhone home: Notes by local day, and Notes by Series.
@Suite struct NoteTimelineTests {
  static func calendar(_ zone: String) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone) ?? .gmt
    return calendar
  }

  /// 2026-12-15 23:30 UTC.
  static let lateInLondon = Date(timeIntervalSince1970: 1_797_377_400)

  static func note(_ title: String, at date: Date) -> Note {
    let note = Note(id: UUID(), recordedAt: date)
    note.title = title
    return note
  }

  @Test func groupsNotesByLocalDayNewestFirst() {
    let calendar = Self.calendar("Europe/London")
    let morning = Self.note("morning", at: Self.lateInLondon.addingTimeInterval(-10 * 3600))
    let night = Self.note("night", at: Self.lateInLondon)
    let yesterday = Self.note("yesterday", at: Self.lateInLondon.addingTimeInterval(-24 * 3600))

    let days = NoteTimeline.days(of: [yesterday, morning, night], calendar: calendar)

    #expect(days.map { $0.notes.map(\.title) } == [["night", "morning"], ["yesterday"]])
    #expect(
      days.map(\.start) == [
        calendar.startOfDay(for: night.recordedAt), calendar.startOfDay(for: yesterday.recordedAt),
      ])
  }

  @Test func theSameInstantFallsOnDifferentDaysInDifferentTimeZones() {
    let note = Self.note("late", at: Self.lateInLondon)

    let london = NoteTimeline.days(of: [note], calendar: Self.calendar("Europe/London"))
    let saigon = NoteTimeline.days(of: [note], calendar: Self.calendar("Asia/Ho_Chi_Minh"))
    let honolulu = NoteTimeline.days(of: [note], calendar: Self.calendar("Pacific/Honolulu"))

    func day(_ days: [NoteDay], _ calendar: Calendar) -> DateComponents {
      calendar.dateComponents([.year, .month, .day], from: days[0].start)
    }
    #expect(
      day(london, Self.calendar("Europe/London")) == DateComponents(year: 2026, month: 12, day: 15))
    #expect(
      day(saigon, Self.calendar("Asia/Ho_Chi_Minh"))
        == DateComponents(year: 2026, month: 12, day: 16))
    #expect(
      day(honolulu, Self.calendar("Pacific/Honolulu"))
        == DateComponents(year: 2026, month: 12, day: 15))
  }

  @Test func twoNotesAroundLocalMidnightAreOnDifferentDaysButNotAroundUTCMidnight() {
    let saigon = Self.calendar("Asia/Ho_Chi_Minh")
    // 16:59 UTC and 17:01 UTC are either side of local midnight in Saigon (UTC+7).
    let before = Self.note("before", at: Date(timeIntervalSince1970: 1_797_353_940))
    let after = Self.note("after", at: Date(timeIntervalSince1970: 1_797_354_060))

    let days = NoteTimeline.days(of: [before, after], calendar: saigon)

    #expect(days.map { $0.notes.map(\.title) } == [["after"], ["before"]])
    let utc = NoteTimeline.days(of: [before, after], calendar: Self.calendar("UTC"))
    #expect(utc.map { $0.notes.count } == [2])
  }

  @Test func noNotesIsNoDays() {
    #expect(NoteTimeline.days(of: [], calendar: Self.calendar("UTC")).isEmpty)
  }

  @Test func seriesGroupsListTheirNotesNewestFirstAndTheMostRecentSeriesFirst() throws {
    let container = try ModelContainer(
      for: NoteStore.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let context = ModelContext(container)
    let sync = Series(eventID: "sync", title: "Design sync")
    let standup = Series(eventID: "standup", title: "Standup")
    let base = Self.lateInLondon
    let syncOld = Self.note("sync old", at: base.addingTimeInterval(-7 * 86400))
    let syncNew = Self.note("sync new", at: base.addingTimeInterval(-86400))
    let standupNew = Self.note("standup", at: base)
    let loose = Self.note("loose", at: base)
    for series in [sync, standup] { context.insert(series) }
    for note in [syncOld, syncNew, standupNew, loose] { context.insert(note) }
    syncOld.series = sync
    syncNew.series = sync
    standupNew.series = standup

    let groups = NoteTimeline.series(of: [loose, syncOld, standupNew, syncNew])

    #expect(groups.map(\.series.title) == ["Standup", "Design sync"])
    #expect(groups.map { $0.notes.map(\.title) } == [["standup"], ["sync new", "sync old"]])
  }

  @Test func seriesGroupsOnlyCountTheNotesGiven() throws {
    let container = try ModelContainer(
      for: NoteStore.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let context = ModelContext(container)
    let sync = Series(eventID: "sync", title: "Design sync")
    context.insert(sync)
    let kept = Self.note("kept", at: Self.lateInLondon)
    let hidden = Self.note("hidden", at: Self.lateInLondon)
    context.insert(kept)
    context.insert(hidden)
    kept.series = sync
    hidden.series = sync

    #expect(NoteTimeline.series(of: [kept]).map { $0.notes.map(\.title) } == [["kept"]])
    #expect(NoteTimeline.series(of: []).isEmpty)
  }
}
