import Foundation

/// How the iPhone protects stored Notes, audio and received Chunks at rest.
///
/// The class is "until first user authentication", not "complete": the
/// pipeline has to store Chunks, reassemble audio and write Notes while the
/// iPhone is locked in a pocket, so a class that locks files on every lock
/// would stop Notes arriving. Files are still encrypted until the Wearer
/// unlocks the iPhone once after a restart.
public enum StoragePolicy {
  public static let fileProtection = FileProtectionType.completeUntilFirstUserAuthentication

  /// Sets the protection class of one file or folder.
  public static func protect(_ url: URL) throws {
    try FileManager.default.setAttributes(
      [.protectionKey: fileProtection], ofItemAtPath: url.path(percentEncoded: false))
  }

  /// Creates a folder, and any missing parents, with every new folder protected.
  public static func createProtectedDirectory(at url: URL) throws {
    let fileManager = FileManager.default
    if fileManager.fileExists(atPath: url.path(percentEncoded: false)) {
      try protect(url)
      return
    }
    try createProtectedDirectory(at: url.deletingLastPathComponent())
    try fileManager.createDirectory(
      at: url, withIntermediateDirectories: false,
      attributes: [.protectionKey: fileProtection])
  }

  /// Protects a folder and everything inside it, such as a database folder
  /// whose journal files SQLite creates on its own.
  public static func protectContents(of directory: URL) throws {
    try protect(directory)
    let contents = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil)
    while let url = contents?.nextObject() as? URL { try protect(url) }
  }
}
