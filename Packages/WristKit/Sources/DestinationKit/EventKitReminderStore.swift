#if os(iOS)
  import EventKit
  import Foundation
  import NoteKit

  /// `ReminderStore` over EventKit. EventKit cannot save reminders on the
  /// Watch, so only the iPhone creates them.
  public actor EventKitReminderStore: ReminderStore {
    public enum StoreError: Error {
      case accessNotGranted
      case noList
    }

    private let store = EKEventStore()

    public init() {}

    public func requestAccess() async throws -> Bool {
      try await store.requestFullAccessToReminders()
    }

    public func lists() -> [ReminderList] {
      store.calendars(for: .reminder)
        .filter(\.allowsContentModifications)
        .map { ReminderList(id: $0.calendarIdentifier, title: $0.title) }
    }

    public func add(_ reminders: [ReminderDraft], toList listID: String?) throws {
      guard EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else {
        throw StoreError.accessNotGranted
      }
      guard
        let list = listID.flatMap({ store.calendar(withIdentifier: $0) })
          ?? store.defaultCalendarForNewReminders()
      else { throw StoreError.noList }
      do {
        for draft in reminders {
          let reminder = EKReminder(eventStore: store)
          reminder.calendar = list
          reminder.title = draft.title
          reminder.dueDateComponents = draft.due
          // On iOS a due date needs a start date, or saving fails with
          // EKErrorNoStartDate (EKReminder.h).
          reminder.startDateComponents = draft.due
          reminder.priority = draft.priority?.eventKitPriority ?? 0
          // A said time alerts then; a day alone is all-day.
          if let alarm = draft.alarm {
            reminder.addAlarm(EKAlarm(absoluteDate: alarm))
          }
          reminder.url = draft.link
          reminder.notes = draft.notes
          try store.save(reminder, commit: false)
        }
        try store.commit()
      } catch {
        store.reset()
        throw error
      }
    }
  }

  extension ItemPriority {
    /// `EKReminder.priority`: 1 is high, 5 medium, 9 low (0 is none).
    fileprivate var eventKitPriority: Int {
      switch self {
      case .high: 1
      case .medium: 5
      case .low: 9
      }
    }
  }
#endif
