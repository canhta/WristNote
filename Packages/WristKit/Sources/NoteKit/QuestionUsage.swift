import Foundation
import SwiftData

/// What answering one Question cost, dated when it was asked. A Question
/// changes nothing in its Note, so its cost is kept apart from `Note.usage`:
/// the usage meter counts it in the month it was asked, not the month the
/// Note was made. CloudKit-compatible (ADR-0005).
@Model
public final class QuestionUsage {
  public var noteID = UUID()
  public var askedAt = Date.now
  public var usage = Usage.none

  public init(noteID: UUID, askedAt: Date, usage: Usage) {
    self.noteID = noteID
    self.askedAt = askedAt
    self.usage = usage
  }
}
