import Foundation
import NoteKit

/// The iPhone's way to the Watch for small messages, such as WCSession
/// `transferUserInfo`: queued, delivered in order, and kept until the Watch is
/// in range.
public protocol UserInfoChannel: Sendable {
  func send(_ userInfo: [String: Any])
}

extension DoubleTapSettings {
  private static let userInfoField = "doubleTapSettings"

  public var userInfo: [String: Any] {
    guard let data = try? JSONEncoder().encode(self) else { return [:] }
    return [Self.userInfoField: data]
  }

  /// The settings in a received dictionary; nil when it holds none.
  public static func settings(in userInfo: [String: Any]) -> DoubleTapSettings? {
    guard let data = userInfo[userInfoField] as? Data else { return nil }
    return try? JSONDecoder().decode(DoubleTapSettings.self, from: data)
  }
}

/// The iPhone asking the Watch to offer a Recording: the Wearer tapped the
/// record shortcut on the next event's card. The Watch shows a notification;
/// tapping it starts the Recording, because only the Watch app in the
/// foreground can start one.
public struct RecordPrompt: Codable, Equatable, Sendable {
  private static let userInfoField = "recordPrompt"

  public var eventTitle: String
  public var mode: Mode

  public init(eventTitle: String, mode: Mode) {
    self.eventTitle = eventTitle
    self.mode = mode
  }

  public var userInfo: [String: Any] {
    guard let data = try? JSONEncoder().encode(self) else { return [:] }
    return [Self.userInfoField: data]
  }

  /// The prompt in a received dictionary; nil when it holds none.
  public static func prompt(in userInfo: [String: Any]) -> RecordPrompt? {
    guard let data = userInfo[userInfoField] as? Data else { return nil }
    return try? JSONDecoder().decode(RecordPrompt.self, from: data)
  }
}

/// What the iPhone tells the Watch besides Notes and their statuses: the
/// Wearer's Double Tap settings and prompts to record.
public struct WatchOutbox: Sendable {
  private let channel: any UserInfoChannel

  public init(channel: any UserInfoChannel) {
    self.channel = channel
  }

  public func send(_ settings: DoubleTapSettings) {
    channel.send(settings.userInfo)
  }

  public func send(_ prompt: RecordPrompt) {
    channel.send(prompt.userInfo)
  }
}

/// Sorts what arrives on the Watch's user-info queue and hands each message
/// to the part of the Watch that wants it. A dictionary of another kind, or a
/// malformed one, is ignored.
public struct WatchInbox: Sendable {
  private let receiptsArrived: @Sendable ([ChunkKey]) -> Void
  private let summaryArrived: @Sendable (NoteSummary) -> Void
  private let settingsArrived: @Sendable (DoubleTapSettings) -> Void
  private let replyArrived: @Sendable (QuestionReply) -> Void
  private let evidenceExpired: @Sendable (UUID) -> Void
  private let promptArrived: @Sendable (RecordPrompt) -> Void

  public init(
    receiptsArrived: @escaping @Sendable ([ChunkKey]) -> Void,
    summaryArrived: @escaping @Sendable (NoteSummary) -> Void,
    settingsArrived: @escaping @Sendable (DoubleTapSettings) -> Void,
    replyArrived: @escaping @Sendable (QuestionReply) -> Void,
    evidenceExpired: @escaping @Sendable (UUID) -> Void,
    promptArrived: @escaping @Sendable (RecordPrompt) -> Void
  ) {
    self.receiptsArrived = receiptsArrived
    self.summaryArrived = summaryArrived
    self.settingsArrived = settingsArrived
    self.replyArrived = replyArrived
    self.evidenceExpired = evidenceExpired
    self.promptArrived = promptArrived
  }

  public func receive(_ userInfo: [String: Any]) {
    let receipts = ChunkKey.receipts(in: userInfo)
    if !receipts.isEmpty { receiptsArrived(receipts) }
    if let summary = NoteSummary.summary(in: userInfo) { summaryArrived(summary) }
    if let settings = DoubleTapSettings.settings(in: userInfo) { settingsArrived(settings) }
    if let reply = QuestionReply.reply(in: userInfo) { replyArrived(reply) }
    if let noteID = EvidenceClipKey.expiry(in: userInfo) { evidenceExpired(noteID) }
    if let prompt = RecordPrompt.prompt(in: userInfo) { promptArrived(prompt) }
  }
}
