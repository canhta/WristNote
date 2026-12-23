import Foundation

/// The words the Wearer reads for a Mode, a status and a kind of Item, one
/// wording on the iPhone, the Watch and the Controls, in the language of
/// `locale` (the interface's, unless a test asks for another).
extension Mode {
  /// Memo, Meeting or Lecture; nil for `auto`, which the Wearer did not choose.
  public func wearerName(in locale: Locale = .current) -> String? {
    switch self {
    case .memo: localized("Memo", table: "WearerWords", in: locale)
    case .meeting: localized("Meeting", table: "WearerWords", in: locale)
    case .lecture: localized("Lecture", table: "WearerWords", in: locale)
    case .auto: nil
    }
  }
}

extension NoteStatus {
  /// Where the Note is, in the Wearer's words.
  public func wearerLabel(in locale: Locale = .current) -> String {
    switch self {
    case .recording: localized("Recording", table: "WearerWords", in: locale)
    case .syncing: localized("Syncing", table: "WearerWords", in: locale)
    case .queued: localized("Waiting to process", table: "WearerWords", in: locale)
    case .processing: localized("Processing", table: "WearerWords", in: locale)
    case .ready: localized("Ready", table: "WearerWords", in: locale)
    case .failed: localized("Failed", table: "WearerWords", in: locale)
    }
  }

  /// What a Note titled `title` is called: its title, or until it has one,
  /// its Mode and when it was recorded ("Memo · 08:05", "New Recording · 08:05"
  /// while the Mode is not known), which the status pill beside it explains.
  /// A ready Note without a title is "Untitled Note".
  fileprivate func title(
    for title: String, heardNothing: Bool, mode: Mode, recordedAt: Date, in locale: Locale
  ) -> String {
    if heardNothing { return localized("No Speech Heard", table: "WearerWords", in: locale) }
    if !title.isEmpty { return title }
    if self == .ready { return localized("Untitled Note", table: "WearerWords", in: locale) }
    let time = recordedAt.formatted(
      Date.FormatStyle(date: .omitted, time: .shortened, locale: locale))
    guard let name = mode.wearerName(in: locale) else {
      return localized("New Recording · \(time)", table: "WearerWords", in: locale)
    }
    return localized("\(name) · \(time)", table: "WearerWords", in: locale)
  }
}

extension Note {
  /// What the Note is called: "No Speech Heard" when nothing was, whatever
  /// title it was given, else its title or what stands in for one.
  public func wearerTitle(in locale: Locale = .current) -> String {
    status.title(
      for: title, heardNothing: heardNothing, mode: mode, recordedAt: recordedAt, in: locale)
  }
}

extension WatchNote {
  /// What the Note is called on the Watch, as on the iPhone.
  public func wearerTitle(in locale: Locale = .current) -> String {
    status.title(
      for: title, heardNothing: heardNothing, mode: mode, recordedAt: recordedAt, in: locale)
  }
}
