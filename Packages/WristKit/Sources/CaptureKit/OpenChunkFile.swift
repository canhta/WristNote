import AVFAudio
import Foundation

/// The audio of the Chunk being recorded, as 16-bit PCM in a CAF file.
///
/// Each write reaches the file, and a CAF file of PCM stays readable up to
/// its last write when the app is killed, where an AAC file is unreadable
/// until it is closed (ADR-0007). `ChunkEncoding` turns it into the Chunk's
/// AAC file once it is closed, or after a relaunch.
final class OpenChunkFile {
  enum WriteError: Error {
    case bufferUnavailable
  }

  private let file: AVAudioFile

  init(url: URL, format: ChunkFormat) throws {
    file = try AVAudioFile(
      forWriting: url,
      settings: [
        AVFormatIDKey: kAudioFormatLinearPCM,
        AVSampleRateKey: format.sampleRate,
        AVNumberOfChannelsKey: format.channelCount,
        AVLinearPCMBitDepthKey: 16,
        AVLinearPCMIsFloatKey: false,
        AVLinearPCMIsBigEndianKey: false,
      ],
      commonFormat: .pcmFormatFloat32,
      interleaved: false
    )
  }

  func write(_ samples: ArraySlice<Float>) throws {
    guard
      let buffer = AVAudioPCMBuffer(
        pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(samples.count)),
      let channel = buffer.floatChannelData?[0]
    else { throw WriteError.bufferUnavailable }
    buffer.frameLength = AVAudioFrameCount(samples.count)
    for (offset, sample) in samples.enumerated() {
      channel[offset] = sample
    }
    try file.write(from: buffer)
  }

  func close() {
    file.close()
  }
}

/// Encodes a Chunk's audio into the AAC file that travels to the iPhone:
/// AAC in the `ChunkFormat`.
enum ChunkEncoding {
  enum EncodeError: Error {
    case bufferUnavailable
  }

  /// Encodes the PCM file at `pcm` into a new AAC file at `aac`, replacing any
  /// file already there, and returns the number of frames encoded.
  static func encode(_ pcm: URL, to aac: URL, format: ChunkFormat) throws -> Int {
    let source = try AVAudioFile(forReading: pcm)
    let destination = try makeAACFile(at: aac, format: format)
    defer { destination.close() }
    guard
      let buffer = AVAudioPCMBuffer(
        pcmFormat: source.processingFormat, frameCapacity: blockFrames)
    else { throw EncodeError.bufferUnavailable }
    var encoded = 0
    while source.framePosition < source.length {
      try source.read(into: buffer, frameCount: blockFrames)
      guard buffer.frameLength > 0 else { break }
      try destination.write(from: buffer)
      encoded += Int(buffer.frameLength)
    }
    return encoded
  }

  /// Writes an AAC file with no audio, for a final Chunk that only carries flags.
  static func writeEmpty(to aac: URL, format: ChunkFormat) throws {
    try makeAACFile(at: aac, format: format).close()
  }

  private static let blockFrames: AVAudioFrameCount = 16_384

  private static func makeAACFile(at url: URL, format: ChunkFormat) throws -> AVAudioFile {
    if FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
      try FileManager.default.removeItem(at: url)
    }
    return try AVAudioFile(
      forWriting: url,
      settings: [
        AVFormatIDKey: kAudioFormatMPEG4AAC,
        AVSampleRateKey: format.sampleRate,
        AVNumberOfChannelsKey: format.channelCount,
        AVEncoderBitRateKey: format.bitRate,
      ],
      commonFormat: .pcmFormatFloat32,
      interleaved: false
    )
  }
}
