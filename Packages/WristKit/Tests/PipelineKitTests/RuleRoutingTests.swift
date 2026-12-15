import DestinationKit
import EngineKit
import Foundation
import NoteKit
import SwiftData
import Testing
import TransferKit
import WristKitTestSupport

@testable import PipelineKit

/// Rules: after each Note is ready, the Rules whose condition it meets send it
/// to the Destination they name, by identity.
@Suite struct RuleRoutingTests {
  let container: ModelContainer
  let directory: URL
  let rules = Changeable<[Rule]>([])
  let startedAt = Date(timeIntervalSince1970: 1_800_000_000)

  init() throws {
    container = try Fixture.container()
    directory = try Fixture.directory()
  }

  func pipeline(
    _ destinations: [any Destination],
    draft: NoteDraft = Fixture.draft(),
    calendar: (any CalendarSource)? = nil
  ) -> NotePipeline {
    let rules = rules
    return NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: { ScriptedEngine(draft: draft) },
      destinations: destinations,
      rules: { rules.current },
      calendar: { calendar }
    )
  }

  @MainActor func storedNote(_ noteID: UUID) throws -> Note? {
    try container.mainContext.fetch(
      FetchDescriptor<Note>(predicate: #Predicate { $0.id == noteID })
    )
    .first
  }

  /// Runs one Recording to a ready Note and returns its ID.
  @discardableResult
  func record(
    through pipeline: NotePipeline, mode: Mode = .memo, at offset: TimeInterval = 0
  ) async throws -> UUID {
    let chunks = try Fixture.chunks(
      count: 1, mode: mode, startedAt: startedAt.addingTimeInterval(offset))
    for chunk in chunks { try await pipeline.receive(chunk) }
    return chunks[0].metadata.recording.noteID
  }

  // MARK: - Mode

  @Test @MainActor func aModeRuleSendsMatchingNotesToItsDestination() async throws {
    let notion = ScriptedDestination("notion", isEnabled: false)
    rules.current = [Rule(when: .mode(.meeting), sendTo: DestinationID("notion"))]
    let pipeline = pipeline([notion])

    let meeting = try await record(through: pipeline, mode: .meeting)
    try await record(through: pipeline, mode: .memo)

    #expect(notion.deliveries.map(\.noteID) == [meeting])
    #expect(
      try storedNote(meeting)?.deliveries == [
        DeliveryRecord(destination: DestinationID("notion"), succeeded: true)
      ]
    )
  }

  // MARK: - Series

  @Test @MainActor func aSeriesRuleSendsNotesOfThatSeriesOnly() async throws {
    let notion = ScriptedDestination("notion", isEnabled: false)
    let calendar = FakeCalendar([
      .make("Design sync", from: startedAt, seriesID: "design"),
      .make("Standup", from: startedAt.addingTimeInterval(3_600), seriesID: "standup"),
    ])
    let pipeline = pipeline([notion], calendar: calendar)
    try await record(through: pipeline, mode: .meeting, at: 0)
    let designSeries = try #require(
      try container.mainContext.fetch(FetchDescriptor<Series>()).first { $0.eventID == "design" })

    rules.current = [Rule(when: .series(designSeries.id), sendTo: DestinationID("notion"))]
    let nextDesign = try await record(through: pipeline, mode: .meeting, at: 1)
    let standup = try await record(through: pipeline, mode: .meeting, at: 3_600)
    let loose = try await record(through: pipeline, mode: .meeting, at: 7_200)

    #expect(notion.deliveries.map(\.noteID) == [nextDesign])
    #expect(try storedNote(standup)?.deliveries == [])
    #expect(try storedNote(loose)?.deliveries == [])
  }

  @Test @MainActor func aRuleForASeriesThatIsGoneDeliversNothingAndLeavesOtherRulesWorking()
    async throws
  {
    let notion = ScriptedDestination("notion", isEnabled: false)
    let files = ScriptedDestination("files", isEnabled: false)
    rules.current = [
      Rule(when: .series(UUID()), sendTo: DestinationID("notion")),
      Rule(when: .mode(.meeting), sendTo: DestinationID("files")),
    ]

    let noteID = try await record(through: pipeline([notion, files]), mode: .meeting)

    #expect(notion.deliveries.isEmpty)
    #expect(files.deliveries.map(\.noteID) == [noteID])
    #expect(try storedNote(noteID)?.status == .ready)
  }

  // MARK: - Words

  static let wordDraft = Fixture.draft(
    title: "Quarterly planning",
    items: [Fixture.item(.commitment, "Send Lan the Budget numbers.", segments: [0])],
    segments: [Fixture.segment(0, "We should talk about the roadmap before Friday.")]
  )

  @Test(arguments: [
    "budget",  // an Item, any case
    "ROADMAP",  // the transcript
    "planning",  // the title
    "quarterly planning",  // a phrase
  ]) @MainActor func aWordRuleMatchesWordsAnywhereInTheNote(_ word: String) async throws {
    let notion = ScriptedDestination("notion", isEnabled: false)
    rules.current = [Rule(when: .word(word), sendTo: DestinationID("notion"))]

    let noteID = try await record(through: pipeline([notion], draft: Self.wordDraft))

    #expect(notion.deliveries.map(\.noteID) == [noteID])
  }

  @Test @MainActor func aWordRuleFoldsVietnameseLikeSearchDoes() async throws {
    let notion = ScriptedDestination("notion", isEnabled: false)
    rules.current = [Rule(when: .word("dat"), sendTo: DestinationID("notion"))]
    let draft = Fixture.draft(
      title: "Mua đất ở Đà Lạt", segments: [Fixture.segment(0, "Giá đất tăng.")])

    let noteID = try await record(through: pipeline([notion], draft: draft))

    #expect(notion.deliveries.map(\.noteID) == [noteID])
  }

  @Test(arguments: [
    "bud",  // part of a word is not the word
    "launch",  // not in the Note at all
    "   ",  // a blank word matches nothing
  ]) @MainActor func aWordRuleLeavesNotesWithoutTheWordAlone(_ word: String) async throws {
    let notion = ScriptedDestination("notion", isEnabled: false)
    rules.current = [Rule(when: .word(word), sendTo: DestinationID("notion"))]

    let noteID = try await record(through: pipeline([notion], draft: Self.wordDraft))

    #expect(notion.deliveries.isEmpty)
    #expect(try storedNote(noteID)?.deliveries == [])
  }

  // MARK: - Routing

  /// Product decision: a Destination's off switch governs automatic
  /// routing only; a Rule is the Wearer's explicit instruction and delivers
  /// to a Destination that is turned off.
  @Test @MainActor func theOffSwitchStopsAutomaticDeliveryButARuleStillDelivers() async throws {
    let reminders = ScriptedDestination("reminders", isEnabled: false)
    let pipeline = pipeline([reminders])

    let automatic = try await record(through: pipeline)
    rules.current = [Rule(when: .mode(.memo), sendTo: DestinationID("reminders"))]
    let ruled = try await record(through: pipeline, at: 60)

    #expect(reminders.deliveries.map(\.noteID) == [ruled])
    #expect(try storedNote(automatic)?.deliveries == [])
  }

  @Test @MainActor func aDestinationAlreadyDeliveredToIsNotDeliveredToAgain() async throws {
    let files = ScriptedDestination("files")
    let notion = ScriptedDestination("notion", isEnabled: false)
    rules.current = [
      Rule(when: .mode(.memo), sendTo: DestinationID("files")),
      Rule(when: .word("deck"), sendTo: DestinationID("notion")),
      Rule(when: .mode(.memo), sendTo: DestinationID("notion")),
    ]

    let noteID = try await record(through: pipeline([files, notion]))

    #expect(files.deliveries.count == 1)
    #expect(notion.deliveries.count == 1)
    #expect(
      try storedNote(noteID)?.deliveries == [
        DeliveryRecord(destination: DestinationID("files"), succeeded: true),
        DeliveryRecord(destination: DestinationID("notion"), succeeded: true),
      ])
  }

  @Test @MainActor func aRuleDeliversOnlyWhatTheDestinationTakes() async throws {
    let reminders = ScriptedDestination("reminders", itemKinds: [.commitment])
    let draft = Fixture.draft(items: [
      Fixture.item(.commitment, "Book the room."), Fixture.item(.keyPoint, "Launch moves."),
    ])
    rules.current = [Rule(when: .mode(.memo), sendTo: DestinationID("reminders"))]

    try await record(through: pipeline([reminders], draft: draft))

    #expect(try #require(reminders.deliveries.first).items.map(\.text) == ["Book the room."])
  }

  @Test @MainActor func aFailedDeliveryFromARuleIsRecordedAsFailed() async throws {
    let notion = ScriptedDestination("notion", isEnabled: false, status: .failed)
    rules.current = [Rule(when: .mode(.memo), sendTo: DestinationID("notion"))]

    let noteID = try await record(through: pipeline([notion]))

    #expect(
      try storedNote(noteID)?.deliveries == [
        DeliveryRecord(destination: DestinationID("notion"), succeeded: false)
      ]
    )
    #expect(try storedNote(noteID)?.status == .ready)
  }

  @Test @MainActor func aRuleForADestinationThatIsGoneDeliversNothing() async throws {
    let files = ScriptedDestination("files")
    rules.current = [Rule(when: .mode(.memo), sendTo: DestinationID("obsidian"))]

    let noteID = try await record(through: pipeline([files]))

    #expect(try storedNote(noteID)?.status == .ready)
    #expect(
      try storedNote(noteID)?.deliveries == [
        DeliveryRecord(destination: DestinationID("files"), succeeded: true)
      ])
  }

  @Test @MainActor func withNoRulesOnlyDestinationsThatAreOnReceiveTheNote() async throws {
    let notion = ScriptedDestination("notion", isEnabled: false)
    let files = ScriptedDestination("files")

    let noteID = try await record(through: pipeline([notion, files]))

    #expect(notion.deliveries.isEmpty)
    #expect(
      try storedNote(noteID)?.deliveries == [
        DeliveryRecord(destination: DestinationID("files"), succeeded: true)
      ])
  }
}
