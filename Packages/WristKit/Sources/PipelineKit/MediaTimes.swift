import Foundation

/// The creation and modification times an MPEG-4 audio file carries in its
/// movie, track and media headers (ISO/IEC 14496-12 `mvhd`, `tkhd`, `mdhd`).
/// They are the only bytes that differ when the same samples are written
/// twice, so clearing them makes a Segment's file depend on its audio alone.
/// Decoders do not read them.
enum MediaTimes {
  /// Boxes that only hold other boxes, on the way to the headers.
  private static let containers: Set<String> = ["moov", "trak", "mdia"]
  private static let headers: Set<String> = ["mvhd", "tkhd", "mdhd"]

  /// Sets every creation and modification time in the file at `url` to zero.
  static func clear(in url: URL) throws {
    var data = try Data(contentsOf: url)
    clear(in: &data, from: data.startIndex, to: data.endIndex)
    try data.write(to: url)
  }

  private static func clear(in data: inout Data, from start: Int, to end: Int) {
    var offset = start
    while offset + 8 <= end {
      var size = Int(integer(in: data, at: offset, bytes: 4))
      var header = 8
      if size == 1, offset + 16 <= end {
        size = Int(integer(in: data, at: offset + 8, bytes: 8))
        header = 16
      } else if size == 0 {
        size = end - offset
      }
      guard size >= header, offset + size <= end else { return }
      let type = String(decoding: data[(offset + 4)..<(offset + 8)], as: UTF8.self)
      let payload = offset + header
      if containers.contains(type) {
        clear(in: &data, from: payload, to: offset + size)
      } else if headers.contains(type), payload < offset + size {
        // Version 0 holds 32-bit times, version 1 64-bit ones, after the
        // version and flags.
        let width = data[payload] == 1 ? 8 : 4
        if payload + 4 + 2 * width <= offset + size {
          data.resetBytes(in: (payload + 4)..<(payload + 4 + 2 * width))
        }
      }
      offset += size
    }
  }

  private static func integer(in data: Data, at offset: Int, bytes: Int) -> UInt64 {
    data[offset..<(offset + bytes)].reduce(0) { $0 << 8 | UInt64($1) }
  }
}
