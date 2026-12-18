import CryptoKit
import Foundation

/// The hex SHA-256 of `parts`, each length-prefixed so that two different
/// lists of parts never join into the same text.
func sha256Hex(_ parts: [Data]) -> String {
  var hash = SHA256()
  for part in parts {
    hash.update(data: Data("\(part.count):".utf8))
    hash.update(data: part)
  }
  return hash.finalize().map { String(format: "%02x", $0) }.joined()
}

func sha256Hex(_ parts: [String]) -> String { sha256Hex(parts.map { Data($0.utf8) }) }

/// The judge's verdicts, kept so that a pair is judged once: in memory for
/// every judge of a run (both sides of a compare, every run, the calibration),
/// and, when `directory` is set, on disk across runs, one file per verdict
/// named by the SHA-256 of the judge model, prompt, schema, reasoning effort
/// and the pair. The directory lives outside the repository
/// (`defaultDirectory`), and a golden run sets none: its verdicts are not kept.
/// A write that fails costs the run nothing but the saving.
public actor VerdictCache {
  private let directory: URL?
  private let fresh: Bool
  private let ledger: CostLedger
  private var verdicts: [String: Data] = [:]

  /// `fresh` (`--fresh`) skips every read: the judge is asked again and its
  /// verdict replaces the kept one.
  public init(ledger: CostLedger, directory: URL? = nil, fresh: Bool = false) {
    self.ledger = ledger
    self.directory = directory
    self.fresh = fresh
  }

  public static var defaultDirectory: URL {
    FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
      .appending(path: "WristNoteEval", directoryHint: .isDirectory)
      .appending(path: "judge", directoryHint: .isDirectory)
  }

  /// The verdict kept under `key`, counted as a reuse.
  func verdict<Value: Decodable & Sendable>(for key: String) async -> Value? {
    guard !fresh else { return nil }
    let data = verdicts[key] ?? directory.flatMap { try? Data(contentsOf: $0.appending(path: key)) }
    guard let data, let value = try? JSONDecoder().decode(Value.self, from: data) else {
      return nil
    }
    await ledger.recordReusedVerdict()
    return value
  }

  /// Keeps a verdict the judge was paid for.
  func store<Value: Encodable & Sendable>(_ value: Value, for key: String) async {
    await ledger.recordPaidVerdict()
    guard let data = try? JSONEncoder().encode(value) else { return }
    verdicts[key] = data
    guard let directory else { return }
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try? data.write(to: directory.appending(path: key), options: .atomic)
  }
}
