/// Where a Note is on its way from the Watch to the Wearer. `partial` is a flag
/// on the Note, not a status.
public enum NoteStatus: String, CaseIterable, Codable, Hashable, Sendable {
  case recording
  case syncing
  case queued
  case processing
  case ready
  case failed
}
