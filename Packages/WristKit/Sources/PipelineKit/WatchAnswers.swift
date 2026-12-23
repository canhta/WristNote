#if os(iOS)
  import Foundation
  import NoteKit
  import TransferKit
  import UserNotifications
  import os

  /// Sends the answer to a Wearer's question to the Watch: the reply
  /// and its Evidence clips through the `WatchOutbox`, and a local notification that mirrors to the Watch when the iPhone is locked, for
  /// an answer that arrives after the Watch app has gone to sleep.
  public struct WatchAnswers: Sendable {
    private let outbox: WatchOutbox
    private let logger = Logger(category: "WatchAnswers")

    public init(outbox: WatchOutbox) {
      self.outbox = outbox
    }

    /// - Parameter clips: The audio file of each Evidence Segment, by Segment
    ///   ID; the outbox removes them once they are sent.
    public func send(_ reply: QuestionReply, clips: [Int: URL]) async {
      guard outbox.send(reply, clips: clips) else { return }
      if case .answered(let answer) = reply.outcome { await notify(answer, for: reply) }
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
