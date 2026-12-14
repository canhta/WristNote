import Foundation

/// The Watch's on-disk home for Chunks that the iPhone has not yet
/// acknowledged. Paths depend only on Note ID and sequence, so an
/// acknowledgement still finds its file after the app relaunches.
public struct ChunkStore: Sendable {
  public let directory: URL

  public init(directory: URL) {
    self.directory = directory
  }

  /// `Application Support/Chunks` in the app's container.
  public static func applicationSupport() throws -> ChunkStore {
    let base = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    return ChunkStore(directory: base.appending(path: "Chunks", directoryHint: .isDirectory))
  }

  public func fileURL(noteID: UUID, sequence: Int) -> URL {
    directory
      .appending(path: noteID.uuidString, directoryHint: .isDirectory)
      .appending(path: "\(sequence).m4a", directoryHint: .notDirectory)
  }

  /// The receiver has the Chunk: its audio may now leave the Watch.
  public func acknowledge(noteID: UUID, sequence: Int) throws {
    let url = fileURL(noteID: noteID, sequence: sequence)
    guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return }
    try FileManager.default.removeItem(at: url)
  }

  func prepareFile(noteID: UUID, sequence: Int) throws -> URL {
    let url = fileURL(noteID: noteID, sequence: sequence)
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    return url
  }
}
