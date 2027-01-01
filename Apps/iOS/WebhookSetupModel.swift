import DestinationKit
import Foundation
import NoteKit
import Observation
import os

/// The webhook the Wearer's Notes are sent to: who receives them, what is
/// sent, and the Wearer's actions on it.
@MainActor @Observable
final class WebhookSetupModel {
  /// Who receives the Notes; nil while no address is saved.
  private(set) var host: String?
  /// Whether every Note is sent.
  var isOn: Bool {
    didSet { settings.isEnabled = isOn }
  }
  var content: ShareContent {
    didSet { settings.content = content }
  }
  private(set) var lastSentAt: Date?
  private(set) var problem: LocalizedStringResource?
  private(set) var isTesting = false
  /// How the address answered the last test on this visit.
  private(set) var testReply: WebhookReply?

  @ObservationIgnored private let settings: WebhookSettings
  @ObservationIgnored private let test: WebhookTest
  private let logger = Logger(category: "WebhookSetup")

  init(settings: WebhookSettings, transport: any HTTPTransport) {
    self.settings = settings
    test = WebhookTest(transport: transport)
    isOn = settings.isEnabled
    content = settings.content
    refresh()
  }

  /// Reads again what changes outside this page.
  func refresh() {
    problem = nil
    lastSentAt = settings.lastSentAt
    do {
      host = try settings.connection()?.host
    } catch {
      logger.error("Reading the webhook failed: \(error)")
      problem = LocalizedStringResource("Couldn’t read the webhook from the Keychain.")
    }
  }

  /// The page is opened anew: an earlier test says nothing about now.
  func opened() {
    testReply = nil
    refresh()
  }

  func clearProblem() {
    problem = nil
  }

  /// Saves the address and its token. Returns whether they are saved.
  func save(address: String, token: String) -> Bool {
    guard let connection = WebhookConnection(address: address, token: token) else {
      problem = LocalizedStringResource("Use a full address that starts with https://.")
      return false
    }
    do {
      try settings.setConnection(connection)
    } catch {
      logger.error("Saving the webhook failed: \(error)")
      problem = LocalizedStringResource("Couldn’t save the webhook.")
      return false
    }
    testReply = nil
    refresh()
    return true
  }

  func remove() {
    do {
      try settings.setConnection(nil)
    } catch {
      logger.error("Removing the webhook failed: \(error)")
      problem = LocalizedStringResource("Couldn’t remove the webhook.")
      return
    }
    isOn = settings.isEnabled
    content = settings.content
    testReply = nil
    refresh()
  }

  func sendTest() async {
    guard !isTesting, let connection = try? settings.connection() else { return }
    isTesting = true
    testReply = nil
    testReply = await test.send(to: connection)
    isTesting = false
  }
}
