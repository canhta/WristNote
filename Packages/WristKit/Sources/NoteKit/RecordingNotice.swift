import Foundation

/// What the Wearer tells the people around them about a Recording: a start
/// sound they can turn off, and a one-time explanation of their responsibility
/// to say they are recording. Both are kept on the Watch, where Recordings
/// start.
public enum RecordingNotice {
  public static let startSoundKey = "playsStartSound"
  public static let etiquetteKey = "etiquetteExplained"

  /// Whether a Recording in a Mode that gives notice plays its start sound.
  /// On until the Wearer turns it off.
  public static func playsStartSound(in defaults: UserDefaults = .standard) -> Bool {
    defaults.object(forKey: startSoundKey) as? Bool ?? true
  }

  public static func setPlaysStartSound(_ plays: Bool, in defaults: UserDefaults = .standard) {
    defaults.set(plays, forKey: startSoundKey)
  }

  /// Whether the Wearer is owed the explanation before a Recording in `mode`:
  /// once, and not for a memo, which is the Wearer alone. `auto` is not known
  /// to be a memo, so it counts.
  public static func explainsEtiquette(before mode: Mode, in defaults: UserDefaults = .standard)
    -> Bool
  {
    mode != .memo && !defaults.bool(forKey: etiquetteKey)
  }

  /// The Wearer has read the explanation: it is not shown again.
  public static func acknowledgeEtiquette(in defaults: UserDefaults = .standard) {
    defaults.set(true, forKey: etiquetteKey)
  }
}
