import Foundation
import os

/// How the iPhone protects stored Notes, audio and received Chunks at rest.
///
/// The class is "until first user authentication", not "complete": the
/// pipeline has to store Chunks, reassemble audio and write Notes while the
/// iPhone is locked in a pocket, so a class that locks files on every lock
/// would stop Notes arriving. Files are still encrypted until the Wearer
/// unlocks the iPhone once after a restart.
public enum StoragePolicy {
  public static let fileProtection = FileProtectionType.completeUntilFirstUserAuthentication
  private static let logger = Logger(category: "StoragePolicy")

  /// Sets the protection class of one file or folder. A volume that refuses
  /// the class leaves the item in the class it has instead of failing
  /// whatever is being stored: a received Chunk is kept and acknowledged
  /// either way. On the iPhone the class is always applied. A missing item
  /// still throws.
  public static func protect(_ url: URL) throws {
    do {
      try FileManager.default.setAttributes(
        [.protectionKey: fileProtection], ofItemAtPath: url.path(percentEncoded: false))
    } catch let error as NSError where refusesProtection(error) {
      let code = (error.userInfo[NSUnderlyingErrorKey] as? NSError)?.code ?? error.code
      logger.error("The volume refused the protection class: POSIX error \(code, privacy: .public)")
    }
  }

  /// True when setting a protection class failed because the volume does
  /// not take that class (EINVAL, ENOTSUP), as on some Mac volumes, rather
  /// than because the item is missing or unwritable.
  static func refusesProtection(_ error: NSError) -> Bool {
    guard let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError,
      underlying.domain == NSPOSIXErrorDomain
    else { return false }
    return underlying.code == Int(EINVAL) || underlying.code == Int(ENOTSUP)
  }

  /// Creates a folder, and any missing parents, with every new folder protected.
  public static func createProtectedDirectory(at url: URL) throws {
    let fileManager = FileManager.default
    if fileManager.fileExists(atPath: url.path(percentEncoded: false)) {
      try protect(url)
      return
    }
    try createProtectedDirectory(at: url.deletingLastPathComponent())
    try fileManager.createDirectory(at: url, withIntermediateDirectories: false)
    try protect(url)
  }

  /// Protects a folder and everything inside it, such as a database folder
  /// whose journal files SQLite creates on its own.
  public static func protectContents(of directory: URL) throws {
    try protect(directory)
    let contents = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil)
    while let url = contents?.nextObject() as? URL { try protect(url) }
  }
}
