import Foundation

/// Why the last attempt to make a Note did not, in a form the Wearer reads:
/// kept on the Note while it waits or has failed (ADR-0004).
public enum NoteProblem: String, CaseIterable, Codable, Hashable, Sendable {
  /// The speech is in a language the stage that ran does not handle.
  case languageNotSupported
  /// The transcript was too long for the model that wrote it.
  case tooLong
  /// Apple Intelligence's model is not ready yet.
  case modelNotReady
  /// The model declined to write the Note.
  case refused
  /// No connection to OpenAI.
  case noConnection
  /// OpenAI was busy or failed.
  case serviceBusy
  /// The OpenAI key was refused or has no credit left.
  case keyProblem
  /// Anything else.
  case other

  /// What went wrong, in the Wearer's words.
  public func wearerText(in locale: Locale = .current) -> String {
    switch self {
    case .languageNotSupported:
      localized(
        "This iPhone can't turn speech in this language into a Note on its own.",
        table: "WearerWords", in: locale)
    case .tooLong:
      localized(
        "This Recording is too long to be written on this iPhone.", table: "WearerWords",
        in: locale)
    case .modelNotReady:
      localized(
        "Apple Intelligence isn't ready yet. It may still be downloading.", table: "WearerWords",
        in: locale)
    case .refused:
      localized("The model declined to write this Note.", table: "WearerWords", in: locale)
    case .noConnection:
      localized("No connection to OpenAI.", table: "WearerWords", in: locale)
    case .serviceBusy:
      localized("OpenAI is busy or not responding.", table: "WearerWords", in: locale)
    case .keyProblem:
      localized(
        "OpenAI refused your key, or it has no credit left.", table: "WearerWords", in: locale)
    case .other:
      localized(
        "This Recording could not be turned into a Note.", table: "WearerWords", in: locale)
    }
  }
}
