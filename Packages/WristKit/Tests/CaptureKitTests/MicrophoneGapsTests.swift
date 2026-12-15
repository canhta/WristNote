import Testing

@testable import CaptureKit

@Suite struct MicrophoneGapsTests {
  /// 0.2 s buffers at 48 kHz, as the microphone tap delivers them.
  private let frames = 9_600
  private let sampleRate = 48_000.0

  @Test func backToBackBuffersHaveNoGap() {
    var gaps = MicrophoneGaps()
    for index in 0..<10 {
      let gap = gaps.buffer(
        capturedAtSeconds: 100 + Double(index) * 0.2, frames: frames, sampleRate: sampleRate)
      #expect(gap == nil)
    }
    #expect(gaps.longGaps == 0)
    #expect(gaps.longestMilliseconds == 0)
    #expect(gaps.capturedMilliseconds == 2_000)
  }

  @Test func aBufferArrivingOverASecondLateIsALongGap() {
    var gaps = MicrophoneGaps()
    _ = gaps.buffer(capturedAtSeconds: 10, frames: frames, sampleRate: sampleRate)
    // The first buffer ends at 10.2 s; the next starts at 11.7 s: 1.5 s missing.
    let gap = gaps.buffer(capturedAtSeconds: 11.7, frames: frames, sampleRate: sampleRate)
    #expect(gap == 1_500)
    #expect(gaps.longGaps == 1)
    #expect(gaps.longestMilliseconds == 1_500)
    #expect(gaps.missingMilliseconds == 1_500)
  }

  @Test func shortGapsAreCountedAsMissingButNotLong() {
    var gaps = MicrophoneGaps()
    _ = gaps.buffer(capturedAtSeconds: 10, frames: frames, sampleRate: sampleRate)
    let gap = gaps.buffer(capturedAtSeconds: 10.5, frames: frames, sampleRate: sampleRate)
    #expect(gap == nil)
    #expect(gaps.longGaps == 0)
    #expect(gaps.longestMilliseconds == 300)
    #expect(gaps.missingMilliseconds == 300)
  }

  @Test func jitterOfAFewMillisecondsEarlyIsNotNegativeTime() {
    var gaps = MicrophoneGaps()
    _ = gaps.buffer(capturedAtSeconds: 10, frames: frames, sampleRate: sampleRate)
    _ = gaps.buffer(capturedAtSeconds: 10.198, frames: frames, sampleRate: sampleRate)
    #expect(gaps.missingMilliseconds == 0)
    #expect(gaps.longestMilliseconds == 0)
  }

  @Test func countsEveryLongGap() {
    var gaps = MicrophoneGaps()
    _ = gaps.buffer(capturedAtSeconds: 0, frames: frames, sampleRate: sampleRate)
    _ = gaps.buffer(capturedAtSeconds: 2.2, frames: frames, sampleRate: sampleRate)
    _ = gaps.buffer(capturedAtSeconds: 2.4, frames: frames, sampleRate: sampleRate)
    _ = gaps.buffer(capturedAtSeconds: 6.6, frames: frames, sampleRate: sampleRate)
    #expect(gaps.longGaps == 2)
    #expect(gaps.longestMilliseconds == 4_000)
    #expect(gaps.missingMilliseconds == 6_000)
    #expect(gaps.capturedMilliseconds == 800)
  }
}
