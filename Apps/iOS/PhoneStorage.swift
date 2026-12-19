import Foundation
import NoteKit

/// Where the iPhone keeps the Note store, received Chunks, Recordings made on
/// the iPhone, reassembled Recording audio, Engine uploads and kept Engine
/// replies. Every folder is
/// created file-protected (`StoragePolicy`).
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

  /// Recordings made on this iPhone, as Chunks the Recorder keeps until the
  /// pipeline has them.
  static func recordings() throws -> URL {
    try protectedFolder("Recordings")
  }

  /// Imported audio files, as Chunks the Recorder keeps until the pipeline
  /// has them.
  static func imports() throws -> URL {
    try protectedFolder("Imports")
  }

  static func audio() throws -> URL {
    try protectedFolder("Audio")
  }

  /// Engine request bodies, such as Segment audio, waiting for a background
  /// upload.
  static func uploads() throws -> URL {
    try protectedFolder("Uploads")
  }

  /// Engine replies that arrived after the app was quit, one folder per Note,
  /// kept until the Note is deleted or its retention ends, a day at most, so
  /// the Note's next run reuses them instead of paying for them again.
  static func replies() throws -> URL {
    try protectedFolder("Replies")
  }

  private static func protectedFolder(_ name: String) throws -> URL {
    let url = try applicationSupport().appending(path: name, directoryHint: .isDirectory)
    try StoragePolicy.createProtectedDirectory(at: url)
    return url
  }
}
