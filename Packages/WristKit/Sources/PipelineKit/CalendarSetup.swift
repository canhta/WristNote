import Foundation

/// Whether the Wearer shares their calendar with WristNote.
public struct CalendarSettings: Sendable {
  private static let enabledKey = "calendar.enabled"

  private let suiteName: String?

  /// - Parameter suiteName: The defaults domain that holds the choice; nil
  ///   is the app's own.
  public init(suiteName: String? = nil) {
    self.suiteName = suiteName
  }

  private var defaults: UserDefaults {
    suiteName.flatMap(UserDefaults.init(suiteName:)) ?? .standard
  }

  /// Off until the Wearer allows access to their calendars.
  public var isEnabled: Bool {
    get { defaults.bool(forKey: Self.enabledKey) }
    nonmutating set { defaults.set(newValue, forKey: Self.enabledKey) }
  }
}

/// The one-time permission and the switch around it. Calendar context is
/// optional: with it off, Notes are made without an event or a Series.
public struct CalendarSetup: Sendable {
  private let source: any CalendarSource
  private let settings: CalendarSettings

  public init(source: any CalendarSource, settings: CalendarSettings) {
    self.source = source
    self.settings = settings
  }

  public var isOn: Bool { settings.isEnabled }

  /// The calendar the pipeline reads: nil while the Wearer has not allowed it.
  public var activeSource: (any CalendarSource)? {
    settings.isEnabled ? source : nil
  }

  /// The timed event that has not ended and starts first, among those of the
  /// next day; nil while calendar context is off or nothing is coming up.
  public func nextEvent(now: Date = .now) async -> CalendarEvent? {
    guard let source = activeSource else { return nil }
    let events = await source.events(from: now, to: now.addingTimeInterval(86_400))
    return events.filter { !$0.isAllDay && $0.end > now }.min { $0.start < $1.start }
  }

  /// Asks for access to the calendars if it is not granted yet. Returns
  /// whether the Wearer allowed it.
  public func turnOn() async throws -> Bool {
    let granted = try await source.requestAccess()
    settings.isEnabled = granted
    return granted
  }

  public func turnOff() {
    settings.isEnabled = false
  }
}
