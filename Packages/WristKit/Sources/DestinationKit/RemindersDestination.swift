import Foundation
import NoteKit

/// The Wearer's choices for the Reminders Destination: the off switch, and
/// which list receives the reminders.
public struct RemindersSettings: Sendable {
  private static let enabledKey = "reminders.enabled"
  private static let listKey = "reminders.list"

  private let suiteName: String?

  /// - Parameter suiteName: The defaults domain that holds the choices; nil
  ///   is the app's own.
  public init(suiteName: String? = nil) {
    self.suiteName = suiteName
  }

  private var defaults: UserDefaults {
    suiteName.flatMap(UserDefaults.init(suiteName:)) ?? .standard
  }

  /// Whether to-dos are added automatically. Off until the Wearer allows
  /// access to Reminders.
  public var isEnabled: Bool {
    get { defaults.bool(forKey: Self.enabledKey) }
    nonmutating set { defaults.set(newValue, forKey: Self.enabledKey) }
  }

  /// The chosen list; nil means the default list.
  public var listID: String? {
    get { defaults.string(forKey: Self.listKey) }
    nonmutating set { defaults.set(newValue, forKey: Self.listKey) }
  }
}

/// The one-time permission and the choices around it.
public struct RemindersSetup: Sendable {
  private let store: any ReminderStore
  private let settings: RemindersSettings

  public init(store: any ReminderStore, settings: RemindersSettings) {
    self.store = store
    self.settings = settings
  }

  public var isOn: Bool { settings.isEnabled }

  /// Asks for access to Reminders if it is not granted yet; to-dos are added
  /// automatically only if the Wearer allows it. Returns whether they are.
  public func turnOn() async throws -> Bool {
    let granted = try await store.requestAccess()
    settings.isEnabled = granted
    return granted
  }

  /// Asks for access to Reminders if it is not granted yet, without turning
  /// automatic reminders on: for adding to-dos the Wearer chose. Returns
  /// whether access is granted.
  public func allowAccess() async throws -> Bool {
    try await store.requestAccess()
  }

  public func turnOff() {
    settings.isEnabled = false
  }

  public func lists() async -> [ReminderList] {
    await store.lists()
  }

  public var chosenListID: String? { settings.listID }

  /// Chooses where reminders go; nil goes back to the default list.
  public func choose(_ list: ReminderList?) {
    settings.listID = list?.id
  }
}

/// Adds the to-dos of a Note to Reminders: each title as the reminder's,
/// its details, quote and a link back to the Note and the moment it was said
/// as notes, its due day and time, and its priority.
public struct RemindersDestination: Destination {
  public let id = DestinationID.reminders
  public var title: String { localized("Reminders", table: "Destinations", in: locale) }
  public let takesToDos = true

  private let store: any ReminderStore
  private let settings: RemindersSettings
  private let calendar: Calendar
  private let locale: Locale

  public init(
    store: any ReminderStore, settings: RemindersSettings, calendar: Calendar = .current,
    locale: Locale = .current
  ) {
    self.store = store
    self.settings = settings
    self.calendar = calendar
    self.locale = locale
  }

  public func isEnabled() async -> Bool {
    settings.isEnabled
  }

  public func deliver(_ delivery: Delivery) async -> DeliveryStatus {
    let link = NoteLink.url(for: delivery.noteID)
    let reminders = delivery.items.map { item in
      ReminderDraft(
        title: item.toDoTitle,
        due: item.due.map {
          calendar.dateComponents(
            item.dueHasTime ? [.year, .month, .day, .hour, .minute] : [.year, .month, .day],
            from: $0)
        },
        priority: item.priority,
        // A due day alone is an all-day reminder, which Reminders alerts at
        // the Wearer's own Today Notification time; only a said time gets an
        // alarm of its own (docs/research/apple-hig.md).
        alarm: item.dueHasTime ? item.due : nil,
        link: link,
        notes: notes(for: item, in: delivery, link: link)
      )
    }
    do {
      try await store.add(reminders, toList: settings.listID)
      return .delivered
    } catch {
      return .failed
    }
  }

  /// The details, the quote, where in which Note it was said, and the link.
  private func notes(for item: ItemContent, in delivery: Delivery, link: URL?) -> String {
    let moment = Duration.milliseconds(item.evidence.timestampMilliseconds)
      .formatted(.time(pattern: .minuteSecond).locale(locale))
    let source =
      delivery.title.isEmpty
      ? localized("From a WristNote Note, at \(moment).", table: "Destinations", in: locale)
      : localized(
        "From the Note “\(delivery.title)”, at \(moment).", table: "Destinations", in: locale)
    let quote = item.quote.isEmpty ? "" : "“\(item.quote)…”"
    return [item.details, quote, source, link?.absoluteString ?? ""]
      .filter { !$0.isEmpty }
      .joined(separator: "\n\n")
  }
}
