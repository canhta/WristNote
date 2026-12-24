import AVFoundation
import EngineKit
import Foundation

/// Splits a Recording's audio into Segments for an Engine: speech detection
/// finds the silences, silences longer than `longSilenceMilliseconds` are left
/// out of what the Engine hears, and long stretches of speech are cut at
/// pauses so no Segment is longer than `maxSegmentMilliseconds`.
///
/// Speech detection is by loudness over 20 ms frames. It errs towards speech:
/// audio it is unsure of goes to the Engine, and a Recording with no speech
/// found goes whole.
public struct Segmenter: Hashable, Sendable {
  public var maxSegmentMilliseconds = 60_000
  /// Silences longer than this are removed.
  public var longSilenceMilliseconds = 2_000
  /// Silence kept on each side of speech where a long silence is removed, so
  /// the first and last words are not clipped.
  public var paddingMilliseconds = 300
  /// The shortest pause a long stretch of speech may be cut at.
  public var shortestCutMilliseconds = 200
  /// Frames quieter than this (RMS, dB below full scale) count as silence.
  public var silenceDecibels: Float = -50

  static let frameMilliseconds = 20

  public init() {}

  /// Writes each Segment of `audio` to `folder` as `<id>.m4a` and returns the
  /// Segments on the Engine's timeline with the map back to `audio`, each with
  /// its part of `turns`.
  public func segment(
    _ audio: URL, turns: [SpeakerTurn] = [], into folder: URL
  ) throws -> SegmentedAudio {
    let source = try AVAudioFile(forReading: audio)
    let sampleRate = source.processingFormat.sampleRate
    let samplesPerFrame = AVAudioFramePosition(
      (sampleRate * Double(Self.frameMilliseconds) / 1000).rounded())
    guard samplesPerFrame > 0 else { throw ReadError.unreadableAudio }

    let voiced = try voicedFrames(of: source, samplesPerFrame: samplesPerFrame)
    let pieces = self.pieces(voiced: voiced)

    let fileManager = FileManager.default
    if fileManager.fileExists(atPath: folder.path(percentEncoded: false)) {
      try fileManager.removeItem(at: folder)
    }
    try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)

