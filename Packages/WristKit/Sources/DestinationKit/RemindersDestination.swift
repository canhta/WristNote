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

  /// Whether Commitments are added automatically. Off until the Wearer
  /// allows access to Reminders.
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

  /// Asks for access to Reminders if it is not granted yet; Commitments are
  /// added automatically only if the Wearer allows it. Returns whether they
  /// are.
  public func turnOn() async throws -> Bool {
    let granted = try await store.requestAccess()
    settings.isEnabled = granted
    return granted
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

/// Adds the Commitments of a Note to Reminders, each with its due date and a
/// link back to the Note.
public struct RemindersDestination: Destination {
  public let id = DestinationID.reminders
  public var title: String { localized("Reminders", table: "Destinations", in: locale) }
  public let itemKinds: Set<ItemKind>? = [.commitment]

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
    let notes =
      delivery.title.isEmpty
      ? localized("From a WristNote Note.", table: "Destinations", in: locale)
      : localized("From the Note “\(delivery.title)”.", table: "Destinations", in: locale)
    let reminders = delivery.items.map { item in
      ReminderDraft(
        title: item.text,
        due: item.due.map { calendar.dateComponents([.year, .month, .day], from: $0) },
        link: link,
        notes: notes
      )
    }
    do {
      try await store.add(reminders, toList: settings.listID)
      return .delivered
    } catch {
      return .failed
    }
  }
}
