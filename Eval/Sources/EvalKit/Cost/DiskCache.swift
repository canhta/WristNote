import CryptoKit
import Foundation

/// Eval's reuse of paid answers across runs: the judge's verdicts and the
/// transcripts of live runs, one file each under `directory`, named by the
/// SHA-256 of everything that decides the answer. It lives outside the
/// repository (`defaultDirectory`), so a golden verdict or transcript is never
/// committed. A write that fails costs the run nothing but the saving.
public struct DiskCache: Sendable {
  public let directory: URL
  /// Whether reads are skipped (`--fresh`): the call is paid again and its
  /// answer replaces the cached one.
  public let fresh: Bool

  public init(directory: URL = Self.defaultDirectory, fresh: Bool = false) {
    self.directory = directory
    self.fresh = fresh
  }

  public static var defaultDirectory: URL {
    FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
      .appending(path: "WristNoteEval", directoryHint: .isDirectory)
  }

  /// The hex SHA-256 of `parts`, each length-prefixed so that two different
  /// lists of parts never join into the same text.
  public static func digest(_ parts: [Data]) -> String {
    var hash = SHA256()
    for part in parts {
      hash.update(data: Data("\(part.count):".utf8))
      hash.update(data: part)
    }
    return hash.finalize().map { String(format: "%02x", $0) }.joined()
  }

  public static func digest(_ parts: [String]) -> String { digest(parts.map { Data($0.utf8) }) }

  /// What `namespace` holds under `key`; `nil` for a miss, and always for a
  /// fresh cache.
  func read(_ key: String, in namespace: String) -> Data? {
    guard !fresh else { return nil }
    return try? Data(contentsOf: file(key, in: namespace))
  }

  func write(_ data: Data, key: String, in namespace: String) {
    let file = file(key, in: namespace)
    try? FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? data.write(to: file, options: .atomic)
  }

  private func file(_ key: String, in namespace: String) -> URL {
    directory.appending(path: namespace, directoryHint: .isDirectory).appending(path: key)
  }
}

/// The judge's verdicts on disk (`DiskCache`, namespace `judge`).
public struct VerdictCache: Sendable {
  private let cache: DiskCache
  private let ledger: CostLedger

  public init(cache: DiskCache, ledger: CostLedger) {
    self.cache = cache
    self.ledger = ledger
  }

  /// The verdict stored under `key`, counted as a reuse.
  func verdict<Value: Decodable>(for key: String) async -> Value? {
    guard let data = cache.read(key, in: "judge"),
      let value = try? JSONDecoder().decode(Value.self, from: data)
    else { return nil }
    await ledger.recordReusedVerdict()
    return value
  }

  func store<Value: Encodable>(_ value: Value, for key: String) {
    guard let data = try? JSONEncoder().encode(value) else { return }
    cache.write(data, key: key, in: "judge")
  }
}