    func milliseconds(_ samples: AVAudioFramePosition) -> Int {
      Int((Double(samples) * 1000 / sampleRate).rounded())
    }
    var segments: [SegmentAudio] = []
    var spans: [OffsetMap.Span] = []
    var engineSamples: AVAudioFramePosition = 0
    for piece in pieces {
      let start = AVAudioFramePosition(piece.lowerBound) * samplesPerFrame
      let end = min(AVAudioFramePosition(piece.upperBound) * samplesPerFrame, source.length)
      guard end > start else { continue }
      let url = folder.appending(path: "\(segments.count).m4a")
      try Self.copy(source, from: start, to: end, into: url)
      let engineStart = milliseconds(engineSamples)
      engineSamples += end - start
      segments.append(
        SegmentAudio(
          id: segments.count,
          audio: url,
          startMilliseconds: engineStart,
          durationMilliseconds: milliseconds(engineSamples) - engineStart,
          turns: Self.turns(turns, from: milliseconds(start), to: milliseconds(end))
        ))
      spans.append(OffsetMap.Span(engineStart: engineStart, originalStart: milliseconds(start)))
    }
    return SegmentedAudio(segments: segments, offsetMap: OffsetMap(spans: spans))
  }

  /// The turns heard between two moments, in milliseconds from the first.
  private static func turns(_ turns: [SpeakerTurn], from start: Int, to end: Int) -> [SpeakerTurn] {
    turns.compactMap { turn in
      let from = max(turn.startMilliseconds, start) - start
      let to = min(turn.endMilliseconds, end) - start
      return from < to
        ? SpeakerTurn(startMilliseconds: from, endMilliseconds: to, speaker: turn.speaker) : nil
    }
  }

  enum ReadError: Error {
    case unreadableAudio
  }

  // MARK: - Speech detection

  /// Whether each 20 ms frame of `file` is loud enough to be speech.
  private func voicedFrames(
    of file: AVAudioFile,
    samplesPerFrame: AVAudioFramePosition
  ) throws -> [Bool] {
    let blockSamples = AVAudioFrameCount(samplesPerFrame * 500)
    guard
      let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: blockSamples)
    else { throw ReadError.unreadableAudio }
    let threshold = pow(10, silenceDecibels / 20)
    var voiced: [Bool] = []
    file.framePosition = 0
    while file.framePosition < file.length {
      try file.read(into: buffer, frameCount: blockSamples)
      guard let samples = buffer.floatChannelData?[0] else { throw ReadError.unreadableAudio }
      let count = Int(buffer.frameLength)
      if count == 0 { break }
      var frameStart = 0
      while frameStart < count {
        let frameEnd = min(frameStart + Int(samplesPerFrame), count)
        var energy: Float = 0
        for index in frameStart..<frameEnd { energy += samples[index] * samples[index] }
        voiced.append((energy / Float(frameEnd - frameStart)).squareRoot() > threshold)
        frameStart = frameEnd
      }
    }
    return voiced
  }

  // MARK: - Segment boundaries

  /// The frame ranges that become Segments, in order.
  func pieces(voiced: [Bool]) -> [Range<Int>] {
    let frameCount = voiced.count
    guard frameCount > 0 else { return [] }
    let silences = silentRuns(voiced)
    guard voiced.contains(true) else { return split(0..<frameCount, silences: []) }

    let longest = longSilenceMilliseconds / Self.frameMilliseconds
    let padding = paddingMilliseconds / Self.frameMilliseconds
    var kept: [Range<Int>] = []
    var start = 0
    for silence in silences where silence.count > longest {
      let removedStart = silence.lowerBound == 0 ? 0 : silence.lowerBound + padding
      let removedEnd = silence.upperBound == frameCount ? frameCount : silence.upperBound - padding
      if removedStart > start { kept.append(start..<removedStart) }
      start = removedEnd
    }
    if start < frameCount { kept.append(start..<frameCount) }
    return kept.flatMap { split($0, silences: silences) }
  }

  /// `span` cut into pieces of at most `maxSegmentMilliseconds`, each cut in
  /// the middle of a pause: preferably the longest pause in the second half
  /// of the allowed length, else the longest pause in it, else at the limit.
  private func split(_ span: Range<Int>, silences: [Range<Int>]) -> [Range<Int>] {
    let longestPiece = maxSegmentMilliseconds / Self.frameMilliseconds
    let shortestCut = shortestCutMilliseconds / Self.frameMilliseconds
    let pauses = silences.filter { $0.count >= shortestCut }
    var pieces: [Range<Int>] = []
    var start = span.lowerBound
    while span.upperBound - start > longestPiece {
      let limit = start + longestPiece
      let candidates = pauses.filter {
        let middle = ($0.lowerBound + $0.upperBound) / 2
        return middle > start && middle < limit
      }
      let secondHalf = candidates.filter {
        ($0.lowerBound + $0.upperBound) / 2 >= start + longestPiece / 2
      }
      let pause =
        secondHalf.max { $0.count < $1.count } ?? candidates.max { $0.count < $1.count }
      let cut = pause.map { ($0.lowerBound + $0.upperBound) / 2 } ?? limit
      pieces.append(start..<cut)
      start = cut
    }
    pieces.append(start..<span.upperBound)
    return pieces
  }

  /// The runs of consecutive silent frames.
  private func silentRuns(_ voiced: [Bool]) -> [Range<Int>] {
    var runs: [Range<Int>] = []
    var runStart: Int?
    for (index, isVoiced) in voiced.enumerated() {
      if isVoiced, let start = runStart {
        runs.append(start..<index)
        runStart = nil
      } else if !isVoiced, runStart == nil {
        runStart = index
      }
    }
    if let start = runStart { runs.append(start..<voiced.count) }
    return runs
  }

  // MARK: - Writing

  /// Copies samples `start..<end` of `source` into a new file at `url` in
  /// the source's format, with no creation time in it, so the same samples
  /// always give the same bytes. The file is closed when this returns.
  static func copy(
    _ source: AVAudioFile,
    from start: AVAudioFramePosition,
    to end: AVAudioFramePosition,
    into url: URL
  ) throws {
    try writeSamples(of: source, from: start, to: end, into: url)
    try MediaTimes.clear(in: url)
  }

  private static func writeSamples(
    of source: AVAudioFile,
    from start: AVAudioFramePosition,
    to end: AVAudioFramePosition,
    into url: URL
  ) throws {
    let output = try AVAudioFile(
      forWriting: url,
      settings: source.fileFormat.settings,
      commonFormat: source.processingFormat.commonFormat,
      interleaved: source.processingFormat.isInterleaved
    )
    let blockSamples = AVAudioFrameCount(min(end - start, 160_000))
    guard
      let buffer = AVAudioPCMBuffer(pcmFormat: source.processingFormat, frameCapacity: blockSamples)
    else { throw ReadError.unreadableAudio }
    source.framePosition = start
    while source.framePosition < end {
      let wanted = AVAudioFrameCount(
        min(end - source.framePosition, AVAudioFramePosition(blockSamples)))
      try source.read(into: buffer, frameCount: wanted)
      if buffer.frameLength == 0 { break }
      try output.write(from: buffer)
    }
  }
}

/// A Recording's Segments as an Engine receives them, and the map from the
/// Engine's timeline back to the Recording audio.
public struct SegmentedAudio: Hashable, Sendable {
  public let segments: [SegmentAudio]
  public let offsetMap: OffsetMap
}

/// Converts a time on the Engine's timeline (the Recording with its long
/// silences removed) to the same moment in the original Recording audio.
public struct OffsetMap: Hashable, Sendable {
  /// A stretch of audio that is contiguous on both timelines.
  struct Span: Hashable, Sendable {
    let engineStart: Int
    let originalStart: Int
  }

  /// In order of `engineStart`.
  let spans: [Span]

  public func originalMilliseconds(_ engineMilliseconds: Int) -> Int {
    guard let span = spans.last(where: { $0.engineStart <= engineMilliseconds }) ?? spans.first
    else { return engineMilliseconds }
    return span.originalStart + engineMilliseconds - span.engineStart
  }
}
