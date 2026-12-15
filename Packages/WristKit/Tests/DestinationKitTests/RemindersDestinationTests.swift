import Foundation
import NoteKit
import Testing

@testable import DestinationKit

@Suite struct RemindersDestinationTests {
  static let noteID = UUID()
  static let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
    return calendar
  }()

  let store = InMemoryReminderStore()
  let settings = RemindersSettings(suiteName: UUID().uuidString)

  func destination(locale: String = "en") -> RemindersDestination {
    RemindersDestination(
      store: store, settings: settings, calendar: Self.calendar, locale: Locale(identifier: locale))
  }

  func commitment(_ text: String, due: Date? = nil) -> ItemContent {
    ItemContent(
      kind: .commitment, text: text, wristText: text, owner: .me, due: due, confidence: 0.9,
      evidence: Evidence(segmentIDs: [0], timestampMilliseconds: 0))
  }

  func delivery(_ items: [ItemContent]) -> Delivery {
    Delivery(
      noteID: Self.noteID, recordedAt: .now, title: "Deck for Lan", oneLiner: "One line.",
      mode: .memo, isPartial: false, items: items)
  }

  @Test func eachCommitmentBecomesAReminderWithItsDueDateAndALinkBackToTheNote() async throws {
    let friday = try #require(
      Self.calendar.date(from: DateComponents(year: 2026, month: 12, day: 18)))
    let status = await destination().deliver(
      delivery([commitment("Send Lan the deck.", due: friday), commitment("Book the room.")]))

    #expect(status == .delivered)
    let reminders = store.added.map(\.reminder)
    #expect(reminders.map(\.title) == ["Send Lan the deck.", "Book the room."])
    #expect(reminders[0].due == DateComponents(year: 2026, month: 12, day: 18))
    #expect(reminders[1].due == nil)
    #expect(reminders.allSatisfy { $0.link == NoteLink.url(for: Self.noteID) })
    #expect(reminders.allSatisfy { $0.notes == "From the Note “Deck for Lan”." })
  }

  @Test func theDestinationAndItsReminderNotesSpeakTheWearersLanguage() async {
    let vietnamese = destination(locale: "vi")
    #expect(vietnamese.title == "Lời nhắc")
    #expect(destination().title == "Reminders")

    _ = await vietnamese.deliver(delivery([commitment("Gửi Lan bản trình bày.")]))

    #expect(store.added.map(\.reminder.notes) == ["Từ ghi chú “Deck for Lan”."])
  }

  @Test func remindersGoToTheListTheWearerChose() async {
    settings.listID = "work"

    _ = await destination().deliver(delivery([commitment("Send Lan the deck.")]))

    #expect(store.added.map(\.listID) == ["work"])
  }

  @Test func withoutAChosenListRemindersGoToTheDefaultOne() async {
    _ = await destination().deliver(delivery([commitment("Send Lan the deck.")]))

    #expect(store.added.map(\.listID) == [nil])
  }

  @Test func aStoreThatRefusesMakesTheDeliveryFail() async {
    store.failAdding()

    let status = await destination().deliver(delivery([commitment("Send Lan the deck.")]))

    #expect(status == .failed)
  }

  @Test func itTakesCommitmentsAndFollowsTheOffSwitch() async {
    let destination = destination()
    #expect(destination.id == .reminders)
    #expect(destination.itemKinds == [.commitment])
    #expect(await destination.isEnabled() == false)

    settings.isEnabled = true

    #expect(await destination.isEnabled())
  }
}

@Suite struct RemindersSetupTests {
  let settings = RemindersSettings(suiteName: UUID().uuidString)
  static let lists = [
    ReminderList(id: "home", title: "Home"), ReminderList(id: "work", title: "Work"),
  ]

  @Test func allowingAccessTurnsAutomaticRemindersOn() async throws {
    let store = InMemoryReminderStore(grantsAccess: true, lists: Self.lists)
    let setup = RemindersSetup(store: store, settings: settings)

    let isOn = try await setup.turnOn()

    #expect(isOn)
    #expect(settings.isEnabled)
    #expect(await setup.lists() == Self.lists)
  }

  @Test func deniedAccessLeavesAutomaticRemindersOff() async throws {
    let store = InMemoryReminderStore(grantsAccess: false)
    let setup = RemindersSetup(store: store, settings: settings)

    let isOn = try await setup.turnOn()

    #expect(isOn == false)
    #expect(settings.isEnabled == false)
  }

  @Test func theWearerCanTurnThemOffAndOnAgain() async throws {
    let store = InMemoryReminderStore()
    let setup = RemindersSetup(store: store, settings: settings)
    _ = try await setup.turnOn()

    setup.turnOff()
    #expect(settings.isEnabled == false)
    _ = try await setup.turnOn()

    #expect(settings.isEnabled)
  }

  @Test func theChosenListIsRemembered() {
    let setup = RemindersSetup(store: InMemoryReminderStore(), settings: settings)

    setup.choose(Self.lists[1])
    #expect(settings.listID == "work")

    setup.choose(nil)
    #expect(settings.listID == nil)
  }
}
