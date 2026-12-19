/// Where a Recording's audio came from. Capture, storage and Rules treat every
/// source the same (ADR-0004); only what the Wearer reads about a Note, and the
/// iPhone's word for a Recording still on its way, tell them apart.
public enum RecordingSource: String, CaseIterable, Codable, Hashable, Sendable {
  /// Recorded on the Watch and sent to the iPhone in Chunks.
  case watch
  /// Recorded on the iPhone.
  case iPhone
  /// An audio file the Wearer imported.
  case imported
}
