import AVFAudio
import CaptureKit
import Foundation
import Testing

@Suite struct StartChimeTests {
  func chime() throws -> AVAudioPCMBuffer {
    let url = FileManager.default.temporaryDirectory.appending(path: "chime-\(UUID()).wav")
    try StartChime.wavData().write(to: url)
    let file = try AVAudioFile(forReading: url)
    let buffer = try #require(
      AVAudioPCMBuffer(
        pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
    try file.read(into: buffer)
    return buffer
  }

  @Test func theChimeIsAShortMonoSoundThatAudioFileCanRead() throws {
    let buffer = try chime()

    #expect(buffer.format.channelCount == 1)
    let seconds = Double(buffer.frameLength) / buffer.format.sampleRate
    #expect((0.2...0.8).contains(seconds))
  }

  @Test func theChimeIsAudibleWithoutClipping() throws {
    let buffer = try chime()
    let samples = try #require(buffer.floatChannelData?[0])
    let peak = (0..<Int(buffer.frameLength)).map { abs(samples[$0]) }.max() ?? 0

    #expect(peak > 0.3)
    #expect(peak < 0.95)
  }

  @Test func theChimeStartsAndEndsAtSilenceSoItDoesNotClick() throws {
    let buffer = try chime()
    let samples = try #require(buffer.floatChannelData?[0])

    #expect(abs(samples[0]) < 0.01)
    #expect(abs(samples[Int(buffer.frameLength) - 1]) < 0.01)
  }
}
