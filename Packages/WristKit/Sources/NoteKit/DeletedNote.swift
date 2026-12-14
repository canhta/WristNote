import Foundation
import SwiftData

/// The ID of a Note the Wearer deleted, kept so a Chunk of its Recording that
/// arrives later (the Watch resends until it hears a receipt) is receipted
/// and dropped instead of starting the Note again. CloudKit-compatible
/// (ADR-0005), so a deletion on one device holds on the others.
@Model
public final class DeletedNote {
  public var noteID = UUID()
  public var deletedAt = Date.now

  public init(noteID: UUID, deletedAt: Date = .now) {
    self.noteID = noteID
    self.deletedAt = deletedAt
  }
}
