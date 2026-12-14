import Foundation
import NoteKit

/// What travels with an Evidence clip file so the Watch knows whose it is.
public struct AnswerClipMetadata: Hashable, Sendable {
  private enum Field {
    static let questionID = "clipQuestion"
    static let segmentID = "clipSegment"
  }

  public let questionID: UUID
  public let segmentID: Int

  public init(questionID: UUID, segmentID: Int) {
    self.questionID = questionID
    self.segmentID = segmentID
  }

  public var transferMetadata: [String: Any] {
    [Field.questionID: questionID.uuidString, Field.segmentID: segmentID]
  }

  /// The metadata in a transferred file's dictionary; nil for any other file.
  public init?(transferMetadata dictionary: [String: Any]?) {
    guard let text = dictionary?[Field.questionID] as? String,
      let questionID = UUID(uuidString: text),
      let segmentID = dictionary?[Field.segmentID] as? Int
    else { return nil }
    self.init(questionID: questionID, segmentID: segmentID)
  }
}
