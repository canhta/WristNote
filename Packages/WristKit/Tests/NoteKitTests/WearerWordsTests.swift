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

  @Test func anUntitledNoteThatIsNotReadyIsCalledByItsStatus() {
    #expect(NoteStatus.processing.title(for: "") == "Processing")
    #expect(NoteStatus.queued.title(for: "") == "Waiting to process")
  }

  @Test func anUntitledReadyNoteIsUntitledAndATitleAlwaysWins() {
    #expect(NoteStatus.ready.title(for: "") == "Untitled Note")
    #expect(NoteStatus.failed.title(for: "Budget review") == "Budget review")
  }
}
