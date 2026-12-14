import AVFoundation
import Foundation

/// The stretch of a Recording's audio that replays an Item's Evidence: from
/// a moment before the cited moment to the end of what was being said, kept
/// short enough to listen to on the wrist.
public struct EvidenceReplay: Hashable, Sendable {
  /// How long before the cited moment playback starts, to catch the words
  /// leading into it.
  public static let leadInMilliseconds = 1_000
  /// The least a replay runs past the cited moment, Recording permitting.
  public static let minimumAfterMilliseconds = 5_000
  /// The longest replay.
  public static let maximumMilliseconds = 20_000

  public let startMilliseconds: Int
  public let durationMilliseconds: Int

  public init(startMilliseconds: Int, durationMilliseconds: Int) {
    self.startMilliseconds = startMilliseconds
    self.durationMilliseconds = durationMilliseconds
  }

  /// The replay of `evidence` in a Recording `recordingMilliseconds` long
  /// whose Segments (placed in the original audio) are `segments`; `nil`
  /// when the cited moment is not in the Recording.
  public init?(evidence: Evidence, segments: [Segment], recordingMilliseconds: Int) {
    let moment = evidence.timestampMilliseconds
    guard (0..<recordingMilliseconds).contains(moment) else { return nil }
    let start = max(0, moment - Self.leadInMilliseconds)
    let segmentEnd =
      segments
      .first { evidence.segmentIDs.first == $0.id }
      .map { $0.startMilliseconds + $0.durationMilliseconds } ?? 0
    let end = min(
      max(segmentEnd, moment + Self.minimumAfterMilliseconds),
      start + Self.maximumMilliseconds,
      recordingMilliseconds)
    self.init(startMilliseconds: start, durationMilliseconds: end - start)
  }

  /// Writes this stretch of `audio` to `clip` as AAC in the Chunk format, for
  /// a device that does not hold the Recording.
  public func writeClip(from audio: URL, to clip: URL) throws {
    let source = try AVAudioFile(forReading: audio)
    let format = source.processingFormat
    let rate = format.sampleRate
    let first = AVAudioFramePosition(Double(startMilliseconds) / 1000 * rate)
    let wanted = AVAudioFrameCount(Double(durationMilliseconds) / 1000 * rate)
    guard first < source.length else { throw CocoaError(.fileReadCorruptFile) }
    let frames = min(wanted, AVAudioFrameCount(source.length - first))
    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else {
      throw CocoaError(.fileWriteUnknown)
    }
    source.framePosition = first
    try source.read(into: buffer, frameCount: frames)

    try FileManager.default.createDirectory(
      at: clip.deletingLastPathComponent(), withIntermediateDirectories: true)
    let output = try AVAudioFile(
      forWriting: clip,
      settings: [
        AVFormatIDKey: kAudioFormatMPEG4AAC,
        AVSampleRateKey: rate,
        AVNumberOfChannelsKey: format.channelCount,
        AVEncoderBitRateKey: 32_000,
      ],
      commonFormat: format.commonFormat,
      interleaved: format.isInterleaved)
    try output.write(from: buffer)
  }
}
