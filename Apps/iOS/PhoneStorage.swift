import Foundation
import NoteKit

/// Where the iPhone keeps the Note store, received Chunks and reassembled
/// Recording audio. Every folder is created file-protected (`StoragePolicy`).
enum PhoneStorage {
  static func applicationSupport() throws -> URL {
    try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
  }

  static func store() throws -> URL {
    try protectedFolder("Store")
  }

  static func chunks() throws -> URL {
    try protectedFolder("Chunks")
  }

  static func audio() throws -> URL {
    try protectedFolder("Audio")
  }

  private static func protectedFolder(_ name: String) throws -> URL {
    let url = try applicationSupport().appending(path: name, directoryHint: .isDirectory)
    try StoragePolicy.createProtectedDirectory(at: url)
    return url
  }
}
