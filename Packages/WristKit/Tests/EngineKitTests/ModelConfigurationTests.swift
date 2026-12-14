import Foundation
import NoteKit
import Testing

@testable import EngineKit

@Suite struct ModelConfigurationTests {
  @Test func transcriptionUsesGPTTranscribeAtItsListedPrice() {
    let transcription = ModelConfiguration.current.transcription
    #expect(transcription.id == "gpt-transcribe")
    #expect(transcription.dollarsPerAudioMinute == Decimal(string: "0.0045"))
  }

  @Test func noDeprecatedTranscriptionModelIsConfigured() {
    let ids = ModelConfiguration.current.allModelIDs
    #expect(!ids.contains("whisper-1"))
    #expect(!ids.contains { $0.hasPrefix("gpt-4o-") && $0.contains("transcribe") })
  }

  @Test func costPricesAudioMinutesAndUncachedCachedAndOutputTokens() {
    let usage = Usage(
      audioSeconds: 21,
      tokensByModel: ["gpt-5.4-mini": TokenUsage(input: 900, cachedInput: 100, output: 300)]
    )
    // 21/60 min x $0.0045 + (800 x $0.75 + 100 x $0.075 + 300 x $4.50) / 1M
    #expect(ModelConfiguration.current.cost(of: usage) == Decimal(string: "0.0035325"))
  }

  @Test func costIsUnknownForAModelTheConfigurationDoesNotPrice() {
    let usage = Usage(
      audioSeconds: 5,
      tokensByModel: ["unpriced-model": TokenUsage(input: 1, cachedInput: 0, output: 1)])
    #expect(ModelConfiguration.current.cost(of: usage) == nil)
  }
}
