import Foundation

/// Which Item's Evidence a clip replays. The iPhone sends each ready Note's
/// Evidence clips to the Watch by file transfer, because the Watch keeps no
/// Recording audio once the iPhone has it.
public struct EvidenceClipKey: Hashable, Sendable {
  public let noteID: UUID
  /// The Item's position in the Note, as in `WatchNote.items`.
  public let item: Int

  public init(noteID: UUID, item: Int) {
    self.noteID = noteID
    self.item = item
  }

  private enum Field {
    static let noteID = "evidenceNoteID"
    static let item = "evidenceItem"
    static let expired = "evidenceExpired"
  }

  /// The label a clip carries in its file transfer. Its fields differ from
  /// a Chunk's, so neither is read as the other.
  public var transferMetadata: [String: Any] {
    [Field.noteID: noteID.uuidString, Field.item: item]
  }

  /// The clip a transferred file is; nil when it is not a clip.
  public init?(transferMetadata dictionary: [String: Any]?) {
    guard let text = dictionary?[Field.noteID] as? String,
      let noteID = UUID(uuidString: text),
      let item = dictionary?[Field.item] as? Int
    else { return nil }
    self.init(noteID: noteID, item: item)
  }

  /// The iPhone's message that a Note's Recording audio is deleted, so the
  /// Watch deletes its clips too: Evidence replays only while the audio exists.
  public static func expiryUserInfo(noteID: UUID) -> [String: Any] {
    [Field.expired: noteID.uuidString]
  }

  /// The Note whose audio a received dictionary says is gone; nil when it says none.
  public static func expiry(in userInfo: [String: Any]) -> UUID? {
    guard let text = userInfo[Field.expired] as? String else { return nil }
    return UUID(uuidString: text)
  }
}
