import DestinationKit
import Foundation
import NoteKit
import Testing
import UserNotifications

@Suite struct NoteNotificationTests {
  static let reminders = NoteNotification.DeliverButton(
    destination: .reminders, title: "Add to Reminders")
  static let english = Locale(identifier: "en_US")
  static let vietnamese = Locale(identifier: "vi_VN")
  /// Mon, Dec 14 2026, 08:00 UTC.
  static let recordedAt = Date(timeIntervalSince1970: 1_797_235_200)
  /// Fri, Dec 18 2026, 00:00 UTC.
  static let friday = Date(timeIntervalSince1970: 1_797_552_000)
  static let now = recordedAt.addingTimeInterval(600)
  static let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
    return calendar
  }()

  func category(
    _ identifier: String, _ choice: NoteReadyDoubleTap = .deliver(.reminders),
    locale: Locale = english
  ) -> UNNotificationCategory? {
    NoteNotification.categories(for: choice, offering: [Self.reminders], locale: locale)
      .first { $0.identifier == identifier }
  }

  func note(
    title: String = "Deck for Lan", oneLiner: String = "Send Lan the deck by Friday.",
    items: [ItemContent] = []
  ) -> Delivery {
    Delivery(
      noteID: UUID(), recordedAt: Self.recordedAt, title: title, oneLiner: oneLiner,
      mode: .meeting, isPartial: false, items: items, flaggedMarks: [])
  }

  func commitment(_ title: String, due: Date? = nil, isDone: Bool = false) -> ItemContent {
    ItemContent(
      kind: .commitment, text: title + ".", title: title, wristText: title, owner: .me,
      due: due, confidence: 0.9, evidence: Evidence(segmentIDs: [0], timestampMilliseconds: 0),
      isDone: isDone)
  }

  func ready(_ note: Delivery, showsNoteText: Bool = true, locale: Locale = english)
    -> NoteNotificationContent
  {
    let content = NoteNotificationContent.ready(
      note, showsNoteText: showsNoteText, now: Self.now, calendar: Self.calendar, locale: locale)
    return content
  }

  // MARK: Buttons

  @Test func theDeliverButtonComesFirstSoDoubleTapPressesItAndNothingMerelyOpens() {
    #expect(
      category(NoteNotification.readyCategory)?.actions.map(\.identifier) == [
        "deliver.reminders"
      ])
  }

  @Test func offLeavesNothingForDoubleTapToPress() {
    #expect(category(NoteNotification.readyCategory, .off)?.actions.isEmpty == true)
  }

  @Test func aWaitingNoteOffersRetryOrItsRemedyAndAFailedDeliveryTryAgain() {
    #expect(category(NoteNotification.waitingCategory)?.actions.map(\.title) == ["Retry"])
    let remedies: [(SetupRemedy, String)] = [
      (.addKey, "Add Key"), (.replaceKey, "Replace Key"), (.review, "Review"),
      (.openSettings, "Open Settings"),
    ]
    for (remedy, title) in remedies {
      let actions = category(NoteNotification.setupCategory(remedy))?.actions
      #expect(actions?.map(\.title) == [title])
      #expect(actions?.compactMap { NoteNotification.remedy(ofAction: $0.identifier) } == [remedy])
    }
    let tryAgain = category(NoteNotification.deliveryFailedCategory)?.actions
    #expect(tryAgain?.map(\.identifier) == ["deliver.reminders"])
    #expect(tryAgain?.map(\.title) == ["Try Again"])
    #expect(
      category(NoteNotification.waitingCategory, locale: Self.vietnamese)?.actions.map(\.title)
        == ["Thử lại"])
  }

  @Test func onlyARemedyOpensTheAppAndNoButtonIsDestructive() {
    let categories = NoteNotification.categories(
      for: .deliver(.reminders), offering: [Self.reminders])
    for action in categories.flatMap(\.actions) {
      #expect(!action.options.contains(.destructive))
      #expect(
        action.options.contains(.foreground)
          == (NoteNotification.remedy(ofAction: action.identifier) != nil))
    }
  }

  @Test func hiddenPreviewsSaySomethingGeneric() {
    #expect(
      category(NoteNotification.readyCategory)?.hiddenPreviewsBodyPlaceholder
        == "A Note is ready.")
    #expect(
      category(NoteNotification.readyCategory, locale: Self.vietnamese)?
        .hiddenPreviewsBodyPlaceholder == "Một ghi chú đã sẵn sàng.")
  }

  @Test func aPressedDeliverButtonNamesItsDestination() {
    let identifier = NoteNotification.deliverActionIdentifier(.reminders)
    #expect(NoteNotification.destination(ofAction: identifier) == .reminders)
    #expect(NoteNotification.destination(ofAction: "retry") == nil)
    #expect(NoteNotification.destination(ofAction: "deliver.") == nil)
  }

  // MARK: Note ready

  @Test func aReadyNoteLeadsWithWhatTheWearerOwes() {
    let content = ready(
      note(items: [
        commitment("Send Lan the deck", due: Self.friday),
        commitment("Book the room"),
        commitment("Order lunch", isDone: true),
      ]))

    #expect(content.title == "Deck for Lan")
    #expect(
      content.subtitle.replacingOccurrences(of: "\u{202F}", with: " ") == "Meeting at 8:00 AM")
    #expect(content.body == "2 Commitments: Send Lan the deck by Fri, Book the room")
    #expect(content.relevanceScore == 1)
    #expect(content.categoryIdentifier == NoteNotification.readyCategory)
  }

  @Test func oneCommitmentIsSaidOnceAndInVietnamese() {
    let note = note(items: [commitment("Gửi Lan bản trình bày")])
    #expect(ready(note).body == "1 Commitment: Gửi Lan bản trình bày")
    #expect(ready(note, locale: Self.vietnamese).body == "1 cam kết: Gửi Lan bản trình bày")
    #expect(ready(note, locale: Self.vietnamese).subtitle.hasPrefix("Cuộc họp lúc "))
  }

  @Test func aNoteWithNoCommitmentsSaysItsOneLinerAndRanksLower() {
    let content = ready(note())
    #expect(content.body == "Send Lan the deck by Friday.")
    #expect(content.relevanceScore < 1)
  }

  @Test func aTapOpensTheNoteItNames() {
    let note = note()
    let request = ready(note).request
    #expect(request.identifier == note.noteID.uuidString)
    #expect(request.content.targetContentIdentifier == note.noteID.uuidString)
    #expect(request.content.userInfo["noteID"] as? String == note.noteID.uuidString)
    #expect(request.content.interruptionLevel == .active)
    #expect(request.content.relevanceScore == 0.5)
  }

  @Test func withNoteTextOffTheTitleAndBodySayNothingOfTheNote() {
    let content = ready(
      note(items: [commitment("Send Lan the deck"), commitment("Book the room")]),
      showsNoteText: false)
    #expect(content.title == "Note Ready")
    #expect(content.body == "Your Note has 2 Commitments.")
    #expect(!content.body.contains("Lan"))
    #expect(ready(note(), showsNoteText: false).body == "Your Note is ready.")
  }

  @Test func aNoteRecordedOnAnotherDaySaysTheDay() {
    let content = NoteNotificationContent.ready(
      note(), showsNoteText: true, now: Self.friday.addingTimeInterval(3600),
      calendar: Self.calendar, locale: Self.english)
    #expect(
      content.subtitle.replacingOccurrences(of: "\u{202F}", with: " ")
        == "Meeting on Mon, Dec 14 at 8:00 AM")
  }

  // MARK: Waiting and failed

  func waiting(_ wait: NoteWait, locale: Locale = english) -> NoteNotificationContent {
    NoteNotificationContent.waiting(
      noteID: UUID(), mode: .memo, recordedAt: Self.recordedAt, because: wait, now: Self.now,
      calendar: Self.calendar, locale: locale)
  }

  @Test func aBlockedNoteOffersItsRemedyAndSaysTheRecordingIsSafe() {
    let content = waiting(.blocked("What’s sent to OpenAI has changed.", remedy: .review))
    #expect(content.title == "Note Waiting")
    #expect(
      content.body
        == "What’s sent to OpenAI has changed. Your Recording is safe.")
    #expect(content.categoryIdentifier == NoteNotification.setupCategory(.review))
    #expect(
      waiting(.problem(.keyProblem, retries: false)).categoryIdentifier
        == NoteNotification.setupCategory(.replaceKey))
  }

  @Test func aNoteThatWillBeTriedAgainSaysSoAndOneThatFailedOffersRetry() {
    let retries = waiting(.problem(.noConnection, retries: true))
    #expect(retries.title == "Note Waiting")
    #expect(
      retries.body
        == "No connection to OpenAI. WristNote will retry. Your Recording is safe."
    )
    let failed = waiting(.problem(.refused, retries: false))
    #expect(failed.title == "Note Not Written")
    #expect(failed.categoryIdentifier == NoteNotification.waitingCategory)
    #expect(failed.request.content.interruptionLevel == .active)
    #expect(
      waiting(.problem(.noConnection, retries: true), locale: Self.vietnamese).title
        == "Ghi chú đang chờ")
  }

  @Test func aFailedDeliveryOffersTryAgainAndHidesTheTitleWhenAsked() {
    let note = note()
    let shown = NoteNotificationContent.deliveryFailed(
      note, showsNoteText: true, now: Self.now, calendar: Self.calendar, locale: Self.english)
    #expect(shown.title == "Couldn’t Add to Reminders")
    #expect(shown.body == "The to-dos from “Deck for Lan” aren’t in Reminders yet.")
    #expect(shown.categoryIdentifier == NoteNotification.deliveryFailedCategory)
    #expect(shown.identifier == NoteNotificationContent.deliveryFailedIdentifier(note.noteID))
    let hidden = NoteNotificationContent.deliveryFailed(
      note, showsNoteText: false, now: Self.now, calendar: Self.calendar, locale: Self.english)
    #expect(hidden.body == "The to-dos from a Note aren’t in Reminders yet.")
  }
}
