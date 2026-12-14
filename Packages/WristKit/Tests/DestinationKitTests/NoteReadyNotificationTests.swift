import DestinationKit
import NoteKit
import Testing

@Suite struct NoteReadyNotificationTests {
  func actionIdentifiers(_ choice: ResultDoubleTap) -> [String] {
    NoteReadyNotification.category(for: choice).actions.map(\.identifier)
  }

  @Test func openNoteComesFirstSoDoubleTapOpensTheNote() {
    #expect(actionIdentifiers(.openNote) == ["openNote", "addToReminders"])
  }

  @Test func addToRemindersComesFirstSoDoubleTapAddsToReminders() {
    #expect(actionIdentifiers(.addToReminders) == ["addToReminders", "openNote"])
  }

  @Test func offLeavesNothingForDoubleTapToPress() {
    #expect(actionIdentifiers(.off).isEmpty)
  }

  @Test func neitherActionIsDestructiveSoDoubleTapMayPressIt() {
    for choice in [ResultDoubleTap.openNote, .addToReminders] {
      for action in NoteReadyNotification.category(for: choice).actions {
        #expect(!action.options.contains(.destructive))
      }
    }
  }

  @Test func openRunsInTheForegroundOnTheWatchAndRemindersInTheBackground() {
    let actions = NoteReadyNotification.category(for: .openNote).actions
    #expect(actions.first { $0.identifier == "openNote" }?.options.contains(.foreground) == true)
    #expect(
      actions.first { $0.identifier == "addToReminders" }?.options.contains(.foreground) == false)
  }
}
