import Foundation
import NoteKit
import UserNotifications

/// The notifications about a Note: that it is ready, that it waits or failed,
/// and that its to-dos did not reach a Destination; their buttons; and the
/// words each says (docs/research/apple-hig.md, "Notifications, Reminders and
/// Live Activities"). Tapping one opens its Note, so no button merely opens
/// it. On Apple Watch, Double Tap presses the first button that is not
/// destructive.
public enum NoteNotification {
  public static let readyCategory = "noteReady"
  public static let waitingCategory = "noteWaiting"
  public static let deliveryFailedCategory = "noteDeliveryFailed"
  public static let retryActionIdentifier = "retry"
  private static let deliverActionPrefix = "deliver."
  private static let setupPrefix = "setup."

  /// The category of a Note the Wearer unblocks with `remedy`, its one button.
  public static func setupCategory(_ remedy: SetupRemedy) -> String {
    setupPrefix + remedy.rawValue
  }

  /// The action identifier of the button that opens `remedy`.
  public static func setupActionIdentifier(_ remedy: SetupRemedy) -> String {
    setupPrefix + remedy.rawValue
  }

  /// The remedy a pressed button opens; nil for any other button.
  public static func remedy(ofAction identifier: String) -> SetupRemedy? {
    guard identifier.hasPrefix(setupPrefix) else { return nil }
    return SetupRemedy(rawValue: String(identifier.dropFirst(setupPrefix.count)))
  }

  /// A button that delivers the Note to one Destination, such as "Add to
  /// Reminders".
  public struct DeliverButton: Hashable, Sendable {
    public let destination: DestinationID
    public let title: String

    public init(destination: DestinationID, title: String) {
      self.destination = destination
      self.title = title
    }
  }

  /// The action identifier of the button that delivers to a Destination.
  public static func deliverActionIdentifier(_ destination: DestinationID) -> String {
    deliverActionPrefix + destination.rawValue
  }

  /// The Destination a pressed button delivers to; nil for any other button.
  public static func destination(ofAction identifier: String) -> DestinationID? {
    guard identifier.hasPrefix(deliverActionPrefix) else { return nil }
    let name = identifier.dropFirst(deliverActionPrefix.count)
    return name.isEmpty ? nil : DestinationID(String(name))
  }

  // Registered on the iPhone, which posts the notifications.
  #if !os(watchOS)
    /// The categories to register with the notification center. A deliver
    /// button and Retry run in the background on the iPhone, where the
    /// Destinations and the audio live; a remedy opens the app. The button
    /// Double Tap should press comes first; Off leaves the ready notification
    /// with no buttons.
    public static func categories(
      for choice: NoteReadyDoubleTap, offering buttons: [DeliverButton], locale: Locale = .current
    ) -> Set<UNNotificationCategory> {
      let deliver = buttons.map {
        UNNotificationAction(
          identifier: deliverActionIdentifier($0.destination), title: $0.title, options: [])
      }
      let ready: [UNNotificationAction]
      switch choice {
      case .off:
        ready = []
      case .deliver(let destination):
        let chosen = deliver.filter { $0.identifier == deliverActionIdentifier(destination) }
        ready = chosen + deliver.filter { $0.identifier != deliverActionIdentifier(destination) }
      }
      let retry = UNNotificationAction(
        identifier: retryActionIdentifier, title: words("Retry", locale), options: [])
      let setup = SetupRemedy.allCases.map { remedy in
        category(
          setupCategory(remedy),
          [
            UNNotificationAction(
              identifier: setupActionIdentifier(remedy), title: remedy.title(in: locale),
              options: [.foreground])
          ], hidden: words("A Note is waiting.", locale))
      }
      let tryAgain = buttons.map {
        UNNotificationAction(
          identifier: deliverActionIdentifier($0.destination), title: words("Try Again", locale),
          options: [])
      }
      return Set(
        [
          category(readyCategory, ready, hidden: words("A Note is ready.", locale)),
          category(waitingCategory, [retry], hidden: words("A Note is waiting.", locale)),
          category(
            deliveryFailedCategory, tryAgain,
            hidden: words("A Note’s to-dos weren’t added.", locale)),
        ] + setup)
    }

