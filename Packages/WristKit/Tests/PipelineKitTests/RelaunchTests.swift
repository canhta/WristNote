import DestinationKit
import EngineKit
import Foundation
import NoteKit
import SwiftData
import Synchronization
import Testing
import TransferKit
import WristKitTestSupport

@testable import PipelineKit

/// The app may be killed at any moment. Whatever it had stored by then, the
/// next launch finishes the Note and tells everyone who has not heard.
@Suite struct RelaunchTests {
  static let start = Date(timeIntervalSince1970: 1_800_000_000)

  /// Everything outside the app that a pipeline tells about a Note. It
  /// outlives a kill.
  struct Outside {
    let watch = FakeWatch()
    let notifier = FakeNotifier()
    let files = ScriptedDestination("files")
    let reminders = ScriptedDestination("reminders", takesToDos: true)
  }

  /// The iPhone's disk as a kill right after one save leaves it, and what the
  /// Watch, the Wearer and the Destinations had been told by then.
  struct Kill {
    let disk: URL
    let watch: Int
    let notified: Int
    let files: Int
    let reminders: Int
  }

  let root: URL
  let clock = Changeable(RelaunchTests.start)

  init() throws {
    root = try Fixture.directory()
  }

  func container(on disk: URL) throws -> ModelContainer {
    try FileManager.default.createDirectory(at: disk, withIntermediateDirectories: true)
    return try ModelContainer(
      for: NoteStore.schema,
      configurations: ModelConfiguration(
        url: disk.appending(path: "store.sqlite"), cloudKitDatabase: .none))
  }

  func inbox(on disk: URL) -> ChunkInbox { ChunkInbox(directory: disk.appending(path: "chunks")) }

  func pipeline(
    _ container: ModelContainer, on disk: URL, telling outside: Outside,
    retention: AudioRetention = .keep
  ) -> NotePipeline {
    let clock = clock
    let draft = Fixture.draft(items: [Fixture.item(.commitment, "Send the deck.")])
    return NotePipeline(
      modelContainer: container,
      inbox: inbox(on: disk),
      audioDirectory: disk.appending(path: "audio"),
      engine: { ScriptedEngine(draft: draft) },
      destinations: [outside.files, outside.reminders],
      retention: { retention },
      now: { clock.current },
      watch: outside.watch,
      notifier: outside.notifier
    )
  }

  func launch(_ pipeline: NotePipeline) async {
    await PipelineScheduler(
      pipeline: pipeline, network: FakeNetworkPath(), backgroundRuns: FakeBackgroundRuns(),
      clock: TestClock()
    ).handle(.launched)
  }

  /// Makes a Note of a whole Recording in the inbox, and returns the disk as
  /// it was after each save on the way.
  func killsWhileMakingANote() async throws -> [Kill] {
    let disk = root.appending(path: "iPhone")
    let container = try container(on: disk)
    for chunk in try Fixture.chunks(count: 2, startedAt: Self.start) {
      try inbox(on: disk).store(chunk)
    }
    let outside = Outside()
    let root = root
    let kills = Mutex<[Result<Kill, any Error>]>([])
    // Posted on the pipeline's actor, before it goes on.
    let observer = NotificationCenter.default.addObserver(
      forName: ModelContext.didSave, object: nil, queue: nil
    ) { [weak container] saved in
      guard let container, (saved.object as? ModelContext)?.container === container else { return }
      kills.withLock { kills in
        let copy = root.appending(path: "kill-\(kills.count)")
        kills.append(
          Result {
            try FileManager.default.copyItem(at: disk, to: copy)
            return Kill(
              disk: copy, watch: outside.watch.notes.count,
              notified: outside.notifier.posted.count, files: outside.files.deliveries.count,
              reminders: outside.reminders.deliveries.count)
          })
      }
    }
    await launch(pipeline(container, on: disk, telling: outside))
    NotificationCenter.default.removeObserver(observer)
    return try kills.withLock { $0 }.map { try $0.get() }
  }

  @Test func aNoteIsMadeWhicheverSaveTheAppWasKilledAfter() async throws {
    let kills = try await killsWhileMakingANote()
    #expect(kills.count > 3)
    for kill in kills {
      let container = try container(on: kill.disk)
      await launch(pipeline(container, on: kill.disk, telling: Outside()))

      let notes = try ModelContext(container).fetch(FetchDescriptor<Note>())
      #expect(notes.map(\.status) == [.ready], "\(kill.disk.lastPathComponent)")
    }
  }

  @Test func everyoneHearsOfANoteWhicheverSaveTheAppWasKilledAfter() async throws {
    let kills = try await killsWhileMakingANote()
    for kill in kills {
      let after = Outside()
      let name = Comment(rawValue: kill.disk.lastPathComponent)
      await launch(
        pipeline(
          try container(on: kill.disk), on: kill.disk, telling: after,
          retention: .deleteAfterProcessing))

      #expect(kill.watch + after.watch.notes.count >= 1, name)
      #expect(kill.notified + after.notifier.posted.count >= 1, name)
      #expect(kill.files + after.files.deliveries.count == 1, name)
      #expect(kill.reminders + after.reminders.deliveries.count == 1, name)
      // The Watch's Evidence clips are cut from the audio.
      #expect(after.watch.notes.allSatisfy { $0.evidence != nil }, name)
    }
    // Once everyone has heard, a launch says nothing again.
    let last = try #require(kills.last)
    let after = Outside()
    await launch(pipeline(try container(on: last.disk), on: last.disk, telling: after))
    #expect(after.watch.notes.isEmpty)
    #expect(after.notifier.posted.isEmpty)
  }

  // MARK: - One bad Recording

  enum Damage: CaseIterable {
    case metadata, audio
  }

  @Test(arguments: Damage.allCases)
  func aRecordingThatCannotBeReadHoldsUpNothingElseAtLaunch(_ damage: Damage) async throws {
    let disk = root.appending(path: "iPhone")
    let container = try container(on: disk)
    let inbox = inbox(on: disk)
    let first = pipeline(container, on: disk, telling: Outside())
    let bad = try Fixture.chunks(count: 2, startedAt: Self.start)
    let stalled = try Fixture.chunks(count: 2, startedAt: Self.start)
    let whole = try Fixture.chunks(count: 1, startedAt: Self.start)
    try await first.receive(bad[0])
    try await first.receive(stalled[0])
    try inbox.store(bad[1])
    try inbox.store(whole[0])
    let audio = inbox.audioFile(for: bad[0].metadata.key)
    let damaged =
      switch damage {
      case .metadata: audio.deletingPathExtension().appendingPathExtension("json")
      case .audio: audio
      }
    try Data("damaged".utf8).write(to: damaged)
    clock.current = Self.start.addingTimeInterval(60 * 60)

    await launch(pipeline(container, on: disk, telling: Outside()))

    let notes = try ModelContext(container).fetch(FetchDescriptor<Note>())
    let ready = Set(notes.filter { $0.status == .ready }.map(\.id))
    #expect(
      ready == [stalled[0].metadata.recording.noteID, whole[0].metadata.recording.noteID])
    #expect(notes.count == 3)
    #expect(try Data(contentsOf: damaged) == Data("damaged".utf8))
    let other = inbox.audioFile(for: bad[1].metadata.key)
    #expect(try Data(contentsOf: other) == Data(contentsOf: bad[1].file))
  }
}
