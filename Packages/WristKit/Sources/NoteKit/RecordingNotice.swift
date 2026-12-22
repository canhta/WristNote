import Foundation

/// What the Wearer tells the people around them about a Recording: a start
/// sound they can turn off, and a one-time explanation of their responsibility
/// to say they are recording. Each device keeps both; the acknowledgement
/// the Wearer gives on the iPhone is sent to the Watch, so it is given once.
public enum RecordingNotice {
  public static let startSoundKey = "playsStartSound"
  public static let etiquetteKey = "etiquetteExplained"

  /// Whether a Recording in a Mode that gives notice plays its start sound.
  /// On until the Wearer turns it off.
  public static func playsStartSound(in defaults: UserDefaults = .standard) -> Bool {
    defaults.object(forKey: startSoundKey) as? Bool ?? true
  }

  /// Whether a Recording in `mode` plays the start sound: only a Mode that
  /// gives notice, and only while the sound is on.
  public static func playsStartSound(during mode: Mode, in defaults: UserDefaults = .standard)
    -> Bool
  {
    mode.givesStartNotice && playsStartSound(in: defaults)
  }

  public static func setPlaysStartSound(_ plays: Bool, in defaults: UserDefaults = .standard) {
    defaults.set(plays, forKey: startSoundKey)
  }

  /// Whether the Wearer is owed the explanation over a Recording in `mode`:
  /// until they acknowledge it, and not for a memo, which is the Wearer
  /// alone. `auto` is not known to be a memo, so it counts.
  public static func explainsEtiquette(during mode: Mode, in defaults: UserDefaults = .standard)
    -> Bool
  {
    mode != .memo && !isEtiquetteAcknowledged(in: defaults)
  }

  /// Whether the Wearer has acknowledged the explanation on this device.
  public static func isEtiquetteAcknowledged(in defaults: UserDefaults = .standard) -> Bool {
    defaults.bool(forKey: etiquetteKey)
  }

  /// The Wearer has read the explanation: it is not shown again.
  public static func acknowledgeEtiquette(in defaults: UserDefaults = .standard) {
    defaults.set(true, forKey: etiquetteKey)
  }
}
