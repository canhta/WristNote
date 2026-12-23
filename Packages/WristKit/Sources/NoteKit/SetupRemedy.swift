import Foundation

/// What the Wearer does so a Note can be written: the one action offered
/// beside why it can't be, on the Notes list, the Note, a re-write, in
/// Settings and on a notification.
public enum SetupRemedy: String, CaseIterable, Identifiable, Sendable {
  /// Save an OpenAI key.
  case addKey
  /// Save another key in place of the one OpenAI refused.
  case replaceKey
  /// Read what is sent to OpenAI again and agree to it.
  case review
  /// Choose in Settings where a stage runs.
  case openSettings

  public var id: Self { self }

  /// The action in a word or two, where its reason is said beside it.
  public func title(in locale: Locale = .current) -> String {
    switch self {
    case .addKey: localized("Add Key", table: "WearerWords", in: locale)
    case .replaceKey: localized("Replace Key", table: "WearerWords", in: locale)
    case .review: localized("Review", table: "WearerWords", in: locale)
    case .openSettings: localized("Open Settings", table: "WearerWords", in: locale)
    }
  }

  /// The action where it stands on its own: it names what is reviewed.
  public func fullTitle(in locale: Locale = .current) -> String {
    switch self {
    case .review: localized("Review What’s Sent to OpenAI", table: "WearerWords", in: locale)
    case .addKey, .replaceKey, .openSettings: title(in: locale)
    }
  }
}

extension NoteProblem {
  /// What the Wearer does about a Note that failed for this reason; nil when
  /// Retry is all there is. The refused key may since have been removed.
  public func remedy(keySaved: Bool) -> SetupRemedy? {
    guard self == .keyProblem else { return nil }
    return keySaved ? .replaceKey : .addKey
  }
}
