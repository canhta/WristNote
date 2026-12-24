import AVFoundation
import EngineKit
import Foundation
import Testing

@testable import PipelineKit

/// Speech detection, Segment boundaries, silence removal and the offset map,
/// on generated audio: a loud tone stands for speech, faint noise for silence.
@Suite struct SegmenterTests {
  let directory: URL

  init() throws {
    directory = try Fixture.directory()
  }

  /// Writes `milliseconds` of audio, speech wherever one of `speech` holds.
  func recording(milliseconds: Int, speech: [Range<Int>]) throws -> URL {
    let url = directory.appending(path: "recording-\(UUID().uuidString).m4a")
    try Fixture.writeSpeech(to: url, milliseconds: milliseconds) { ms in
      speech.contains { $0.contains(ms) }
    }
    return url
  }

  func segment(_ audio: URL) throws -> SegmentedAudio {
    try Segmenter().segment(audio, into: directory.appending(path: "segments-\(UUID())"))
  }

  /// Where each Segment starts and ends in the original audio.
  func originalRanges(_ segmented: SegmentedAudio) -> [Range<Int>] {
    segmented.segments.map { segment in
      let start = segmented.offsetMap.originalMilliseconds(segment.startMilliseconds)
      return start..<(start + segment.durationMilliseconds)
    }
  }

  @Test func aLongStretchOfSpeechIsCutAtASilence() throws {
    let silences = [25_000..<25_400, 45_000..<45_400, 70_000..<70_400]
    let audio = try recording(
      milliseconds: 90_000,
      speech: [0..<25_000, 25_400..<45_000, 45_400..<70_000, 70_400..<90_000]
    )

    let ranges = originalRanges(try segment(audio))

    #expect(ranges.count == 2)
    for boundary in ranges.dropLast().map(\.upperBound) {
      #expect(silences.contains { $0.contains(boundary) }, "boundary \(boundary) ms")
    }
    #expect(ranges.first?.lowerBound == 0)
    #expect(abs((ranges.last?.upperBound ?? 0) - 90_000) <= 40)
  }

  @Test func noSegmentIsLongerThanTheMaximumEvenWithoutSilence() throws {
    let audio = try recording(milliseconds: 150_000, speech: [0..<150_000])

    let segmented = try segment(audio)

    #expect(segmented.segments.count == 3)
    #expect(segmented.segments.allSatisfy { $0.durationMilliseconds <= 60_000 })
    let total = segmented.segments.map(\.durationMilliseconds).reduce(0, +)
    #expect(abs(total - 150_000) <= 40)
  }

