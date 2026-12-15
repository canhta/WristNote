import AVFoundation
import EngineKit
import Foundation
import NoteKit
import PipelineKit

/// Runs an Engine over a folder of fixtures (one folder each, holding
/// `audio.m4a` and `gold.json`) and scores every draft against its gold Note.
public struct Evaluation: Sendable {
  public let fixtures: URL
  public let configuration: ModelConfiguration
  /// Whether each fixture's vocabulary goes to the Engine.
  public let keywords: Bool

  public init(fixtures: URL, configuration: ModelConfiguration, keywords: Bool = true) {
    self.fixtures = fixtures
    self.configuration = configuration
    self.keywords = keywords
  }

  public func run(_ engine: any Engine) async throws -> EvalReport {
    let segmentRoot = FileManager.default.temporaryDirectory
      .appending(path: "eval-segments-\(UUID().uuidString)", directoryHint: .isDirectory)
    var results: [FixtureResult] = []
    for folder in try fixtureFolders() {
      let segmentFolder = segmentRoot.appending(
        path: folder.lastPathComponent, directoryHint: .isDirectory)
      results.append(try await run(engine, on: folder, segmentFolder: segmentFolder))
    }
    if FileManager.default.fileExists(atPath: segmentRoot.path(percentEncoded: false)) {
      try FileManager.default.removeItem(at: segmentRoot)
    }
    return EvalReport(results: results)
  }

  private func fixtureFolders() throws -> [URL] {
    try FileManager.default
      .contentsOfDirectory(at: fixtures, includingPropertiesForKeys: [.isDirectoryKey])
      .filter { FileManager.default.fileExists(atPath: $0.appending(path: "gold.json").path()) }
      .sorted { $0.lastPathComponent < $1.lastPathComponent }
  }

  private func run(
    _ engine: any Engine,
    on folder: URL,
    segmentFolder: URL
  ) async throws -> FixtureResult {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let gold = try decoder.decode(
      GoldNote.self, from: Data(contentsOf: folder.appending(path: "gold.json")))
    let audio = folder.appending(path: "audio.m4a")
    // The fixture goes to the Engine in Segments, as the pipeline sends it.
    let segmented = try Segmenter().segment(audio, into: segmentFolder)
    let input = EngineInput(
      noteID: UUID(),
      segments: segmented.segments,
      durationMilliseconds: try Self.durationMilliseconds(of: audio),
      mode: gold.mode,
      recordedAt: gold.recordedAt,
      timeZone: TimeZone(identifier: gold.timeZone) ?? .gmt,
      vocabulary: keywords ? gold.vocabulary : [],
      eventTitle: gold.eventTitle ?? ""
    )
    let name = folder.lastPathComponent
    let started = ContinuousClock.now
    do {
      let result = try await engine.makeNote(from: input)
      return FixtureResult(
        name: name,
        outcome: .scored(
          Score(draft: result.draft, gold: gold),
          draft: result.draft,
          usage: result.usage,
          cost: configuration.cost(of: result.usage)
        ),
        elapsed: ContinuousClock.now - started
      )
    } catch {
      return FixtureResult(
        name: name, outcome: .failed(String(describing: error)),
        elapsed: ContinuousClock.now - started)
    }
  }

  static func durationMilliseconds(of audio: URL) throws -> Int {
    let file = try AVAudioFile(forReading: audio)
    return Int((Double(file.length) / file.processingFormat.sampleRate * 1000).rounded())
  }
}

/// What one fixture produced.
public struct FixtureResult: Hashable, Sendable {
  public enum Outcome: Hashable, Sendable {
    case scored(Score, draft: NoteDraft, usage: Usage, cost: Decimal?)
    /// The Engine failed; carries the error, never Note content or a key.
    case failed(String)
  }

  public let name: String
  public let outcome: Outcome
  public let elapsed: Duration
}

/// Every fixture's result and the pooled totals.
public struct EvalReport: Hashable, Sendable {
  public let results: [FixtureResult]

  public var scores: [Score] {
    results.compactMap {
      if case .scored(let score, _, _, _) = $0.outcome { score } else { nil }
    }
  }

  public var total: Score { Score.total(scores) }

  /// The kinds of fixture in the run, from the part of each fixture's name
  /// before its first `-` (`memo`, `meeting`, `lecture`), sorted.
  public var groups: [String] {
    Set(results.map { Self.group(of: $0.name) }).sorted()
  }

  /// The pooled score of one kind of fixture.
  public func total(group: String) -> Score {
    Score.total(
      results.compactMap { result in
        guard Self.group(of: result.name) == group,
          case .scored(let score, _, _, _) = result.outcome
        else { return nil }
        return score
      })
  }

  static func group(of name: String) -> String {
    String(name.prefix { $0 != "-" })
  }

  /// The summed cost, or `nil` when any scored fixture's cost is unknown.
  public var totalCost: Decimal? {
    var sum = Decimal(0)
    for result in results {
      guard case .scored(_, _, _, let cost) = result.outcome else { continue }
      guard let cost else { return nil }
      sum += cost
    }
    return sum
  }

  public var failures: Int { results.count - scores.count }
}
