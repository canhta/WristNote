import AVFoundation
import Foundation
import Speech

/// Transcribes one Segment's audio on the device.
public protocol AppleTranscriber: Sendable {
  func transcribe(_ audio: URL, in language: SpokenLanguage, vocabulary: [String]) async throws
    -> String
}

/// A language a line of speech, or a Note, is in, and the one an Apple
/// transcriber listens for. Apple's transcribers take
/// one locale each, so a Recording is heard in one of the two languages the
/// product supports (ADR-0010).
public enum SpokenLanguage: String, CaseIterable, Codable, Hashable, Sendable {
  case english = "en"
  case vietnamese = "vi"

  /// The first of English and Vietnamese in the Wearer's preferred
  /// languages (BCP 47 tags, most preferred first); English when neither is.
  public static func preferred(_ languages: [String] = Locale.preferredLanguages) -> SpokenLanguage
  {
    for tag in languages {
      switch Locale.Language(identifier: tag).languageCode {
      case .english: return .english
      case .vietnamese: return .vietnamese
      default: continue
      }
    }
    return .english
  }

  var locale: Locale {
    switch self {
    case .english: Locale(identifier: "en-US")
    case .vietnamese: Locale(identifier: "vi-VN")
    }
  }
}

/// The Speech framework's on-device transcription: `SpeechTranscriber` for
/// English, and `DictationTranscriber` for Vietnamese, which
/// `SpeechTranscriber` does not offer (its `supportedLocales` has no `vi`;
/// checked on macOS 27.2). Models the device lacks are downloaded first.
/// Sources: developer.apple.com/documentation/speech/speechanalyzer
/// (`init(modules:options:)`, `setContext(_:)`, `analyzeSequence(from:)`,
/// `finalizeAndFinish(through:)`, `cancelAndFinishNow()`),
/// .../speechtranscriber (`init(locale:preset:)`,
/// `supportedLocale(equivalentTo:)`, `results`), .../dictationtranscriber,
/// .../assetinventory (`assetInstallationRequest(supporting:)`) and
/// .../analysiscontext (`contextualStrings`); WWDC25 session 277.
public struct SpeechAnalyzerTranscriber: AppleTranscriber {
  public init() {}

  public func transcribe(
    _ audio: URL, in language: SpokenLanguage, vocabulary: [String]
  ) async throws -> String {
    let file = try AVAudioFile(forReading: audio)
    switch language {
    case .english:
      guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: language.locale)
      else { throw EngineError.unsupportedLanguage }
      let transcriber = SpeechTranscriber(locale: locale, preset: .transcription)
      async let text = Self.finalText(
        of: transcriber.results, text: { String($0.text.characters) })
      try await analyze(file, with: transcriber, vocabulary: vocabulary)
      return try await text
    case .vietnamese:
      guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: language.locale)
      else { throw EngineError.unsupportedLanguage }
      // Long-form, with punctuation (the preset's only option).
      let transcriber = DictationTranscriber(locale: locale, preset: .longDictation)
      async let text = Self.finalText(
        of: transcriber.results, text: { String($0.text.characters) })
      try await analyze(file, with: transcriber, vocabulary: vocabulary)
      return try await text
    }
  }

  /// The final results, one after another: a volatile result is a guess
  /// that a final one replaces.
  private static func finalText<Results: AsyncSequence>(
    of results: Results, text: (Results.Element) -> String
  ) async throws -> String where Results.Element: SpeechModuleResult {
    var parts: [String] = []
    for try await result in results where result.isFinal {
      let part = text(result).trimmingCharacters(in: .whitespacesAndNewlines)
      if !part.isEmpty { parts.append(part) }
    }
    return parts.joined(separator: " ")
  }

  private func analyze(
    _ file: AVAudioFile, with module: any SpeechModule, vocabulary: [String]
  ) async throws {
    if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
      try await request.downloadAndInstall()
    }
    let analyzer = SpeechAnalyzer(modules: [module])
    if !vocabulary.isEmpty {
      let context = AnalysisContext()
      context.contextualStrings[.general] = vocabulary
      try await analyzer.setContext(context)
    }
    if let end = try await analyzer.analyzeSequence(from: file) {
      try await analyzer.finalizeAndFinish(through: end)
    } else {
      await analyzer.cancelAndFinishNow()
    }
  }
}
