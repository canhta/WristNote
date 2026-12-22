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
/// Each take is one run of the fixture. With the judge on, the cassette also
/// keeps every judge verdict its scoring needs, so a replay scores judged
/// matching and the question check offline. Cassettes of the dev set only:
/// the golden set is never recorded (ADR-0008).
public struct Cassette: Codable, Hashable, Sendable {
  /// The only schema Eval reads.
  public static let currentSchema = 2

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
  /// The Marks the Engine was given, when the fixture has Marks with speech
  /// around them: the Segments a flag may draw on, which scoring needs and
  /// only the audio can tell.
  public let markContexts: [MarkContext]?
  /// The judge's verdicts on this fixture, or `nil` when it was recorded
  /// with `--no-judge` and scores by the keyword rule.
  public let verdicts: VerdictBook?

  /// The cassette of one fixture from its results in every run, in run
  /// order, with the verdicts `book` holds for it.
  public init(
    fixture: String, gold: GoldNote, durationMilliseconds: Int, results: [FixtureResult],
    verdicts book: VerdictBook? = nil
  ) {
    schema = Self.currentSchema
    self.fixture = fixture
    self.gold = gold
    self.durationMilliseconds = durationMilliseconds
    let scored = results.compactMap(\.scored)
    markContexts = results.compactMap(\.scored?.markContexts).first.flatMap {
      $0.isEmpty ? nil : $0
    }
    verdicts = book?.verdicts(
      for: gold, drafts: scored.flatMap { [$0.draft, $0.referenceDraft] },
      made: scored.map(\.draft))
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
  func results(configuration: ModelConfiguration) throws -> [FixtureResult] {
    let reference = Evaluation.referenceSegments(
      gold.transcript, durationMilliseconds: durationMilliseconds)
    return try takes.map { take in
      let elapsed = Duration.milliseconds(take.elapsedMilliseconds)
      switch take.outcome {
      case .failed(let error):
        return FixtureResult(
          name: fixture, mode: gold.mode, language: gold.language, condition: gold.condition,
          outcome: .failed(error), elapsed: elapsed)
      case .recorded(let made, let referenced):
        let referenceDraft = referenced.draft.withSegments(reference)
        return Evaluation.result(
          name: fixture, gold: gold, durationMilliseconds: durationMilliseconds,
          made: EngineResult(draft: made.draft, usage: made.usage), extracted: nil,
          reference: EngineResult(draft: referenceDraft, usage: referenced.usage),
          judgement: try Judgement.recorded(
            gold: gold, made: made.draft, reference: referenceDraft, book: verdicts),
          marks: markContexts ?? [], elapsed: elapsed, configuration: configuration)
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
      title: title, oneLiner: oneLiner, mode: mode, items: items, segments: segments, flags: flags,
      sections: sections)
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
    let results = try cassettes.map { try $0.results(configuration: configuration) }
    let runs = results.first?.count ?? 0
    if let uneven = zip(cassettes, results).first(where: { $0.1.count != runs }) {
      throw UnevenTakes(fixture: uneven.0.fixture)
    }
    return EvalReport(
      runs: (0..<runs).map { run in RunReport(results: results.map { $0[run] }) })
  }
}
