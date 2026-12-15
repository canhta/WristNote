import Foundation

/// Stands in for a file the Watch cannot write, such as on a full disk: a
/// folder at the path that can be neither replaced nor removed, so writing a
/// file there fails until `clear()` is called.
struct BlockedPath {
  let url: URL
  private var locked: URL { url.appending(path: "locked") }

  init(_ url: URL) throws {
    self.url = url
    try FileManager.default.createDirectory(
      at: url.appending(path: "locked"), withIntermediateDirectories: true)
    try Data("x".utf8).write(to: url.appending(path: "locked/file"))
    try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: locked.path)
  }

  /// Lets the path be written again.
  func clear() throws {
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: locked.path)
    try FileManager.default.removeItem(at: url)
  }
}
