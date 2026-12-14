#if os(iOS)
  import EventKit
  import Foundation

  /// `CalendarSource` over EventKit. Without full access to events it has no
  /// events, so the app works the same with permission denied.
  public actor EventKitCalendarSource: CalendarSource {
    private let store = EKEventStore()

    public init() {}

    public func requestAccess() async throws -> Bool {
      try await store.requestFullAccessToEvents()
    }

    public func events(from start: Date, to end: Date) -> [CalendarEvent] {
      guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return [] }
      let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
      return store.events(matching: predicate)
        .filter { $0.status != .canceled }
        .map { event in
          CalendarEvent(
            title: event.title ?? "",
            start: event.startDate,
            end: event.endDate,
            isAllDay: event.isAllDay,
            attendees: (event.attendees ?? []).filter { !$0.isCurrentUser }
              .compactMap(\.name),
            seriesID: event.hasRecurrenceRules || event.isDetached
              ? event.calendarItemExternalIdentifier : nil
          )
        }
    }
  }
#endif
