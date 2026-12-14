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

extension NoteStatusUpdate {
  private static let userInfoField = "noteStatus"

  public var userInfo: [String: Any] {
    guard let data = try? JSONEncoder().encode(self) else { return [:] }
    return [Self.userInfoField: data]
  }

  /// The update in a received dictionary; nil when it holds none.
  public static func update(in userInfo: [String: Any]) -> NoteStatusUpdate? {
    guard let data = userInfo[userInfoField] as? Data else { return nil }
    return try? JSONDecoder().decode(NoteStatusUpdate.self, from: data)
  }
}

/// What the iPhone tells the Watch besides ready Notes: the Wearer's Double
/// Tap settings, and how far a Note that is not ready has got.
public struct WatchOutbox: Sendable {
  private let channel: any UserInfoChannel

  public init(channel: any UserInfoChannel) {
    self.channel = channel
  }

  public func send(_ settings: DoubleTapSettings) {
    channel.send(settings.userInfo)
  }

  public func send(_ update: NoteStatusUpdate) {
    channel.send(update.userInfo)
  }
}

/// Sorts what arrives on the Watch's user-info queue and hands each message
/// to the part of the Watch that wants it. A dictionary of another kind, or a
/// malformed one, is ignored.
public struct WatchInbox: Sendable {
  private let receiptsArrived: @Sendable ([ChunkKey]) -> Void
  private let summaryArrived: @Sendable (NoteSummary) -> Void
  private let statusArrived: @Sendable (NoteStatusUpdate) -> Void
  private let settingsArrived: @Sendable (DoubleTapSettings) -> Void

  public init(
    receiptsArrived: @escaping @Sendable ([ChunkKey]) -> Void,
    summaryArrived: @escaping @Sendable (NoteSummary) -> Void,
    statusArrived: @escaping @Sendable (NoteStatusUpdate) -> Void,
    settingsArrived: @escaping @Sendable (DoubleTapSettings) -> Void
  ) {
    self.receiptsArrived = receiptsArrived
    self.summaryArrived = summaryArrived
    self.statusArrived = statusArrived
    self.settingsArrived = settingsArrived
  }

  public func receive(_ userInfo: [String: Any]) {
    let receipts = ChunkKey.receipts(in: userInfo)
    if !receipts.isEmpty { receiptsArrived(receipts) }
    if let summary = NoteSummary.summary(in: userInfo) { summaryArrived(summary) }
    if let update = NoteStatusUpdate.update(in: userInfo) { statusArrived(update) }
    if let settings = DoubleTapSettings.settings(in: userInfo) { settingsArrived(settings) }
  }
}
