import Foundation
import Testing

@testable import NoteKit

/// The words the Wearer reads for a Mode and a status are the same on the
/// iPhone, the Watch and the Controls.
@Suite struct WearerWordsTests {
  @Test func aModeIsCalledMemoMeetingOrLectureAndAutoHasNoName() {
    #expect(Mode.memo.wearerName == "Memo")
    #expect(Mode.meeting.wearerName == "Meeting")
    #expect(Mode.lecture.wearerName == "Lecture")
    #expect(Mode.auto.wearerName == nil)
  }

  @Test func aNoteWaitingForItsEngineSaysItIsWaitingToProcess() {
    #expect(NoteStatus.queued.wearerLabel == "Waiting to process")
    #expect(NoteStatus.failed.wearerLabel == "Failed")
  }

  static let eightOhFive = Date(timeIntervalSince1970: 1_800_000_000)
  static var time: String { eightOhFive.formatted(date: .omitted, time: .shortened) }

  @Test func anUntitledNoteThatIsNotReadyIsCalledByItsModeAndTime() {
    #expect(
      NoteStatus.processing.title(for: "", mode: .memo, recordedAt: Self.eightOhFive)
        == "Memo · \(Self.time)")
    #expect(
      NoteStatus.queued.title(for: "", mode: .meeting, recordedAt: Self.eightOhFive)
        == "Meeting · \(Self.time)")
  }

  @Test func aRecordingWhoseModeIsNotKnownYetIsCalledARecording() {
    #expect(
      NoteStatus.syncing.title(for: "", mode: .auto, recordedAt: Self.eightOhFive)
        == "Recording · \(Self.time)")
  }

  @Test func anUntitledReadyNoteIsUntitledAndATitleAlwaysWins() {
    #expect(
      NoteStatus.ready.title(for: "", mode: .memo, recordedAt: Self.eightOhFive) == "Untitled Note")
    #expect(
      NoteStatus.failed.title(for: "Budget review", mode: .memo, recordedAt: Self.eightOhFive)
        == "Budget review")
  }
}
