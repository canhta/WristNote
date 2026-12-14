import Foundation

/// Where the iPhone keeps received Chunks and reassembled Recording audio.
enum PhoneStorage {
  static func applicationSupport() throws -> URL {
    try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
  }

  static func chunks() throws -> URL {
    try applicationSupport().appending(path: "Chunks", directoryHint: .isDirectory)
  }

  static func audio() throws -> URL {
    try applicationSupport().appending(path: "Audio", directoryHint: .isDirectory)
  }
}
