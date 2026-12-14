import Foundation
import NoteKit

/// Note summaries to the Watch and deletions and retries back to the iPhone, as the
/// property-list dictionaries `transferUserInfo` carries. Each dictionary
/// holds one kind of message, so a receiver reads only the keys it knows.
extension NoteSummary {
  private static let summaryField = "noteSummary"
  private static let deletionField = "deleteNote"
  private static let retryField = "retryNote"

  public var userInfo: [String: Any] {
    guard let data = try? JSONEncoder().encode(self) else { return [:] }
    return [Self.summaryField: data]
  }

  /// The summary in a received dictionary; nil when it holds none.
  public static func summary(in userInfo: [String: Any]) -> NoteSummary? {
    guard let data = userInfo[summaryField] as? Data else { return nil }
    return try? JSONDecoder().decode(NoteSummary.self, from: data)
  }

  /// The Watch's request that the iPhone delete a Note.
  public static func deletionUserInfo(noteID: UUID) -> [String: Any] {
    [deletionField: noteID.uuidString]
  }

  /// The Note a received dictionary asks to delete; nil when it asks none.
  public static func deletion(in userInfo: [String: Any]) -> UUID? {
    noteID(in: userInfo, field: deletionField)
  }

  /// The Watch's request that the iPhone retry a failed Note.
  public static func retryUserInfo(noteID: UUID) -> [String: Any] {
    [retryField: noteID.uuidString]
  }

  /// The Note a received dictionary asks to retry; nil when it asks none.
  public static func retry(in userInfo: [String: Any]) -> UUID? {
    noteID(in: userInfo, field: retryField)
  }

  private static func noteID(in userInfo: [String: Any], field: String) -> UUID? {
    guard let text = userInfo[field] as? String else { return nil }
    return UUID(uuidString: text)
  }
}

/// The Wearer's request, from the Watch, that the iPhone deliver a Note to a
/// Destination, named by its identity.
public struct DeliveryRequest: Hashable, Sendable {
  private static let field = "deliverNote"
  private static let noteField = "noteID"
  private static let destinationField = "destination"

  public let noteID: UUID
  public let destination: String

  public init(noteID: UUID, destination: String) {
    self.noteID = noteID
    self.destination = destination
  }

  /// The request in a received dictionary; nil when it holds none.
  public init?(in userInfo: [String: Any]) {
    guard let request = userInfo[Self.field] as? [String: String],
      let noteID = request[Self.noteField].flatMap(UUID.init(uuidString:)),
      let destination = request[Self.destinationField]
    else { return nil }
    self.init(noteID: noteID, destination: destination)
  }

  public var userInfo: [String: Any] {
    [
      Self.field: [
        Self.noteField: noteID.uuidString,
        Self.destinationField: destination,
      ]
    ]
  }
}
