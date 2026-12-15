import Testing

@testable import NoteKit

@Suite struct ModeTests {
  @Test func aRecordingIsAMemoMeetingOrLectureOrLeftToAuto() {
    #expect(Set(Mode.allCases) == [.memo, .meeting, .lecture, .auto])
  }

  @Test func modeRoundTripsThroughItsStoredName() {
    #expect(Mode(rawValue: "meeting") == .meeting)
    #expect(Mode.auto.rawValue == "auto")
  }

  @Test func beforeTheEngineRunsOnlyAShortAutoRecordingIsKnownToBeAMemo() {
    let limit = Mode.autoMemoLimitMilliseconds
    #expect(Mode.meeting.known(durationMilliseconds: 1) == .meeting)
    #expect(Mode.auto.known(durationMilliseconds: limit) == .memo)
    #expect(Mode.auto.known(durationMilliseconds: limit + 1) == nil)
  }

  @Test func afterTheEngineRunsALongAutoRecordingTakesItsClassification() {
    let long = Mode.autoMemoLimitMilliseconds + 1
    #expect(Mode.auto.resolved(durationMilliseconds: long, classification: .lecture) == .lecture)
    #expect(Mode.auto.resolved(durationMilliseconds: long, classification: .memo) == .meeting)
    #expect(Mode.auto.resolved(durationMilliseconds: 1, classification: .lecture) == .memo)
    #expect(Mode.lecture.resolved(durationMilliseconds: 1, classification: .memo) == .lecture)
  }
}
