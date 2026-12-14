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
}