    private static func category(
      _ identifier: String, _ actions: [UNNotificationAction], hidden: String
    ) -> UNNotificationCategory {
      UNNotificationCategory(
        identifier: identifier, actions: actions, intentIdentifiers: [],
        hiddenPreviewsBodyPlaceholder: hidden, options: [])
    }
  #endif

  private static func words(_ key: String.LocalizationValue, _ locale: Locale) -> String {
    localized(key, table: "Destinations", in: locale)
  }
}

/// Why a Note that is not ready notifies the Wearer.
public enum NoteWait: Hashable, Sendable {
  /// The Engine can't run: why, in one sentence, and what the Wearer does.
  case blocked(String, remedy: SetupRemedy)
  /// Making the Note failed; `retries` when it is tried again on its own.
  case problem(NoteProblem, retries: Bool)
}

/// What one notification about a Note says, built apart from the
/// notification center so each case is tested. Every one is active: none is
/// happening now or within the hour, so none is Time Sensitive.
public struct NoteNotificationContent: Hashable, Sendable {
  public let identifier: String
  public let noteID: UUID
  public let title: String
  public let subtitle: String
  public let body: String
  public let categoryIdentifier: String
  /// Higher for a Note with Commitments, so the summary features it.
  public let relevanceScore: Double

  /// The request to add, whose identifier replaces an earlier one of the
  /// same Note and kind.
  public var request: UNNotificationRequest {
    let content = UNMutableNotificationContent()
    content.title = title
    content.subtitle = subtitle
    content.body = body
    content.sound = .default
    content.categoryIdentifier = categoryIdentifier
    content.interruptionLevel = .active
    content.relevanceScore = relevanceScore
    content.targetContentIdentifier = noteID.uuidString
    content.userInfo = ["noteID": noteID.uuidString]
    return UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
  }

  /// The identifier of the notification that a Note waits or failed.
  public static func waitingIdentifier(_ noteID: UUID) -> String {
    "waiting.\(noteID.uuidString)"
  }

  /// The identifier of the notification that a Note's to-dos did not reach
  /// a Destination.
  public static func deliveryFailedIdentifier(_ noteID: UUID) -> String {
    "deliveryFailed.\(noteID.uuidString)"
  }

  /// A Note is ready: its title, its Mode and time, and what the Wearer owes,
  /// or its one-liner. With Note text off, the title is generic too, since
  /// the Watch's short look always shows it.
  public static func ready(
    _ note: Delivery, showsNoteText: Bool, now: Date = .now, calendar: Calendar = .current,
    locale: Locale = .current
  ) -> NoteNotificationContent {
    let commitments = note.items.filter { $0.kind == .commitment && !$0.isDone }
    let title =
      showsNoteText && !note.title.isEmpty
      ? note.title : words("Note Ready", locale)
    let body: String
    if !showsNoteText {
      body =
        commitments.isEmpty
        ? words("Your Note is ready.", locale)
        : words("Your Note has \(commitments.count) Commitments.", locale)
    } else if !commitments.isEmpty {
      let list = commitments.map { commitment in
        guard let due = commitment.due else { return commitment.toDoTitle }
        let day = dueText(
          due, hasTime: commitment.dueHasTime, now: now, calendar: calendar,
          locale: locale)
        return words("\(commitment.toDoTitle) by \(day)", locale)
      }
      body = words(
        "\(commitments.count) Commitments: \(list.formatted(.list(type: .and, width: .narrow).locale(locale)))",
        locale)
    } else if !note.oneLiner.isEmpty {
      body = note.oneLiner
    } else {
      body = words("Your Note is ready.", locale)
    }
    return NoteNotificationContent(
      identifier: note.noteID.uuidString, noteID: note.noteID, title: title,
      subtitle: subtitle(note.mode, note.recordedAt, now: now, calendar: calendar, locale: locale),
      body: body, categoryIdentifier: NoteNotification.readyCategory,
      relevanceScore: commitments.isEmpty ? 0.5 : 1)
  }

