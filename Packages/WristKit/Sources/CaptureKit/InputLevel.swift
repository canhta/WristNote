import Foundation

/// How loud the microphone hears the Wearer, from 0 (silence, or quieter than
/// `floorDecibels`) to 1 (full scale): the RMS of a buffer in dBFS, mapped
/// linearly between the floor and 0 dBFS. The Watch draws it as the voice ring.
public enum InputLevel {
  /// Sound at or below this many dBFS reads as silence. Speech at arm's
  /// length sits roughly between -40 and -10 dBFS.
  public static let floorDecibels: Double = -50

  public static func of(_ samples: [Float]) -> Double {
    guard !samples.isEmpty else { return 0 }
    let meanSquare = samples.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(samples.count)
    guard meanSquare > 0 else { return 0 }
    let decibels = 10 * log10(meanSquare)
    return min(max((decibels - floorDecibels) / -floorDecibels, 0), 1)
  }
}
