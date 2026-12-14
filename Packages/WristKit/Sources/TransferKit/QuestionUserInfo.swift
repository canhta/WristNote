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
public struct EvidenceClipMetadata: Hashable, Sendable {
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

/// The Evidence clips the Watch holds, one file per cited Segment of each
/// question it asked.
public struct EvidenceClipStore: Sendable {
  public let directory: URL

  public init(directory: URL) {
    self.directory = directory
  }

  /// The store in the app's Application Support folder.
  public static func applicationSupport() throws -> EvidenceClipStore {
    let folder = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    return EvidenceClipStore(
      directory: folder.appending(path: "EvidenceClips", directoryHint: .isDirectory))
  }

  /// Moves a received clip file into the store. The system deletes a received
  /// file when its delegate call returns, so call this from there.
  public func store(_ file: URL, as clip: EvidenceClipMetadata) throws {
    let folder = directory.appending(path: clip.questionID.uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let destination = folder.appending(path: "\(clip.segmentID).m4a")
    if FileManager.default.fileExists(atPath: destination.path(percentEncoded: false)) {
      try FileManager.default.removeItem(at: destination)
    }
    try FileManager.default.moveItem(at: file, to: destination)
  }

  /// The clip of one Segment of one question, if it has arrived.
  public func clip(questionID: UUID, segmentID: Int) -> URL? {
    let file = directory.appending(path: questionID.uuidString, directoryHint: .isDirectory)
      .appending(path: "\(segmentID).m4a")
    return FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) ? file : nil
  }

  /// Deletes every clip: answers are not kept once the Wearer moves on.
  public func removeAll() throws {
    guard FileManager.default.fileExists(atPath: directory.path(percentEncoded: false)) else {
      return
    }
    try FileManager.default.removeItem(at: directory)
  }
}
