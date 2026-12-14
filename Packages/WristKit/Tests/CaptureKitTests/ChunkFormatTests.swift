import Testing

@testable import CaptureKit

@Suite struct ChunkFormatTests {
  @Test func chunksAreThirtySecondsOfMonoAACAtSixteenKilohertz() {
    let format = ChunkFormat.standard
    #expect(format.durationMilliseconds == 30_000)
    #expect(format.sampleRate == 16_000)
    #expect(format.channelCount == 1)
    #expect(format.bitRate == 32_000)
  }
}
