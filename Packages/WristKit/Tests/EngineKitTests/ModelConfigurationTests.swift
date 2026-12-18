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
    // The answer model's price: 21/60 min x $0.0045 + (800 x $0.75 + 100 x $0.075 + 300 x $4.50) / 1M
    #expect(ModelConfiguration.current.cost(of: usage) == Decimal(string: "0.0035325"))
  }

  @Test func aTextModelPricesUncachedCachedAndOutputTokensPerMillion() {
    let model = ModelConfiguration.current.answer
    // (800 x $0.75 + 100 x $0.075 + 300 x $4.50) / 1M
    #expect(
      model.cost(of: TokenUsage(input: 900, cachedInput: 100, output: 300))
        == Decimal(string: "0.0019575"))
  }

  @Test func aCacheWriteIsPricedAtOneAndAQuarterTimesInputOnGPT56AndLaterAndAtInputBefore() {
    let luna = ModelConfiguration.extractionCandidates[1]
    #expect(luna.dollarsPerMillionCacheWriteTokens == Decimal(string: "0.125"))
    #expect(
      ModelConfiguration.extractionCandidates[2].dollarsPerMillionCacheWriteTokens
        == Decimal(string: "0.25"))
    let mini = ModelConfiguration.current.answer
    #expect(mini.dollarsPerMillionCacheWriteTokens == mini.dollarsPerMillionInputTokens)
    // 1M input, of which 0.4M cached and 0.2M written: 0.4M x 0.10 + 0.4M x 0.01 + 0.2M x 0.125.
    #expect(
      luna.cost(
        of: TokenUsage(input: 1_000_000, cachedInput: 400_000, cacheWrite: 200_000, output: 0))
        == Decimal(string: "0.069"))
  }

  @Test func costIsUnknownForAModelTheConfigurationDoesNotPrice() {
    let usage = Usage(
      audioSeconds: 5,
      tokensByModel: ["unpriced-model": TokenUsage(input: 1, cachedInput: 0, output: 1)])
    #expect(ModelConfiguration.current.cost(of: usage) == nil)
  }

  @Test func theCandidateExtractionModelsAreTheAnswerModelAndBothLunas() {
    let candidates = ModelConfiguration.extractionCandidates
    #expect(candidates.map(\.id) == ["gpt-5.4-mini", "gpt-6-luna", "gpt-5.6-luna"])
    #expect(candidates.first == ModelConfiguration.current.answer)
    let luna = candidates[1]
    #expect(luna.dollarsPerMillionInputTokens == Decimal(string: "0.10"))
    #expect(luna.dollarsPerMillionCachedInputTokens == Decimal(string: "0.01"))
    #expect(luna.dollarsPerMillionOutputTokens == Decimal(string: "0.50"))
    let lunaFiveSix = candidates[2]
    #expect(lunaFiveSix.dollarsPerMillionInputTokens == Decimal(string: "0.20"))
    #expect(lunaFiveSix.dollarsPerMillionCachedInputTokens == Decimal(string: "0.02"))
    #expect(lunaFiveSix.dollarsPerMillionOutputTokens == Decimal(string: "1.20"))
  }

  @Test func bothExtractionRoutesRunGPT6LunaWithNoReasoning() {
    let current = ModelConfiguration.current
    #expect(current.memoExtraction?.id == "gpt-6-luna")
    #expect(current.longExtraction?.id == "gpt-6-luna")
    #expect(current.memoExtraction == ModelConfiguration.extractionCandidates[1])
    #expect(current.extractionReasoningEffort == ReasoningEffort.off)
  }

  @Test func theJudgeIsGPT6LunaAtItsListedPrice() {
    let judge = ModelConfiguration.judge
    #expect(judge.id == "gpt-6-luna")
    #expect(judge == ModelConfiguration.extractionCandidates[1])
    #expect(judge.dollarsPerMillionInputTokens == Decimal(string: "0.10"))
    #expect(judge.dollarsPerMillionCachedInputTokens == Decimal(string: "0.01"))
    #expect(judge.dollarsPerMillionOutputTokens == Decimal(string: "0.50"))
  }

  @Test func theIndependentJudgeIsClaudeHaikuAtItsListedPrice() {
    let judge = ModelConfiguration.independentJudge
    #expect(judge.id == "claude-haiku-5-5")
    #expect(judge.dollarsPerMillionInputTokens == Decimal(string: "0.10"))
    #expect(judge.dollarsPerMillionCachedInputTokens == Decimal(string: "0.01"))
    #expect(judge.dollarsPerMillionOutputTokens == Decimal(string: "0.50"))
  }

  @Test func theAnswerModelStaysOnGPT54Mini() {
    #expect(ModelConfiguration.current.answer.id == "gpt-5.4-mini")
  }

  @Test func extractionIsPricedAtGPT6LunaRates() {
    let usage = Usage(
      audioSeconds: 0,
      tokensByModel: ["gpt-6-luna": TokenUsage(input: 1_000_000, cachedInput: 0, output: 1_000_000)]
    )
    #expect(ModelConfiguration.current.cost(of: usage) == Decimal(string: "0.6"))
  }

  @Test func extractingWithACandidateSwapsBothRoutesAndKeepsTheRest() throws {
    let configuration = try ModelConfiguration.current.extracting(
      with: "gpt-6-luna", reasoningEffort: .low)

    #expect(configuration.memoExtraction?.id == "gpt-6-luna")
    #expect(configuration.longExtraction?.id == "gpt-6-luna")
    #expect(configuration.extractionReasoningEffort == .low)
    #expect(configuration.transcription == ModelConfiguration.current.transcription)
    #expect(configuration.answer == ModelConfiguration.current.answer)
  }

  @Test func extractingWithOnlyAModelKeepsTheReasoningEffortOfTheConfiguration() throws {
    let configuration = try ModelConfiguration.current.extracting(with: "gpt-5.6-luna")

    #expect(configuration.memoExtraction?.id == "gpt-5.6-luna")
    #expect(
      configuration.extractionReasoningEffort
        == ModelConfiguration.current.extractionReasoningEffort)
    #expect(configuration.extractionReasoningEffort == .off)
    #expect(configuration.extractionPrompt == ModelConfiguration.current.extractionPrompt)
  }

  @Test func extractingWithAModelThatIsNotACandidateIsAnErrorThatListsTheCandidates() {
    let error = #expect(throws: ModelConfiguration.UnknownExtractionModel.self) {
      try ModelConfiguration.current.extracting(with: "gpt-4o-mini")
    }
    #expect(error?.description.contains("gpt-6-luna") == true)
  }

  @Test func aCandidateIsPricedOnceItIsConfigured() throws {
    let configuration = try ModelConfiguration.current.extracting(with: "gpt-6-luna")
    let usage = Usage(
      audioSeconds: 0,
      tokensByModel: ["gpt-6-luna": TokenUsage(input: 1_000_000, cachedInput: 0, output: 1_000_000)]
    )
    #expect(configuration.cost(of: usage) == Decimal(string: "0.6"))
  }

  @Test(arguments: ["none", "low", "medium", "high", "xhigh", "max"])
  func everyReasoningEffortTheAPIListsIsKnown(name: String) {
    #expect(ReasoningEffort(rawValue: name)?.rawValue == name)
  }
}
