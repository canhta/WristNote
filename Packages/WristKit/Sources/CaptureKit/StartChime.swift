import Foundation

/// The start sound's audio: two rising notes, made here as a 16-bit mono WAV
/// so the app needs no sound asset. Each note fades in and out, so it does not
/// click.
public enum StartChime {
  static let sampleRate = 22_050
  static let notes: [(hertz: Double, milliseconds: Int)] = [(880, 140), (1_318.5, 220)]
  static let amplitude = 0.6
  static let fadeMilliseconds = 15

  public static func wavData() -> Data {
    var samples: [Int16] = []
    for note in notes {
      let count = sampleRate * note.milliseconds / 1_000
      let fade = Double(sampleRate * fadeMilliseconds / 1_000)
      for index in 0..<count {
        let envelope = min(1, Double(index) / fade, Double(count - 1 - index) / fade)
        let wave = sin(2 * Double.pi * note.hertz * Double(index) / Double(sampleRate))
        samples.append(Int16(wave * envelope * amplitude * Double(Int16.max)))
      }
    }
    var data = Data()
    func append<T: FixedWidthInteger>(_ value: T) {
      withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }
    let byteCount = UInt32(samples.count * MemoryLayout<Int16>.size)
    data.append(contentsOf: "RIFF".utf8)
    append(36 + byteCount)
    data.append(contentsOf: "WAVEfmt ".utf8)
    append(UInt32(16))
    append(UInt16(1))
    append(UInt16(1))
    append(UInt32(sampleRate))
    append(UInt32(sampleRate * 2))
    append(UInt16(2))
    append(UInt16(16))
    data.append(contentsOf: "data".utf8)
    append(byteCount)
    for sample in samples { append(sample) }
    return data
  }
}
