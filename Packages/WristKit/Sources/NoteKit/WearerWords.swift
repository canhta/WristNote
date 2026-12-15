/// The words the Wearer reads for a Mode and a status, one wording on the
/// iPhone, the Watch and the Controls.
extension Mode {
  /// Memo, Meeting or Lecture; nil for `auto`, which the Wearer did not choose.
  public var wearerName: String? {
    switch self {
    case .memo: "Memo"
    case .meeting: "Meeting"
    case .lecture: "Lecture"
    case .auto: nil
    }
  }
}

extension NoteStatus {
  /// Where the Note is, in the Wearer's words.
  public var wearerLabel: String {
    switch self {
    case .recording: "Recording"
    case .syncing: "Syncing"
    case .queued: "Waiting to process"
    case .processing: "Processing"
    case .ready: "Ready"
    case .failed: "Failed"
    }
  }

  /// What a Note titled `title` is called in a list: its title, or until it
  /// has one, where it is; a ready Note without a title is "Untitled Note".
  public func title(for title: String) -> String {
    if !title.isEmpty { return title }
    return self == .ready ? "Untitled Note" : wearerLabel
  }
}
