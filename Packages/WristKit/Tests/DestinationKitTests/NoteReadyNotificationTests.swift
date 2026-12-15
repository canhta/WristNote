import DestinationKit
import Foundation
import NoteKit
import Testing

@Suite struct NoteReadyNotificationTests {
  static let reminders = NoteReadyNotification.DeliverButton(
    destination: .reminders, title: "Add to Reminders")

  func actionIdentifiers(_ choice: NoteReadyDoubleTap) -> [String] {
    NoteReadyNotification.category(for: choice, offering: [Self.reminders]).actions
      .map(\.identifier)
  }

  @Test func openNoteComesFirstSoDoubleTapOpensTheNote() {
    #expect(actionIdentifiers(.openNote) == ["openNote", "deliver.reminders"])
  }

  @Test func theChosenDestinationComesFirstSoDoubleTapDeliversToIt() {
    #expect(actionIdentifiers(.deliver(.reminders)) == ["deliver.reminders", "openNote"])
  }

  @Test func aChosenDestinationWithNoButtonLeavesOpenFirst() {
    #expect(
      actionIdentifiers(.deliver(DestinationID("notion"))) == ["openNote", "deliver.reminders"])
  }

  @Test func offLeavesNothingForDoubleTapToPress() {
    #expect(actionIdentifiers(.off).isEmpty)
  }

  @Test func aPressedDeliverButtonNamesItsDestination() {
    let identifier = NoteReadyNotification.deliverActionIdentifier(.reminders)
    #expect(NoteReadyNotification.destination(ofAction: identifier) == .reminders)
    #expect(NoteReadyNotification.destination(ofAction: "openNote") == nil)
    #expect(NoteReadyNotification.destination(ofAction: "deliver.") == nil)
  }

  @Test func noActionIsDestructiveSoDoubleTapMayPressIt() {
    for choice in [NoteReadyDoubleTap.openNote, .deliver(.reminders)] {
      for action in NoteReadyNotification.category(for: choice, offering: [Self.reminders])
        .actions
      {
        #expect(!action.options.contains(.destructive))
      }
    }
  }

  @Test func openRunsInTheForegroundOnTheWatchAndDeliveryInTheBackground() {
    let actions = NoteReadyNotification.category(for: .openNote, offering: [Self.reminders])
      .actions
    #expect(actions.first { $0.identifier == "openNote" }?.options.contains(.foreground) == true)
    #expect(
      actions.first { $0.identifier == "deliver.reminders" }?.options.contains(.foreground)
        == false)
  }

  @Test func theOpenButtonSaysItsWordsInTheWearersLanguage() {
    func openTitle(_ language: String) -> String? {
      NoteReadyNotification.category(
        for: .openNote, offering: [Self.reminders], locale: Locale(identifier: language)
      ).actions.first { $0.identifier == "openNote" }?.title
    }
    #expect(openTitle("en") == "Open Note")
    #expect(openTitle("vi") == "Mở ghi chú")
  }
}
