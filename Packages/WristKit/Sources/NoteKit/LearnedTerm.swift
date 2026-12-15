import Foundation
import SwiftData

/// A name or term the Wearer corrected in a transcript, remembered so the
/// next transcription listens for it. CloudKit-compatible (ADR-0005).
@Model
public final class LearnedTerm {
  public var text = ""
  public var learnedAt = Date.now

  public init(text: String, learnedAt: Date = .now) {
    self.text = text
    self.learnedAt = learnedAt
  }
}
