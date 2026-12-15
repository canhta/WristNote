#if os(iOS)
  import Foundation
  import NoteKit
  import TransferKit
  import UserNotifications
  import WatchConnectivity
  import os

  /// Sends the answer to a Wearer's question to the Watch: the reply by
  /// `transferUserInfo`, each Evidence clip by `transferFile`, and a local
  /// notification that mirrors to the Watch when the iPhone is locked, for
  /// an answer that arrives after the Watch app has gone to sleep.
  public struct WatchAnswers: Sendable {
    private let logger = Logger(category: "WatchAnswers")

    public init() {}

    /// - Parameter clips: The audio file of each Evidence Segment, by Segment ID.
    ///   The files must stay until the transfer finishes.
    /// - Returns: False when there is no Watch app to send to.
    @discardableResult
    public func send(_ reply: QuestionReply, clips: [Int: URL]) async -> Bool {
      let session = WCSession.default
      guard WCSession.isSupported(), session.activationState == .activated, session.isPaired,
        session.isWatchAppInstalled
      else {
        logger.error("Answer \(reply.questionID, privacy: .public) not sent: no Watch app")
        return false
      }
      session.transferUserInfo(reply.userInfo)
      for (segmentID, file) in clips {
        let clip = AnswerClipMetadata(questionID: reply.questionID, segmentID: segmentID)
        session.transferFile(file, metadata: clip.transferMetadata)
      }
      if case .answered(let answer) = reply.outcome { await notify(answer, for: reply) }
      return true
    }

    private func notify(_ answer: Answer, for reply: QuestionReply) async {
      let content = UNMutableNotificationContent()
      content.title = localized("Answer", table: "Notifications", in: .current)
      content.body = answer.text
      content.sound = .default
      content.threadIdentifier = "answers"
      content.userInfo = ["noteID": reply.noteID.uuidString]
      let request = UNNotificationRequest(
        identifier: reply.questionID.uuidString, content: content, trigger: nil)
      do {
        try await UNUserNotificationCenter.current().add(request)
      } catch {
        logger.error("Answer \(reply.questionID, privacy: .public) notification failed: \(error)")
      }
    }
  }
#endif
