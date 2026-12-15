import Foundation

/// The iPhone's way back to the Watch for receipts, such as WCSession
/// `transferUserInfo`.
public protocol ChunkReceiptChannel: Sendable {
  func send(_ receipts: [ChunkKey])
}

/// Stores each Chunk that arrives on the iPhone and, only once it is stored,
/// sends the Watch a receipt for it. The Watch deletes a Chunk on that receipt,
/// never on the transfer's own success, so a Chunk the iPhone failed to store
/// stays on the Watch and is sent again.
public struct ChunkReceiver: Sendable {
  public let inbox: ChunkInbox
  private let receipts: any ChunkReceiptChannel

  public init(inbox: ChunkInbox, receipts: any ChunkReceiptChannel) {
    self.inbox = inbox
    self.receipts = receipts
  }

  /// Stores a transferred file. A duplicate is receipted again, since the
  /// Watch resent it for want of a receipt. Returns the newly stored Chunk, or
  /// nil for a duplicate; throws, sending no receipt, when it is not stored.
  public func receive(file: URL, metadata: [String: Any]?) throws -> Chunk? {
    let metadata = try ChunkMetadata(transferMetadata: metadata)
    let isNew = try inbox.store(Chunk(metadata: metadata, file: file))
    receipts.send([metadata.key])
    return isNew ? Chunk(metadata: metadata, file: inbox.audioFile(for: metadata.key)) : nil
  }
}

extension ChunkKey {
  private static let receiptsField = "chunkReceipts"

  /// Receipts as a property-list dictionary, the form `transferUserInfo` carries.
  public static func receiptUserInfo(for keys: [ChunkKey]) -> [String: Any] {
    [
      receiptsField: keys.map { ["noteID": $0.noteID.uuidString, "sequence": $0.sequence] }
    ]
  }

  /// The receipts in a received user-info dictionary; empty when it holds none.
  public static func receipts(in userInfo: [String: Any]) -> [ChunkKey] {
    guard let entries = userInfo[receiptsField] as? [[String: Any]] else { return [] }
    return entries.compactMap { entry in
      guard let text = entry["noteID"] as? String, let noteID = UUID(uuidString: text),
        let sequence = entry["sequence"] as? Int
      else { return nil }
      return ChunkKey(noteID: noteID, sequence: sequence)
    }
  }
}
