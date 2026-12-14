import AVFAudio
import Foundation

/// Encodes one Chunk's samples into an AAC file in the `ChunkFormat`.
final class ChunkFileWriter {
  enum WriteError: Error {
    case bufferUnavailable
  }

  private let file: AVAudioFile

  init(url: URL, format: ChunkFormat) throws {
    file = try AVAudioFile(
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
