import Foundation
import NoteKit

/// The names of the Templates the Watch shows under the Mode while it
/// records: the one each Mode is written with, and the one the iPhone
/// predicts for the calendar event that is about to start or under way. The
/// Watch only shows them; choosing and editing happen on the iPhone, and the
/// Template is resolved there when the Note is written (ADR-0012).
public struct WatchTemplateNames: Codable, Hashable, Sendable {
  /// How long before an event starts its Template is the one shown.
  public static let eventLeadTime: TimeInterval = 15 * 60

  /// The event the iPhone predicts a Template for.
  public struct Event: Codable, Hashable, Sendable {
    public var start: Date
    public var end: Date
    /// Nil when the event is written with Default, which the Watch does not
    /// name.
    public var templateName: String?

    public init(start: Date, end: Date, templateName: String? = nil) {
      self.start = start
      self.end = end
      self.templateName = templateName
    }
  }

  /// The Template each Mode is written with, by the Mode's raw value; a Mode
  /// written with Default has no entry.
  public var modes: [String: String]
  public var nextEvent: Event?

  public init(modes: [Mode: String], nextEvent: Event? = nil) {
    self.modes = Dictionary(uniqueKeysWithValues: modes.map { ($0.key.rawValue, $0.value) })
    self.nextEvent = nextEvent
  }

  /// The name to show for a Recording in `mode` at `date`: the predicted
  /// Template of the event it falls in, otherwise the Mode's default. An auto
  /// Recording outside any event is shown as a memo, the likeliest Mode, as
  /// everywhere the Mode is not known yet; the Note is resolved on the iPhone
  /// once it is written.
  public func name(for mode: Mode, at date: Date) -> String? {
    if let event = nextEvent,
      date >= event.start.addingTimeInterval(-Self.eventLeadTime), date <= event.end
    {
      return event.templateName
    }
    return modes[(mode == .auto ? Mode.memo : mode).rawValue]
  }
}

extension WatchTemplateNames: UserInfoMessage {
  public static let userInfoField = "watchTemplateNames"
}

/// The iPhone's way to the Watch for state where only the latest value
/// matters, such as WCSession `updateApplicationContext`: each update
/// replaces the last, and the Watch reads the latest one when it launches.
public protocol ApplicationContextChannel: Sendable {
  func update(_ context: [String: Any])
}

/// Sends the Watch the Template names it shows.
public struct WatchContextOutbox: Sendable {
  private let channel: any ApplicationContextChannel

  public init(channel: any ApplicationContextChannel) {
    self.channel = channel
  }

  public func send(_ names: WatchTemplateNames) {
    channel.update(names.userInfo)
  }
}
