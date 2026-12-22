import Foundation
import NoteKit

/// A message that travels as JSON under its own key of a `transferUserInfo`
/// dictionary. Each dictionary holds one kind of message, so a receiver
/// reads only the keys it knows.
public protocol UserInfoMessage: Codable {
  static var userInfoField: String { get }
}

extension UserInfoMessage {
  /// The message as a property-list dictionary; empty if it cannot be encoded.
  public var userInfo: [String: Any] {
    guard let data = try? JSONEncoder().encode(self) else { return [:] }
    return [Self.userInfoField: data]
  }

  /// The message in a received dictionary; nil when it holds none, or a
  /// malformed one.
  public init?(userInfo: [String: Any]) {
    guard let data = userInfo[Self.userInfoField] as? Data,
      let message = try? JSONDecoder().decode(Self.self, from: data)
    else { return nil }
    self = message
  }
}

extension WatchNote: UserInfoMessage {
  public static let userInfoField = "watchNote"
}

extension Question: UserInfoMessage {
  public static let userInfoField = "question"
}

extension QuestionReply: UserInfoMessage {
  public static let userInfoField = "questionReply"
}

extension DoubleTapSettings: UserInfoMessage {
  public static let userInfoField = "doubleTapSettings"
}

extension RecordPrompt: UserInfoMessage {
  public static let userInfoField = "recordPrompt"
}

extension DeliveryResult: UserInfoMessage {
  public static let userInfoField = "deliveryResult"
}

extension EtiquetteAcknowledgement: UserInfoMessage {
  public static let userInfoField = "etiquetteAcknowledgement"
}
