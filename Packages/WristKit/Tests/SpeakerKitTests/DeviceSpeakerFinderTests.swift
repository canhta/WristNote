#if canImport(FluidAudio)
  import Foundation
  import PipelineKit
  import Testing

  @testable import SpeakerKit

  /// The models in the app, on the synthetic dev fixtures.
  @Suite(.serialized) struct DeviceSpeakerFinderTests {
    private static func voices(in fixture: String) async throws -> Set<Int> {
      let root = (0..<5).reduce(URL(filePath: #filePath)) { url, _ in
        url.deletingLastPathComponent()
      }
      let audio = root.appending(path: "Eval/Fixtures/dev/\(fixture)/audio.m4a")
      return Set(try await DeviceSpeakerFinder().turns(in: audio).map(\.speaker))
    }

    @Test func eachPersonInAMeetingHasAVoice() async throws {
      #expect(try await Self.voices(in: "meeting-vi-weekly-standup").count == 3)
    }

    @Test func aMemoHasNoTurns() async throws {
      #expect(try await Self.voices(in: "memo-deck-for-lan").isEmpty)
    }
  }

  @Suite struct VoiceGroupsTests {
    private static func turn(_ seconds: Int, voice: Int, _ print: [Float]) -> VoicedTurn {
      VoicedTurn(
        startMilliseconds: 0, endMilliseconds: seconds * 1000, voice: voice, print: print)
    }

    @Test func twoPeopleJoinedInOneVoiceAreSplit() {
      let voices = VoiceGroups.voices(of: [
        Self.turn(4, voice: 0, [1, 0]), Self.turn(4, voice: 0, [0, 1]),
        Self.turn(1, voice: 0, [0.9, 0.3]), Self.turn(1, voice: 0, [0.2, 0.9]),
      ])
      #expect(voices[0] != voices[1])
      #expect(voices[2] == voices[0])
      #expect(voices[3] == voices[1])
    }

    @Test func onePersonSplitInTwoIsJoined() {
      let voices = VoiceGroups.voices(of: [
        Self.turn(4, voice: 0, [1, 0.1]), Self.turn(4, voice: 1, [1, 0.3]),
      ])
      #expect(Set(voices).count == 1)
    }

    @Test func aShortNoiseIsNotAPerson() {
      let voices = VoiceGroups.voices(of: [
        Self.turn(8, voice: 0, [1, 0]), Self.turn(2, voice: 0, [0, 1]),
      ])
      #expect(Set(voices).count == 1)
    }
  }
#endif
