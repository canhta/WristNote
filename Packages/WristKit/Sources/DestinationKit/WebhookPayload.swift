import Foundation
import NoteKit

/// What a webhook receives, as JSON: only what the Wearer chose of the Note.
/// `text` reads on its own, for a service that takes one field; the rest is
/// there to pick from.
struct WebhookPayload: Encodable, Hashable, Sendable {
  enum Event: String, Encodable, Sendable {
    case note
    /// Send Test: no Note is in it.
    case test
  }

  struct Item: Encodable, Hashable, Sendable {
    let kind: String
    let text: String
    let due: Date?
    let isDone: Bool?
  }

  let event: Event
  /// The Note's ID, the same on every attempt, so a receiver can tell a
  /// Note it already has.
  let id: UUID
  let recordedAt: Date
  let title: String
  let text: String
  /// Opens the Note on the Wearer's iPhone.
  let link: URL?
  /// Whether part of the Recording is missing.
  let isPartial: Bool
  /// With the Note.
  let summary: String?
  let items: [Item]?
  /// With the transcript.
  let transcript: String?

  /// A Note that is only its transcript is sent as its transcript, whatever
  /// was chosen: there is nothing else of it.
  init(_ delivery: Delivery, _ chosen: ShareContent, locale: Locale, timeZone: TimeZone) {
    let content = delivery.isTranscriptOnly ? .transcript : chosen
    event = .note
    id = delivery.noteID
    recordedAt = delivery.recordedAt
    title = delivery.title
    text = ShareText.format(delivery, content, locale: locale, timeZone: timeZone)
    link = NoteLink.url(for: delivery.noteID)
    isPartial = delivery.isPartial
    summary = content == .transcript ? nil : delivery.oneLiner
    items =
      content == .transcript
      ? nil
      : delivery.items.map { item in
        Item(
          kind: item.kind.rawValue, text: item.kind.isToDo ? item.toDoTitle : item.text,
          due: item.due, isDone: item.kind.isToDo ? item.isDone : nil)
      }
    transcript = content == .note ? nil : delivery.transcript.joined(separator: "\n\n")
  }

  /// A request that says it is a test, with nothing of the Wearer's in it.
  init(testIn locale: Locale) {
    event = .test
    id = UUID()
    recordedAt = .now
    title = localized("WristNote Test", table: "Destinations", in: locale)
    text = localized("Your Notes will arrive like this.", table: "Destinations", in: locale)
    link = nil
    isPartial = false
    summary = nil
    items = nil
    transcript = nil
  }

  func json() throws -> Data {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return try encoder.encode(self)
  }
}
