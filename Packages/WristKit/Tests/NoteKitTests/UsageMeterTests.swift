import Foundation
import SwiftData
import Testing

@testable import NoteKit

@Suite struct UsageMeterTests {
  static var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .gmt
    return calendar
  }

  static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0)
    -> Date
  {
    calendar.date(
      from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))
      ?? .distantPast
  }

  static func note(processedAt: Date?, seconds: Double, tokens: [String: TokenUsage] = [:]) -> Note
  {
    let note = Note(id: UUID(), recordedAt: processedAt ?? .now)
    note.processedAt = processedAt
    note.usage = Usage(audioSeconds: seconds, tokensByModel: tokens)
    return note
  }

  @Test func addsAudioAndTokensOfTheNotesProcessedInThatMonth() {
    let model = "gpt-5.4-mini"
    let notes = [
      Self.note(
        processedAt: Self.date(2026, 12, 2), seconds: 90,
        tokens: [model: TokenUsage(input: 1000, cachedInput: 200, output: 300)]),
      Self.note(
        processedAt: Self.date(2026, 12, 20), seconds: 30,
        tokens: [model: TokenUsage(input: 500, cachedInput: 0, output: 100)]),
    ]
    let usage = UsageMeter.usage(
      of: notes, questions: [], inMonthOf: Self.date(2026, 12, 14), calendar: Self.calendar)
    #expect(usage.audioSeconds == 120)
    #expect(usage.tokensByModel == [model: TokenUsage(input: 1500, cachedInput: 200, output: 400)])
  }

  @Test func theMonthChangesAtLocalMidnight() {
    let lastMinute = Self.note(processedAt: Self.date(2026, 11, 30, 23, 59), seconds: 60)
    let firstMinute = Self.note(processedAt: Self.date(2026, 12, 1, 0, 0), seconds: 600)
    let december = UsageMeter.usage(
      of: [lastMinute, firstMinute], questions: [], inMonthOf: Self.date(2026, 12, 14),
      calendar: Self.calendar)
    let november = UsageMeter.usage(
      of: [lastMinute, firstMinute], questions: [], inMonthOf: Self.date(2026, 11, 14),
      calendar: Self.calendar)
    #expect(december.audioSeconds == 600)
    #expect(november.audioSeconds == 60)
  }

  @Test func aNoteNotYetProcessedCountsForNothing() {
    let waiting = Self.note(processedAt: nil, seconds: 0)
    let usage = UsageMeter.usage(
      of: [waiting], questions: [], inMonthOf: .now, calendar: Self.calendar)
    #expect(usage == .none)
  }

  static func question(askedAt: Date, input: Int, model: String = "gpt-5.4-mini") -> QuestionUsage {
    QuestionUsage(
      noteID: UUID(), askedAt: askedAt,
      usage: Usage(
        audioSeconds: 0,
        tokensByModel: [model: TokenUsage(input: input, cachedInput: 0, output: 10)]))
  }

  @Test func aQuestionCountsInTheMonthItWasAskedEvenOnAnOlderNote() {
    let model = "gpt-5.4-mini"
    let november = Self.note(
      processedAt: Self.date(2026, 11, 20), seconds: 60,
      tokens: [model: TokenUsage(input: 1000, cachedInput: 0, output: 100)])
    let questions = [
      Self.question(askedAt: Self.date(2026, 12, 3), input: 50),
      Self.question(askedAt: Self.date(2026, 12, 9), input: 25),
      Self.question(askedAt: Self.date(2026, 11, 21), input: 7),
    ]
    let december = UsageMeter.usage(
      of: [november], questions: questions, inMonthOf: Self.date(2026, 12, 14),
      calendar: Self.calendar)
    let previous = UsageMeter.usage(
      of: [november], questions: questions, inMonthOf: Self.date(2026, 11, 14),
      calendar: Self.calendar)

    #expect(december.audioSeconds == 0)
    #expect(december.tokensByModel == [model: TokenUsage(input: 75, cachedInput: 0, output: 20)])
    #expect(previous.audioSeconds == 60)
    #expect(previous.tokensByModel == [model: TokenUsage(input: 1007, cachedInput: 0, output: 110)])
  }

  @Test func questionUsageSurvivesTheStore() throws {
    let container = try ModelContainer(
      for: NoteStore.schema,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
    let context = ModelContext(container)
    let asked = Self.question(askedAt: Self.date(2026, 12, 3), input: 50)
    context.insert(asked)
    try context.save()

    let stored = try #require(
      try ModelContext(container).fetch(FetchDescriptor<QuestionUsage>()).first)
    #expect(stored.usage == asked.usage)
    #expect(stored.noteID == asked.noteID)
    #expect(stored.askedAt == Self.date(2026, 12, 3))
  }

  @Test func usageSurvivesTheStore() throws {
    let container = try ModelContainer(
      for: NoteStore.schema,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
    let context = ModelContext(container)
    let tokens = ["gpt-5.4-mini": TokenUsage(input: 10, cachedInput: 2, output: 3)]
    context.insert(Self.note(processedAt: Self.date(2026, 12, 2), seconds: 45, tokens: tokens))
    try context.save()

    let stored = try #require(try ModelContext(container).fetch(FetchDescriptor<Note>()).first)
    #expect(stored.usage == Usage(audioSeconds: 45, tokensByModel: tokens))
    #expect(stored.processedAt == Self.date(2026, 12, 2))
  }
}
