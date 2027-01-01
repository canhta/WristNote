import Foundation

/// An Engine that ran a stage of making a Note (ADR-0004).
public enum EngineName: String, CaseIterable, Codable, Hashable, Sendable {
  case apple
  case openAI
}

/// Where each stage of a Note ran: the Engine that transcribed its Recording,
/// the one that wrote it, and the one that wrote its Template's sections.
public struct NoteStages: Codable, Hashable, Sendable {
  /// `nil` when the Note was written from a transcript already in hand.
  public var transcription: EngineName?
  /// `nil` when nothing was written: no words were heard, or the Wearer has
  /// Writing set to Transcript Only.
  public var writing: EngineName?
  /// `nil` when the Note has no sections.
  public var sections: EngineName?

  public init(
    transcription: EngineName?, writing: EngineName?, sections: EngineName? = nil
  ) {
    self.transcription = transcription
    self.writing = writing
    self.sections = sections
  }
}
