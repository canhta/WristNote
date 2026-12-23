import Foundation

/// How long the iPhone keeps a Recording's audio once its Note is made. The
/// audio of a Recording that is still missing Chunks is kept at least until
/// `incompleteRecordingPeriod` after it was recorded, whatever the choice, so
/// the Note can be made whole when they arrive.
public enum AudioRetention: String, CaseIterable, Codable, Hashable, Sendable {
  case deleteAfterProcessing
  case sevenDays
  case keep

  public static let `default` = AudioRetention.sevenDays
  public static let defaultsKey = "audioRetention"
  /// 30 days.
  public static let incompleteRecordingPeriod: TimeInterval = 30 * 24 * 60 * 60

  /// The Wearer's choice, or the default before they make one.
  public static func stored(in defaults: UserDefaults = .standard) -> AudioRetention {
    defaults.string(forKey: defaultsKey).flatMap(AudioRetention.init(rawValue:)) ?? .default
  }

  public func store(in defaults: UserDefaults = .standard) {
    defaults.set(rawValue, forKey: Self.defaultsKey)
  }

  /// Whether audio whose Note was made at `processedAt` is due for deletion at `now`.
  public func isExpired(processedAt: Date, now: Date) -> Bool {
    switch self {
    case .deleteAfterProcessing: true
    case .sevenDays: now >= processedAt.addingTimeInterval(7 * 24 * 60 * 60)
    case .keep: false
    }
  }
}
