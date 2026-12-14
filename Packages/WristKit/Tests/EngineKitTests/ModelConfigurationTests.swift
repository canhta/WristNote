import Foundation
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
}
