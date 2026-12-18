import Foundation

/// Where tests put the files and folders they make. Everything lives under one
/// folder of the temp directory that is removed when the test process ends, so
/// a run leaves nothing behind, whether its tests passed, failed or threw. A
/// process that is killed leaves that one folder, named after its process, and
/// no loose entries.
public enum TestScratch {
  private static let root: URL = {
    let root = FileManager.default.temporaryDirectory.appending(
      path: "TestScratch-\(ProcessInfo.processInfo.processIdentifier)-\(UUID().uuidString)",
      directoryHint: .isDirectory)
    try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    atexit {
      try? FileManager.default.removeItem(at: TestScratch.root)
    }
    return root
  }()

  /// A path for `name` that nothing exists at; its folder does, and is not
  /// shared with any other call.
  public static func path(_ name: String = "scratch") -> URL {
    let folder = root.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder.appending(path: name)
  }

  /// A new empty folder named `name`.
  public static func directory(_ name: String = "scratch") throws -> URL {
    let url = path(name)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }
}
