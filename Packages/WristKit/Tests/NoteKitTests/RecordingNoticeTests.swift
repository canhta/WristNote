import Foundation
import Testing

@testable import NoteKit

@Suite struct RecordingNoticeTests {
  func defaults() throws -> UserDefaults {
    try #require(UserDefaults(suiteName: "RecordingNoticeTests-\(UUID())"))
  }

  @Test func onlyAMeetingGivesAStartNotice() {
    #expect(Mode.allCases.filter(\.givesStartNotice) == [.meeting])
  }

  @Test func theStartSoundIsOnUntilTheWearerTurnsItOff() throws {
    let defaults = try defaults()
    #expect(RecordingNotice.playsStartSound(in: defaults))

    RecordingNotice.setPlaysStartSound(false, in: defaults)
    #expect(!RecordingNotice.playsStartSound(in: defaults))

    RecordingNotice.setPlaysStartSound(true, in: defaults)
    #expect(RecordingNotice.playsStartSound(in: defaults))
  }

  @Test func theEtiquetteSheetIsDueUntilTheWearerAcknowledgesIt() throws {
    let defaults = try defaults()
    #expect(RecordingNotice.explainsEtiquette(during: .meeting, in: defaults))

    RecordingNotice.acknowledgeEtiquette(in: defaults)

    for mode in Mode.allCases {
      #expect(!RecordingNotice.explainsEtiquette(during: mode, in: defaults))
    }
  }

  @Test func aMemoIsTheWearerAloneSoItNeverNeedsTheSheet() throws {
    #expect(!RecordingNotice.explainsEtiquette(during: .memo, in: try defaults()))
  }

  @Test func theSheetIsDueForEveryModeWhereOthersMayBeRecorded() throws {
    let defaults = try defaults()
    #expect(RecordingNotice.explainsEtiquette(during: .auto, in: defaults))
    #expect(RecordingNotice.explainsEtiquette(during: .lecture, in: defaults))
  }

  @Test func whatTheWearerSawSurvivesALaterRead() throws {
    let name = "RecordingNoticeTests-\(UUID())"
    let first = try #require(UserDefaults(suiteName: name))
    RecordingNotice.acknowledgeEtiquette(in: first)
    RecordingNotice.setPlaysStartSound(false, in: first)

    let second = try #require(UserDefaults(suiteName: name))
    #expect(!RecordingNotice.explainsEtiquette(during: .meeting, in: second))
    #expect(!RecordingNotice.playsStartSound(in: second))
  }
}
