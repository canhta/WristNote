#if DEBUG
  extension NoteFilter {
    /// What `-noteFilter` names a filter by.
    var debugName: String {
      switch self {
      case .all: "all"
      case .memo: "memos"
      case .meeting: "meetings"
      case .lecture: "lectures"
      case .series: "series"
      }
    }
  }
#endif
