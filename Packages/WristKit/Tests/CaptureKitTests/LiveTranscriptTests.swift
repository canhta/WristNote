import CaptureKit
import Foundation
import NoteKit
import TestScratch
import Testing
import WristKitTestSupport

/// The words shown while a Recording is open (ADR-0015), through the
/// `RecordingSession`: a scripted microphone and a scripted transcriber.
@MainActor @Suite(.timeLimit(.minutes(1)))
struct LiveTranscriptTests {
  let source = ScriptedAudioSource()
  let transport = InMemoryTransport()
  let transcriber = ScriptedLiveTranscriber()
  let clock = TestClock()

  private func session() -> RecordingSession {
    let transcriber = transcriber
    return RecordingSession(
      source: source, recordedOn: .iPhone, transport: transport,
      store: ChunkStore(directory: TestScratch.path("Chunks")),
      liveTranscriber: { transcriber }, microphoneAllowed: { true },
      etiquetteSettings: RecordingSessionTests.noticeSeen(), clock: clock)
  }

  private func eventually(_ condition: () -> Bool) async {
    for _ in 0..<2_000 where !condition() { try? await Task.sleep(for: .milliseconds(1)) }
  }

  private func words(of session: RecordingSession) -> [String] {
    session.reading.transcript?.paragraphs.map(\.text) ?? []
  }

  @Test func wordsShowAsTheyAreHeardAndGoWithTheRecording() async {
    let session = session()
    #expect(session.reading == .off)
    await session.start(mode: .memo)
    transcriber.report(.guess("Chào mọi"))
    await eventually { words(of: session) == ["Chào mọi"] }
    transcriber.report(.final("Chào mọi người."))
    transcriber.report(.guess("Mình bắt"))
    await eventually { words(of: session) == ["Chào mọi người. Mình bắt"] }
    #expect(words(of: session) == ["Chào mọi người. Mình bắt"])

    await session.pause()
    #expect(words(of: session) == ["Chào mọi người. Mình bắt"])
    await session.stop()
    #expect(session.reading == .off)
    await eventually { transcriber.ended == 1 }
    #expect(transcriber.ended == 1)
  }

  /// It hears what is recorded and nothing else: not a pause, and what was
  /// said during Undo only when it is kept.
  @Test func onlyRecordedAudioIsHeard() async {
    let session = session()
    await session.start(mode: .memo)
    await source.emit(seconds: 2)
    await session.pause()
    await source.emit(seconds: 3)
    await session.resume()
    await session.stop()
    await source.emit(seconds: 1)
    await eventually { transcriber.samples >= 32_000 }
    #expect(transcriber.samples == 32_000)
    await session.undo()
    await eventually { transcriber.samples >= 48_000 }
    #expect(transcriber.samples == 48_000)
  }

  @Test func aTranscriberThatFailsNeverTouchesTheRecording() async throws {
    let session = session()
    await session.start(mode: .memo)
    transcriber.report(.final("Good morning."))
    transcriber.fail()
    await eventually { if case .failed = session.reading { true } else { false } }
    // What was read stays.
    #expect(words(of: session) == ["Good morning."])
    #expect(session.problem == nil)
    await source.emit(seconds: 31)
    await session.pause()
    await session.stop()
    let final = await transport.finalChunk()
    #expect(!final.metadata.isPartial)
    #expect(transport.sent.map(\.metadata.durationMilliseconds).reduce(0, +) == 31_000)
  }

  @Test func aLanguageBeingDownloadedIsSaid() async {
    let session = session()
    await session.start(mode: .memo)
    transcriber.report(.downloading)
    await eventually { session.reading == .downloading(LiveTranscript()) }
    #expect(session.reading == .downloading(LiveTranscript()))
    transcriber.report(.listening)
    await eventually { session.reading == .following(LiveTranscript()) }
    #expect(session.reading == .following(LiveTranscript()))
  }

  @Test func theOpenRecordingIsKnownUntilItsUndoIsOver() async {
    let session = session()
    #expect(session.openNoteID == nil)
    await session.start(mode: .memo)
    await source.emit(seconds: 1)
    #expect(session.openNoteID != nil)
    await session.pause()
    await session.stop()
    let final = await transport.finalChunk()
    #expect(final.metadata.durationMilliseconds == 0)
    #expect(session.openNoteID == nil)
  }

  @Test func anotherLanguageKeepsWhatWasRead() async {
    let session = session()
    await session.start(mode: .memo)
    transcriber.report(.guess("Good morning"))
    await eventually { words(of: session) == ["Good morning"] }
    session.liveTranscriberChanged()
    #expect(transcriber.openings == 2)
    transcriber.report(.guess("Chào anh"))
    await eventually { words(of: session) == ["Good morning", "Chào anh"] }
    #expect(words(of: session) == ["Good morning", "Chào anh"])
  }

  /// A long Recording is many paragraphs, so no text grows without end.
  @Test func aLongTalkIsSplitIntoParagraphs() {
    var transcript = LiveTranscript()
    for _ in 0..<100 { transcript.hear(" Twenty letters here.", isFinal: true) }
    #expect(transcript.paragraphs.count > 5)
    #expect(transcript.paragraphs.allSatisfy { $0.text.count < 300 })
    #expect(
      transcript.paragraphs.map(\.text).joined(separator: " ")
        == Array(repeating: "Twenty letters here.", count: 100).joined(separator: " "))
  }

  @Test func theBarShowsTheLastWordsWhole() {
    var transcript = LiveTranscript()
    transcript.hear("The design is done.", isFinal: true)
    transcript.hear("Huy", isFinal: false)
    #expect(transcript.lastWords(3) == "…is done. Huy")
    #expect(transcript.lastWords(9) == "The design is done. Huy")
  }
}
