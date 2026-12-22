import Foundation
import NoteKit

/// The iPhone's way to the Watch for small messages, such as WCSession
/// `transferUserInfo`: queued, delivered in order, and kept until the Watch is
/// in range.
public protocol UserInfoChannel: Sendable {
  /// Queues `userInfo`; false when there is no Watch app to queue it for.
  @discardableResult func send(_ userInfo: [String: Any]) -> Bool
}

/// The iPhone asking the Watch to offer a Recording: the Wearer tapped the
/// record shortcut on the next event's card. The Watch shows a notification;
/// tapping it starts the Recording, because only the Watch app in the
/// foreground can start one.
public struct RecordPrompt: Codable, Equatable, Sendable {
  public var eventTitle: String
  public var mode: Mode

  public init(eventTitle: String, mode: Mode) {
    self.eventTitle = eventTitle
    self.mode = mode
  }

}

/// The Wearer acknowledged, on one device, that telling people they are
/// recording is up to them: the other takes it as its own, so one Got it
/// covers both devices.
public struct EtiquetteAcknowledgement: Codable, Equatable, Sendable {
  public init() {}

  /// Whether the Watch holds the acknowledgement: the iPhone queued it, or
  /// it came from the Watch.
  static let sharedKey = "etiquetteAcknowledgementShared"

  /// Got it on the Watch reached this iPhone: kept as the Wearer's own, and
  /// not sent back.
  public static func receivedFromWatch(in defaults: UserDefaults = .standard) {
    RecordingNotice.acknowledgeEtiquette(in: defaults)
    defaults.set(true, forKey: sharedKey)
  }
}

/// What the iPhone tells the Watch besides Notes and their statuses: the
/// Wearer's Double Tap settings, their etiquette acknowledgement and prompts
/// to record.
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

  /// Sends the etiquette acknowledgement once the Wearer has given it on
  /// this iPhone, and once only: when they give it, or, while no Watch app
  /// could take it then, when the session can first reach one. Nothing goes
  /// when the acknowledgement came from the Watch.
  public func sendEtiquetteAcknowledgement(from defaults: UserDefaults = .standard) {
    guard RecordingNotice.isEtiquetteAcknowledged(in: defaults),
      !defaults.bool(forKey: EtiquetteAcknowledgement.sharedKey)
    else { return }
    if channel.send(EtiquetteAcknowledgement().userInfo) {
      defaults.set(true, forKey: EtiquetteAcknowledgement.sharedKey)
    }
  }
}

/// Sorts what arrives on the Watch's user-info queue and hands each message
/// to the part of the Watch that wants it. A dictionary of another kind, or a
/// malformed one, is ignored.
public struct WatchInbox: Sendable {
  private let receiptsArrived: @Sendable ([ChunkKey]) -> Void
  private let noteArrived: @Sendable (WatchNote) -> Void
  private let noteDeleted: @Sendable (UUID) -> Void
  private let settingsArrived: @Sendable (DoubleTapSettings) -> Void
  private let replyArrived: @Sendable (QuestionReply) -> Void
  private let evidenceExpired: @Sendable (UUID) -> Void
  private let promptArrived: @Sendable (RecordPrompt) -> Void
  private let deliveryArrived: @Sendable (DeliveryResult) -> Void
  private let templateNamesArrived: @Sendable (WatchTemplateNames) -> Void
  private let etiquetteAcknowledged: @Sendable () -> Void

  public init(
    receiptsArrived: @escaping @Sendable ([ChunkKey]) -> Void,
    noteArrived: @escaping @Sendable (WatchNote) -> Void,
    noteDeleted: @escaping @Sendable (UUID) -> Void,
    settingsArrived: @escaping @Sendable (DoubleTapSettings) -> Void,
    replyArrived: @escaping @Sendable (QuestionReply) -> Void,
    evidenceExpired: @escaping @Sendable (UUID) -> Void,
    promptArrived: @escaping @Sendable (RecordPrompt) -> Void,
    deliveryArrived: @escaping @Sendable (DeliveryResult) -> Void,
    templateNamesArrived: @escaping @Sendable (WatchTemplateNames) -> Void,
    etiquetteAcknowledged: @escaping @Sendable () -> Void
  ) {
    self.receiptsArrived = receiptsArrived
    self.noteArrived = noteArrived
    self.noteDeleted = noteDeleted
    self.settingsArrived = settingsArrived
    self.replyArrived = replyArrived
    self.evidenceExpired = evidenceExpired
    self.promptArrived = promptArrived
    self.deliveryArrived = deliveryArrived
    self.templateNamesArrived = templateNamesArrived
    self.etiquetteAcknowledged = etiquetteAcknowledged
  }

  public func receive(_ userInfo: [String: Any]) {
    let receipts = ChunkKey.receipts(in: userInfo)
    if !receipts.isEmpty { receiptsArrived(receipts) }
    if let note = WatchNote(userInfo: userInfo) { noteArrived(note) }
    if let noteID = WatchNote.deletion(in: userInfo) { noteDeleted(noteID) }
    if let settings = DoubleTapSettings(userInfo: userInfo) { settingsArrived(settings) }
    if let reply = QuestionReply(userInfo: userInfo) { replyArrived(reply) }
    if let noteID = EvidenceClipKey.expiry(in: userInfo) { evidenceExpired(noteID) }
    if let prompt = RecordPrompt(userInfo: userInfo) { promptArrived(prompt) }
    if let result = DeliveryResult(userInfo: userInfo) { deliveryArrived(result) }
    if EtiquetteAcknowledgement(userInfo: userInfo) != nil { etiquetteAcknowledged() }
  }

  /// Takes the iPhone's latest application context, which holds the Template
  /// names and nothing else.
  public func receive(applicationContext: [String: Any]) {
    if let names = WatchTemplateNames(userInfo: applicationContext) { templateNamesArrived(names) }
  }
}
