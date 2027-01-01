import Foundation
import NoteKit

/// Why the Engine can't run now, in the Wearer's words, and what they do about
/// it. Every surface that says so reads it here: the Notes list, the Note, a
/// re-write, Settings, onboarding and notifications.
extension EngineSelection.Block {
  /// What the Wearer does about it.
  public var remedy: SetupRemedy {
    switch self {
    case .openAIKeyNeeded: .addKey
    case .openAIAgreementNeeded: .review
    case .openAIKeyUnreadable, .appleIntelligenceUnavailable, .onDeviceTranscriptionUnavailable:
      .openSettings
    }
  }

  /// Whether something went wrong, rather than a step of setup being left.
  public var isProblem: Bool { remedy == .openSettings }

  /// What a waiting Note waits for, in a few words: its row and its heading.
  public func waitingText(in locale: Locale = .current) -> String {
    switch self {
    case .openAIKeyNeeded: localized("Waiting for your key", table: "EngineBlock", in: locale)
    case .openAIAgreementNeeded:
      localized("Needs your OK to use OpenAI", table: "EngineBlock", in: locale)
    case .openAIKeyUnreadable:
      localized("Waiting to read your key", table: "EngineBlock", in: locale)
    case .appleIntelligenceUnavailable:
      localized("Waiting for Apple Intelligence", table: "EngineBlock", in: locale)
    case .onDeviceTranscriptionUnavailable:
      localized("Waiting for transcription", table: "EngineBlock", in: locale)
    }
  }

  /// Why, in one sentence, where the remedy is the button beside it.
  public func reason(in locale: Locale = .current) -> String {
    switch self {
    case .openAIKeyNeeded:
      localized("This Note needs your OpenAI key.", table: "EngineBlock", in: locale)
    case .openAIAgreementNeeded:
      localized("What’s sent to OpenAI has changed.", table: "EngineBlock", in: locale)
    case .openAIKeyUnreadable:
      localized("Couldn’t read your OpenAI key.", table: "EngineBlock", in: locale)
    case .appleIntelligenceUnavailable:
      localized("Apple Intelligence can’t write Notes now.", table: "EngineBlock", in: locale)
    case .onDeviceTranscriptionUnavailable:
      localized("This iPhone can’t transcribe on its own.", table: "EngineBlock", in: locale)
    }
  }

  /// Why, and that Recordings are safe until what is done about it.
  public func explanation(in locale: Locale = .current) -> String {
    switch self {
    case .openAIKeyNeeded:
      localized(
        "Until you add your OpenAI key, Recordings wait safely on this iPhone.",
        table: "EngineBlock", in: locale)
    case .openAIAgreementNeeded:
      localized(
        "What’s sent to OpenAI has changed. Until you agree, Recordings wait safely on this iPhone.",
        table: "EngineBlock", in: locale)
    case .openAIKeyUnreadable:
      localized(
        "Couldn’t read your OpenAI key. Recordings wait safely on this iPhone.",
        table: "EngineBlock", in: locale)
    case .appleIntelligenceUnavailable:
      localized(
        "Apple Intelligence can’t write Notes now. Recordings wait safely until you set Writing to Automatic or OpenAI.",
        table: "EngineBlock", in: locale)
    case .onDeviceTranscriptionUnavailable:
      localized(
        "This iPhone can’t transcribe on its own. Recordings wait safely until you set Transcription to Automatic or OpenAI.",
        table: "EngineBlock", in: locale)
    }
  }

  /// The Notes list's one setup row, which opens the remedy.
  public func setupTitle(in locale: Locale = .current) -> String {
    switch self {
    case .openAIKeyNeeded: localized("Add Your OpenAI Key", table: "EngineBlock", in: locale)
    case .openAIAgreementNeeded: remedy.fullTitle(in: locale)
    case .openAIKeyUnreadable:
      localized("Can’t Read Your OpenAI Key", table: "EngineBlock", in: locale)
    case .appleIntelligenceUnavailable:
      localized("Can’t Write Notes", table: "EngineBlock", in: locale)
    case .onDeviceTranscriptionUnavailable:
      localized("Can’t Transcribe", table: "EngineBlock", in: locale)
    }
  }
}

/// Why a Template's sections can't be written now. OpenAI alone writes them,
/// and only where the Wearer lets it write (ADR-0012), so a Note Apple
/// Intelligence writes can lack them. Thrown when they are asked for
/// meanwhile.
public enum SectionsBlock: Error, Hashable, Sendable {
  /// What keeps the Engine, or OpenAI, from running.
  case engine(EngineSelection.Block)
  /// Writing is set to Apple Intelligence, so nothing goes to OpenAI.
  case writingIsApple
  /// Writing is set to Transcript Only, so nothing is written.
  case writingIsOff

  /// What the Wearer does about it.
  public var remedy: SetupRemedy {
    switch self {
    case .engine(let block): block.remedy
    case .writingIsApple, .writingIsOff: .openSettings
    }
  }

  /// Why, in a sentence or two, where the remedy is the button beside it.
  public func reason(in locale: Locale = .current) -> String {
    switch self {
    case .engine(.openAIKeyNeeded):
      localized("Writing with a Template needs your OpenAI key.", table: "EngineBlock", in: locale)
    case .engine(let block): block.reason(in: locale)
    case .writingIsApple, .writingIsOff:
      localized(
        "Writing with a Template needs OpenAI. Set Writing to Automatic or OpenAI.",
        table: "EngineBlock", in: locale)
    }
  }
}
