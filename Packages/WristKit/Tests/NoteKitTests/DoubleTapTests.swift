import Foundation
import Testing

@testable import NoteKit

@Suite struct DoubleTapTests {
  static let activities: [RecordingActivity] = [
    .ready, .recording, .undoing, .paused, .interrupted,
  ]

  @Test func theStandardChoicesMarkAddToRemindersAndTurnThePage() {
    let standard = DoubleTapSettings.standard

    #expect(standard.recording == .mark)
    #expect(standard.noteReady == .deliver(.reminders))
    #expect(standard.noteDetail == .nextPage)
  }

  @Test func aWearerWhoChoseNothingGetsTheStandardChoices() throws {
    let defaults = try #require(UserDefaults(suiteName: "DoubleTapTests-\(UUID())"))
    #expect(DoubleTapSettings.stored(in: defaults) == .standard)
  }

  @Test func everyChoiceSurvivesInTheDefaults() throws {
    let defaults = try #require(UserDefaults(suiteName: "DoubleTapTests-\(UUID())"))
    for recording in RecordingDoubleTap.allCases {
      for noteReady in [NoteReadyDoubleTap.deliver(.reminders), .off] {
        for noteDetail in NoteDoubleTap.allCases {
          let settings = DoubleTapSettings(
            recording: recording, noteReady: noteReady, noteDetail: noteDetail)
          settings.store(in: defaults)
          #expect(DoubleTapSettings.stored(in: defaults) == settings)
        }
      }
    }
  }

  @Test func markPressesMarkWhileRecordingAndNothingElse() {
    #expect(RecordingDoubleTap.mark.control(during: .recording) == .mark)
    for activity in Self.activities where activity != .recording {
      #expect(RecordingDoubleTap.mark.control(during: activity) == nil)
    }
  }

  @Test func pauseResumePausesWhileRecordingAndResumesAfterABreak() {
    #expect(RecordingDoubleTap.pauseResume.control(during: .recording) == .pause)
    #expect(RecordingDoubleTap.pauseResume.control(during: .paused) == .resume)
    #expect(RecordingDoubleTap.pauseResume.control(during: .interrupted) == .resume)
    #expect(RecordingDoubleTap.pauseResume.control(during: .ready) == nil)
    #expect(RecordingDoubleTap.pauseResume.control(during: .undoing) == nil)
  }

  @Test func stopPressesStopOnlyWhereItOpensTheUndo() {
    #expect(RecordingDoubleTap.stop.control(during: .recording) == .stop)
    for activity in Self.activities where activity != .recording {
      #expect(RecordingDoubleTap.stop.control(during: activity) == nil)
    }
  }

  @Test func offPressesNothingAnywhere() {
    for activity in Self.activities {
      #expect(RecordingDoubleTap.off.control(during: activity) == nil)
    }
  }

  @Test func doubleTapScrollsTheHomeScreenOnlyWhereNothingElseIsAtStake() {
    for choice in RecordingDoubleTap.allCases {
      #expect(choice.scrollsHome(during: .ready))
      #expect(!choice.scrollsHome(during: .undoing))
    }
    #expect(RecordingDoubleTap.mark.scrollsHome(during: .recording))
    #expect(!RecordingDoubleTap.off.scrollsHome(during: .recording))
    #expect(!RecordingDoubleTap.mark.scrollsHome(during: .paused))
    #expect(RecordingDoubleTap.pauseResume.scrollsHome(during: .paused))
  }

  @Test func aRecordingIsOpenWhileRecordingPausedOrInterruptedOnly() {
    for activity in Self.activities {
      #expect(
        activity.isRecordingOpen == [.recording, .paused, .interrupted].contains(activity))
    }
  }

  @Test func noChoicePressesAnythingWhileTheUndoWindowIsOpen() {
    for choice in RecordingDoubleTap.allCases {
      #expect(choice.control(during: .undoing) == nil)
    }
  }
}
