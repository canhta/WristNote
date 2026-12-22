import Foundation
import Testing

@testable import NoteKit

/// The words the Wearer reads for a Mode and a status are the same on the
/// iPhone, the Watch and the Controls, in English and in Vietnamese.
@Suite struct WearerWordsTests {
  static let english = Locale(identifier: "en")
  static let vietnamese = Locale(identifier: "vi")

  @Test func aModeIsCalledMemoMeetingOrLectureAndAutoHasNoName() {
    #expect(Mode.memo.wearerName(in: Self.english) == "Memo")
    #expect(Mode.meeting.wearerName(in: Self.english) == "Meeting")
    #expect(Mode.lecture.wearerName(in: Self.english) == "Lecture")
    #expect(Mode.auto.wearerName(in: Self.english) == nil)
  }

  @Test func theModesAreGhiNhanhCuocHopAndBaiGiangInVietnamese() {
    #expect(Mode.memo.wearerName(in: Self.vietnamese) == "Ghi nhanh")
    #expect(Mode.meeting.wearerName(in: Self.vietnamese) == "Cuộc họp")
    #expect(Mode.lecture.wearerName(in: Self.vietnamese) == "Bài giảng")
    #expect(Mode.auto.wearerName(in: Self.vietnamese) == nil)
  }

  @Test func aNoteWaitingForItsEngineSaysItIsWaitingToProcess() {
    #expect(NoteStatus.queued.wearerLabel(in: Self.english) == "Waiting to process")
    #expect(NoteStatus.failed.wearerLabel(in: Self.english) == "Failed")
    #expect(NoteStatus.queued.wearerLabel(in: Self.vietnamese) == "Chờ xử lý")
  }

  @Test func everyStatusHasADifferentWordInBothLanguages() {
    for locale in [Self.english, Self.vietnamese] {
      let words = NoteStatus.allCases.map { $0.wearerLabel(in: locale) }
      #expect(Set(words).count == NoteStatus.allCases.count, "\(locale.identifier)")
    }
    #expect(
      NoteStatus.allCases.map { $0.wearerLabel(in: Self.english) }
        != NoteStatus.allCases.map { $0.wearerLabel(in: Self.vietnamese) })
  }

  static let eightOhFive = Date(timeIntervalSince1970: 1_800_000_000)
  static func time(_ locale: Locale) -> String {
    eightOhFive.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale))
  }

  @Test func anUntitledNoteThatIsNotReadyIsCalledByItsModeAndTime() {
    let time = Self.time(Self.english)
    #expect(
      NoteStatus.processing.title(
        for: "", mode: .memo, recordedAt: Self.eightOhFive, in: Self.english) == "Memo · \(time)")
    #expect(
      NoteStatus.queued.title(
        for: "", mode: .meeting, recordedAt: Self.eightOhFive, in: Self.english)
        == "Meeting · \(time)")
    #expect(
      NoteStatus.processing.title(
        for: "", mode: .memo, recordedAt: Self.eightOhFive, in: Self.vietnamese)
        == "Ghi nhanh · \(Self.time(Self.vietnamese))")
  }

  @Test func aRecordingWhoseModeIsNotKnownYetIsCalledARecording() {
    #expect(
      NoteStatus.syncing.title(
        for: "", mode: .auto, recordedAt: Self.eightOhFive, in: Self.english)
        == "Recording · \(Self.time(Self.english))")
    #expect(
      NoteStatus.syncing.title(
        for: "", mode: .auto, recordedAt: Self.eightOhFive, in: Self.vietnamese)
        == "Bản ghi âm · \(Self.time(Self.vietnamese))")
  }

  @Test func anUntitledReadyNoteIsUntitledAndATitleAlwaysWins() {
    #expect(
      NoteStatus.ready.title(for: "", mode: .memo, recordedAt: Self.eightOhFive, in: Self.english)
        == "Untitled Note")
    #expect(
      NoteStatus.ready.title(
        for: "", mode: .memo, recordedAt: Self.eightOhFive, in: Self.vietnamese)
        == "Ghi chú chưa có tiêu đề")
    #expect(
      NoteStatus.failed.title(
        for: "Budget review", mode: .memo, recordedAt: Self.eightOhFive, in: Self.vietnamese)
        == "Budget review")
  }

  @Test func everyKindOfItemHasAHeadingInReadingOrder() {
    #expect(
      ItemKind.allCases.map { $0.heading(in: Self.english) } == [
        "Commitments", "Asks", "Follow-ups", "Decisions", "Key Points", "Terms",
        "Review Questions", "Tasks", "Open Questions",
      ])
    #expect(
      ItemKind.allCases.map { $0.heading(in: Self.vietnamese) } == [
        "Cam kết", "Yêu cầu", "Chờ phản hồi", "Quyết định", "Ý chính", "Thuật ngữ",
        "Câu hỏi ôn tập", "Việc cần làm", "Câu hỏi bỏ ngỏ",
      ])
  }

  @Test func theFallbackAnswerIsInTheLanguageAsked() {
    #expect(Answer.notInTranscriptText(in: Self.english) == "That isn’t in this Note.")
    #expect(Answer.notInTranscriptText(in: Self.vietnamese) == "Điều này không có trong ghi chú.")
  }
}