  /// A Note waits for the Wearer or a retry, or failed. It says why and that
  /// the Recording is safe, and offers the remedy or Retry.
  public static func waiting(
    noteID: UUID, mode: Mode, recordedAt: Date, because wait: NoteWait, now: Date = .now,
    calendar: Calendar = .current, locale: Locale = .current
  ) -> NoteNotificationContent {
    let title: String
    let body: String
    let category: String
    switch wait {
    case .blocked(let why, let remedy):
      title = words("Note Waiting", locale)
      body = words("\(why) Your Recording is safe.", locale)
      category = NoteNotification.setupCategory(remedy)
    case .problem(let problem, let retries):
      let why = problem.wearerText(in: locale)
      title = retries ? words("Note Waiting", locale) : words("Note Not Written", locale)
      body =
        retries
        ? words(
          "\(why) WristNote will retry. Your Recording is safe.", locale)
        : words("\(why) Your Recording is safe.", locale)
      // The key OpenAI just refused is saved.
      category =
        problem.remedy(keySaved: true).map(NoteNotification.setupCategory)
        ?? NoteNotification.waitingCategory
    }
    return NoteNotificationContent(
      identifier: waitingIdentifier(noteID), noteID: noteID, title: title,
      subtitle: subtitle(mode, recordedAt, now: now, calendar: calendar, locale: locale),
      body: body, categoryIdentifier: category, relevanceScore: 0.8)
  }

  /// A Note's to-dos did not reach Reminders when the Wearer was not in the
  /// app to see it, offering Try Again.
  public static func deliveryFailed(
    _ note: Delivery, showsNoteText: Bool, now: Date = .now, calendar: Calendar = .current,
    locale: Locale = .current
  ) -> NoteNotificationContent {
    let body =
      showsNoteText && !note.title.isEmpty
      ? words("The to-dos from “\(note.title)” aren’t in Reminders yet.", locale)
      : words("The to-dos from a Note aren’t in Reminders yet.", locale)
    return NoteNotificationContent(
      identifier: deliveryFailedIdentifier(note.noteID), noteID: note.noteID,
      title: words("Couldn’t Add to Reminders", locale),
      subtitle: subtitle(note.mode, note.recordedAt, now: now, calendar: calendar, locale: locale),
      body: body, categoryIdentifier: NoteNotification.deliveryFailedCategory,
      relevanceScore: 0.8)
  }

  /// The Mode and when it was recorded: the time today, else the day too.
  private static func subtitle(
    _ mode: Mode, _ recordedAt: Date, now: Date, calendar: Calendar, locale: Locale
  ) -> String {
    var style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale)
    style.timeZone = calendar.timeZone
    let today = calendar.isDate(recordedAt, inSameDayAs: now)
    if !today {
      style = style.weekday(.abbreviated).month(.abbreviated).day()
    }
    let when = recordedAt.formatted(style)
    guard let name = mode.wearerName(in: locale) else { return when }
    return today ? words("\(name) at \(when)", locale) : words("\(name) on \(when)", locale)
  }

  /// A due day as a short weekday within the week ahead, else a short date;
  /// with its time when one was said.
  private static func dueText(
    _ due: Date, hasTime: Bool, now: Date, calendar: Calendar, locale: Locale
  ) -> String {
    let withinWeek =
      due >= calendar.startOfDay(for: now)
      && due < calendar.startOfDay(for: now).addingTimeInterval(7 * 24 * 3600)
    var style = Date.FormatStyle(locale: locale)
    style.timeZone = calendar.timeZone
    style = withinWeek ? style.weekday(.abbreviated) : style.day().month(.abbreviated)
    if hasTime { style = style.hour().minute() }
    return due.formatted(style)
  }

  private static func words(_ key: String.LocalizationValue, _ locale: Locale) -> String {
    localized(key, table: "Destinations", in: locale)
  }
}

/// The Wearer's choice whether notifications show a Note's title and text.
/// On by default; off, they say only that a Note is ready, waits or failed.
public struct NotificationSettings: Sendable {
  private static let showsNoteTextKey = "notifications.showsNoteText"
  private let suiteName: String?

  public init(suiteName: String? = nil) {
    self.suiteName = suiteName
  }

  private var defaults: UserDefaults {
    suiteName.flatMap(UserDefaults.init(suiteName:)) ?? .standard
  }

  public var showsNoteText: Bool {
    get { defaults.object(forKey: Self.showsNoteTextKey) as? Bool ?? true }
    nonmutating set { defaults.set(newValue, forKey: Self.showsNoteTextKey) }
  }
}
