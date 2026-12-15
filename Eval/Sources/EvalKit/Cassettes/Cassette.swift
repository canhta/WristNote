import EngineKit
import Foundation
import NoteKit

/// What one Engine call returned: the Note draft (its Segments are the
/// transcription) and what the call used.
public struct RecordedResult: Codable, Hashable, Sendable {
  public let draft: NoteDraft
  public let usage: Usage
}

/// The Engine's responses for one fixture, recorded once so Eval can score
/// them again offline (ADR-0009): no network, no key, no audio. It carries the
/// gold Note it was scored against, so a later edit to a fixture does not
/// move a cassette's scores: only a change to the scorer does.
///
/// Each take is one run of the fixture. Cassettes of the dev set only: the
/// golden set is never recorded (ADR-0008).
public struct Cassette: Codable, Hashable, Sendable {
  /// The only schema Eval reads.
  public static let currentSchema = 1

  public enum Outcome: Codable, Hashable, Sendable {
    /// The Note made from the audio, and the Note extracted from the
    /// reference transcript. The latter's Segments are the reference
    /// transcript itself, so they are not kept.
    case recorded(made: RecordedResult, reference: RecordedResult)
    case failed(error: String)
  }

  public struct Take: Codable, Hashable, Sendable {
    /// How long making the Note from the audio took.
    public let elapsedMilliseconds: Int
    public let outcome: Outcome
  }

  public let schema: Int
  public let fixture: String
  public let durationMilliseconds: Int
  public let gold: GoldNote
  public let takes: [Take]

  /// The cassette of one fixture from its results in every run, in run order.
  public init(
    fixture: String, gold: GoldNote, durationMilliseconds: Int, results: [FixtureResult]
  ) {
    schema = Self.currentSchema
    self.fixture = fixture
    self.gold = gold
    self.durationMilliseconds = durationMilliseconds
    takes = results.map { result in
      let seconds = Double(result.elapsed.components.seconds)
      let elapsed = Int(
        ((seconds + Double(result.elapsed.components.attoseconds) / 1e18) * 1000).rounded())
      switch result.outcome {
      case .failed(let error):
        return Take(elapsedMilliseconds: elapsed, outcome: .failed(error: error))
      case .scored(let scored):
        return Take(
          elapsedMilliseconds: elapsed,
          outcome: .recorded(
            made: RecordedResult(draft: scored.draft, usage: scored.usage),
            reference: RecordedResult(
              draft: scored.referenceDraft.withSegments([]), usage: scored.referenceUsage)))
      }
    }
  }

  public static let fileExtension = "json"

  public var fileName: String { "\(fixture).\(Self.fileExtension)" }

  /// This cassette's fixture scored again, one result per take.
  func results(configuration: ModelConfiguration) -> [FixtureResult] {
    let reference = Evaluation.referenceSegments(
      gold.transcript, durationMilliseconds: durationMilliseconds)
    return takes.map { take in
      let elapsed = Duration.milliseconds(take.elapsedMilliseconds)
      switch take.outcome {
      case .failed(let error):
        return FixtureResult(
          name: fixture, language: gold.language, outcome: .failed(error), elapsed: elapsed)
      case .recorded(let made, let referenced):
        return Evaluation.result(
          name: fixture, gold: gold, durationMilliseconds: durationMilliseconds,
          made: EngineResult(draft: made.draft, usage: made.usage),
          reference: EngineResult(
            draft: referenced.draft.withSegments(reference), usage: referenced.usage),
          elapsed: elapsed, configuration: configuration)
      }
    }
  }

  /// Writes the cassette into `folder`, compactly, and returns the file.
  @discardableResult
  public func write(into folder: URL) throws -> URL {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appending(path: fileName)
    try Self.encoder.encode(self).write(to: file, options: .atomic)
    return file
  }

  /// The cassette in `file`. Throws when it is not schema 1.
  public static func load(_ file: URL) throws -> Cassette {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let cassette = try decoder.decode(Cassette.self, from: Data(contentsOf: file))
    guard cassette.schema == currentSchema else {
      throw UnsupportedSchema(file: file.lastPathComponent, schema: cassette.schema)
    }
    return cassette
  }

  /// Every cassette in `folder`, by fixture name.
  public static func load(folder: URL) throws -> [Cassette] {
    let files =
      (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))
      ?? []
    return try files.filter { $0.pathExtension == fileExtension }
      .sorted { $0.lastPathComponent < $1.lastPathComponent }
      .map(load)
  }

  private static var encoder: JSONEncoder {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return encoder
  }

  public struct UnsupportedSchema: Error, CustomStringConvertible {
    public let file: String
    public let schema: Int
    public var description: String {
      "cassette \(file) has schema \(schema); Eval reads schema \(Cassette.currentSchema). Record it again with `eval record`"
    }
  }
}

extension NoteDraft {
  /// This draft drawn from other Segments.
  func withSegments(_ segments: [Segment]) -> NoteDraft {
    NoteDraft(
      title: title, oneLiner: oneLiner, mode: mode, items: items, segments: segments, flags: flags)
  }
}

/// Cassettes replayed as a run: scores them offline with the same scorer a
/// live run uses.
public struct Replay: Sendable {
  public let cassettes: [Cassette]
  public let configuration: ModelConfiguration

  public init(cassettes: [Cassette], configuration: ModelConfiguration = .current) {
    self.cassettes = cassettes
    self.configuration = configuration
  }

  /// Not every cassette holds the same number of takes.
  public struct UnevenTakes: Error, CustomStringConvertible {
    public let fixture: String
    public var description: String {
      "cassette \(fixture) holds a different number of takes from the others"
    }
  }

  /// The report: one run per take.
  public func report() throws -> EvalReport {
    let results = cassettes.map { $0.results(configuration: configuration) }
    let runs = results.first?.count ?? 0
    if let uneven = zip(cassettes, results).first(where: { $0.1.count != runs }) {
      throw UnevenTakes(fixture: uneven.0.fixture)
    }
    return EvalReport(
      runs: (0..<runs).map { run in RunReport(results: results.map { $0[run] }) })
  }
}
