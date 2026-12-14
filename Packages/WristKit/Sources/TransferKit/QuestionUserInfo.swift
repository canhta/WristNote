import Foundation
import NoteKit

/// Questions to the iPhone and answers back to the Watch, as the
/// property-list dictionaries `transferUserInfo` carries. Like the other
/// messages, each dictionary holds one kind of message.
extension Question {
  private static let field = "question"

  public var userInfo: [String: Any] {
    guard let data = try? JSONEncoder().encode(self) else { return [:] }
    return [Self.field: data]
  }

  /// The question in a received dictionary; nil when it holds none.
  public static func question(in userInfo: [String: Any]) -> Question? {
    guard let data = userInfo[field] as? Data else { return nil }
    return try? JSONDecoder().decode(Question.self, from: data)
  }
}

extension QuestionReply {
  private static let field = "questionReply"

  public var userInfo: [String: Any] {
    guard let data = try? JSONEncoder().encode(self) else { return [:] }
    return [Self.field: data]
  }

  /// The answer in a received dictionary; nil when it holds none.
  public static func reply(in userInfo: [String: Any]) -> QuestionReply? {
    guard let data = userInfo[field] as? Data else { return nil }
    return try? JSONDecoder().decode(QuestionReply.self, from: data)
  }
}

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
