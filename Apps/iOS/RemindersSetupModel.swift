import DestinationKit
import Foundation
import NoteKit
import Observation
import os

/// Whether to-dos go to Reminders automatically, which list they go to, and
/// the Wearer's actions on both.
@MainActor @Observable
final class RemindersSetupModel {
  private(set) var isOn: Bool
  private(set) var lists: [ReminderList] = []
  private(set) var chosenListID: String?
  private(set) var problem: LocalizedStringResource?

  @ObservationIgnored private let setup: RemindersSetup
  private let logger = Logger(category: "RemindersSetup")

  init(setup: RemindersSetup) {
    self.setup = setup
    isOn = setup.isOn
    chosenListID = setup.chosenListID
  }

  /// Loads the lists the Wearer can choose from, once access is granted.
  func load() async {
    if isOn { lists = await setup.lists() }
  }

  /// Turns automatic reminders on or off. Turning them on asks for access to
  /// Reminders the first time.
  func turn(on wantsOn: Bool) async {
    problem = nil
    guard wantsOn else {
      setup.turnOff()
      isOn = false
      return
    }
    do {
      isOn = try await setup.turnOn()
    } catch {
      logger.error("Asking for Reminders access failed: \(error)")
      isOn = false
    }
    if isOn {
      await load()
    } else {
      problem = LocalizedStringResource("Allow WristNote full access to Reminders in Settings.")
    }
  }

  /// Asks for access to Reminders once, for adding to-dos the Wearer chose,
  /// without turning automatic reminders on. Says why when it is refused.
  func allowAccess() async -> Bool {
    problem = nil
    let granted: Bool
    do {
      granted = try await setup.allowAccess()
    } catch {
      logger.error("Asking for Reminders access failed: \(error)")
      granted = false
    }
    if !granted {
      problem = LocalizedStringResource("Allow WristNote full access to Reminders in Settings.")
    }
    return granted
  }

  func choose(listID: String?) {
    setup.choose(lists.first { $0.id == listID })
    chosenListID = setup.chosenListID
  }
}