  @Test func silencesLongerThanTwoSecondsAreRemovedAndShorterOnesKept() throws {
    // 3 s of leading silence, a 6 s pause and a 1.5 s pause.
    let audio = try recording(
      milliseconds: 23_000,
      speech: [3_000..<8_000, 14_000..<19_000, 20_500..<23_000]
    )

    let segmented = try segment(audio)
    let ranges = originalRanges(segmented)

    let padding = Segmenter().paddingMilliseconds
    #expect(ranges.count == 2)
    #expect(abs(ranges[0].lowerBound - (3_000 - padding)) <= 40)
    #expect(abs(ranges[0].upperBound - (8_000 + padding)) <= 40)
    #expect(abs(ranges[1].lowerBound - (14_000 - padding)) <= 40)
    #expect(abs(ranges[1].upperBound - 23_000) <= 40)
    // What the Engine hears: 23 s less the removed silence.
    let total = segmented.segments.map(\.durationMilliseconds).reduce(0, +)
    let removed = (3_000 - padding) + (6_000 - 2 * padding)
    #expect(abs(total - (23_000 - removed)) <= 40)
    // Segments sit back to back on the Engine's timeline.
    #expect(
      segmented.segments.map(\.startMilliseconds) == [
        0, segmented.segments[0].durationMilliseconds,
      ])
  }

  @Test func theOffsetMapTakesEveryMomentTheEngineHearsBackToTheOriginalAudio() throws {
    let onsets = [3_170, 9_330, 11_410, 20_050]
    let audio = try recording(
      milliseconds: 24_000,
      speech: [3_170..<4_170, 9_330..<10_410, 11_410..<12_000, 20_050..<21_050]
    )

    let segmented = try segment(audio)

    // Find each burst in the Segment audio the Engine is given, then map
    // its time on the Engine's timeline back to the original audio.
    var mapped: [Int] = []
    for segment in segmented.segments {
      for onset in try Self.onsets(in: segment.audio) {
        mapped.append(segmented.offsetMap.originalMilliseconds(segment.startMilliseconds + onset))
      }
    }
    #expect(mapped.count == onsets.count)
    for (original, roundTripped) in zip(onsets, mapped) {
      #expect(abs(original - roundTripped) <= 50, "\(original) ms came back as \(roundTripped) ms")
    }
  }

  @Test func aRecordingWithNoSpeechDetectedStillGoesToTheEngineWhole() throws {
    let audio = try recording(milliseconds: 10_000, speech: [])

    let segmented = try segment(audio)

    #expect(segmented.segments.count == 1)
    #expect(segmented.segments.first?.startMilliseconds == 0)
    #expect(abs((segmented.segments.first?.durationMilliseconds ?? 0) - 10_000) <= 40)
  }

  @Test func eachSegmentHoldsItsPartOfTheTurnsFromItsOwnStart() throws {
    let audio = try recording(milliseconds: 20_000, speech: [0..<5_000, 14_000..<20_000])
    let segmented = try Segmenter().segment(
      audio,
      turns: [
        SpeakerTurn(startMilliseconds: 0, endMilliseconds: 4_000, speaker: 0),
        SpeakerTurn(startMilliseconds: 4_000, endMilliseconds: 16_000, speaker: 1),
        SpeakerTurn(startMilliseconds: 16_000, endMilliseconds: 18_000, speaker: 0),
      ], into: directory.appending(path: "segments-\(UUID())"))
    let ranges = originalRanges(segmented)
    try #require(ranges.count == 2)
    #expect(segmented.segments[0].turns.map(\.speaker) == [0, 1])
    #expect(segmented.segments[1].turns.map(\.speaker) == [1, 0])
    #expect(segmented.segments[1].turns.first?.startMilliseconds == 0)
    #expect(
      segmented.segments[1].turns.last?.endMilliseconds == 18_000 - ranges[1].lowerBound)
  }

  @Test func eachSegmentIsItsOwnAudioFileOfItsLength() throws {
    let audio = try recording(milliseconds: 150_000, speech: [0..<150_000])

    for segment in try segment(audio).segments {
      let file = try AVAudioFile(forReading: segment.audio)
      let milliseconds = Int(Double(file.length) / file.processingFormat.sampleRate * 1000)
      #expect(abs(milliseconds - segment.durationMilliseconds) <= 40)
      #expect(segment.audio.lastPathComponent == "\(segment.id).m4a")
    }
  }

  /// Segmenting the same Recording again gives the same Segment files byte
  /// for byte, so an Engine request after a relaunch matches the one before
  /// and a reply kept from it can be reused (#49).
  @Test func segmentingTheSameRecordingAgainGivesTheSameSegmentAudio() async throws {
    let audio = try recording(milliseconds: 20_000, speech: [1_000..<8_000, 12_000..<19_000])

    let first = try segment(audio).segments.map { try Data(contentsOf: $0.audio) }
    // Later, as after a relaunch: a file header that held the time would differ.
    try await Task.sleep(for: .seconds(2))
    let second = try segment(audio).segments.map { try Data(contentsOf: $0.audio) }

    #expect(!first.isEmpty)
    #expect(first == second)
  }

  /// The starts of loud bursts in `audio`, in milliseconds from its start,
  /// measured over 10 ms windows.
  static func onsets(in audio: URL) throws -> [Int] {
    let file = try AVAudioFile(forReading: audio)
    let capacity = AVAudioFrameCount(file.length)
    guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: capacity),
      let samples = buffer.floatChannelData?[0]
    else { return [] }
    try file.read(into: buffer)
    let window = Int(file.processingFormat.sampleRate) / 100
    var onsets: [Int] = []
    var loud = false
    var start = 0
    while start + window <= Int(buffer.frameLength) {
      var energy: Float = 0
      for frame in start..<(start + window) { energy += samples[frame] * samples[frame] }
      let isLoud = (energy / Float(window)).squareRoot() > 0.05
      if isLoud && !loud { onsets.append(start * 1000 / Int(file.processingFormat.sampleRate)) }
      loud = isLoud
      start += window
    }
    return onsets
  }
}
