import AVFoundation
import EngineKit
import Foundation
import NoteKit
import PipelineKit

/// Runs an Engine over a folder of fixtures (one folder each, holding
/// `audio.m4a` and `gold.json`) and scores every draft against its gold Note.
/// The whole folder runs `runs` times, because one run hides how much an
/// Engine varies.
public struct Evaluation: Sendable {
  public let fixtures: URL
  public let configuration: ModelConfiguration
  /// Whether each fixture's vocabulary goes to the Engine.
  public let keywords: Bool
  /// How many times every fixture runs; at least 1.
  public let runs: Int
  /// Which fixtures of the folder run, by their place in the taxonomy.
  public let filter: FixtureFilter
  /// Run only this many fixtures, spread over the taxonomy.
  public let sample: Int?

  public init(
    fixtures: URL, configuration: ModelConfiguration, keywords: Bool = true, runs: Int = 1,
    filter: FixtureFilter = .all, sample: Int? = nil
  ) {
    self.fixtures = fixtures
    self.configuration = configuration
    self.keywords = keywords
    self.runs = max(runs, 1)
    self.filter = filter
    self.sample = sample
  }

  public func run(_ engine: any Engine) async throws -> EvalReport {
    let segmentRoot = FileManager.default.temporaryDirectory
      .appending(path: "eval-segments-\(UUID().uuidString)", directoryHint: .isDirectory)
    var reports: [RunReport] = []
    for run in 1...runs {
      var results: [FixtureResult] = []
      for folder in try fixtureFolders() {
        let segmentFolder = segmentRoot.appending(path: "run-\(run)", directoryHint: .isDirectory)
          .appending(path: folder.lastPathComponent, directoryHint: .isDirectory)
        results.append(try await self.run(engine, on: folder, segmentFolder: segmentFolder))
      }
      reports.append(RunReport(results: results))
    }
    if FileManager.default.fileExists(atPath: segmentRoot.path(percentEncoded: false)) {
      try FileManager.default.removeItem(at: segmentRoot)
    }
    return EvalReport(runs: reports)
  }

  /// The names of the fixtures in the folder: those holding a `gold.json`.
  /// Throws `NoFixtures` when there are none.
  public func fixtureNames() throws -> [String] {
    try fixtureFolders().map(\.lastPathComponent)
  }

  /// How many fixtures' gold Notes a human has not reviewed yet.
  public func unreviewedFixtureCount() throws -> Int {
    try fixtureFolders().filter { try !Self.gold(in: $0).reviewed }.count
  }

  static func gold(in folder: URL) throws -> GoldNote {
    try GoldNote.load(from: folder)
  }

  private func fixtureFolders() throws -> [URL] {
    let contents =
      (try? FileManager.default.contentsOfDirectory(
        at: fixtures, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
    let folders =
      contents
      .filter { FileManager.default.fileExists(atPath: $0.appending(path: "gold.json").path()) }
      .sorted { $0.lastPathComponent < $1.lastPathComponent }
    guard !folders.isEmpty else { throw NoFixtures(folder: fixtures.path()) }
    guard filter != .all || sample != nil else { return folders }
    let golds = try folders.map { (name: $0.lastPathComponent, gold: try Self.gold(in: $0)) }
    var chosen = golds.filter { filter.matches($0.gold) }
    guard !chosen.isEmpty else { throw NoFixturesMatch(folder: fixtures.path()) }
    if let sample { chosen = FixtureFilter.sample(sample, of: chosen) }
    let names = Set(chosen.map(\.name))
    return folders.filter { names.contains($0.lastPathComponent) }
  }

  private func run(
    _ engine: any Engine,
    on folder: URL,
    segmentFolder: URL
  ) async throws -> FixtureResult {
    let gold = try Self.gold(in: folder)
    let audio = folder.appending(path: "audio.m4a")
    // The fixture goes to the Engine in Segments, as the pipeline sends it.
    let segmented = try Segmenter().segment(audio, into: segmentFolder)
    let input = EngineInput(
      noteID: UUID(),
      segments: segmented.segments,
      durationMilliseconds: try Self.durationMilliseconds(of: audio),
      mode: gold.mode,
      recordedAt: gold.recordedAt,
      timeZone: gold.recordingTimeZone,
      vocabulary: keywords ? gold.vocabulary : [],
      eventTitle: gold.eventTitle ?? ""
    )
    let name = folder.lastPathComponent
    let started = ContinuousClock.now
    do {
      let result = try await engine.makeNote(from: input)
      return FixtureResult(
        name: name,
        language: gold.language,
        outcome: .scored(
          Score(draft: result.draft, gold: gold),
          draft: result.draft,
          verdicts: result.draft.items.map { Score.verdict(of: $0, in: gold) },
          usage: result.usage,
          cost: configuration.cost(of: result.usage)
        ),
        elapsed: ContinuousClock.now - started
      )
    } catch {
      return FixtureResult(
        name: name, language: gold.language, outcome: .failed(String(describing: error)),
        elapsed: ContinuousClock.now - started)
    }
  }

  static func durationMilliseconds(of audio: URL) throws -> Int {
    let file = try AVAudioFile(forReading: audio)
    return Int((Double(file.length) / file.processingFormat.sampleRate * 1000).rounded())
  }
}

/// The folder holds no fixture to run.
public struct NoFixtures: Error, CustomStringConvertible {
  public let folder: String
  public var description: String { "no fixtures (folders with a gold.json) in \(folder)" }
}

/// The folder has fixtures, but none in the cells `--filter` names.
public struct NoFixturesMatch: Error, CustomStringConvertible {
  public let folder: String
  public var description: String { "no fixture in \(folder) matches --filter" }
}

/// What one fixture produced.
public struct FixtureResult: Hashable, Sendable {
  public enum Outcome: Hashable, Sendable {
    case scored(Score, draft: NoteDraft, verdicts: [Score.Verdict], usage: Usage, cost: Decimal?)
    /// The Engine failed; carries the error, never Note content or a key.
    case failed(String)
  }

  public let name: String
  public let language: LanguageMix
  public let outcome: Outcome
  public let elapsed: Duration
}

/// Every fixture's result in one run and the pooled totals.
public struct RunReport: Hashable, Sendable {
  public let results: [FixtureResult]

  public var scores: [Score] {
    results.compactMap {
      if case .scored(let score, _, _, _, _) = $0.outcome { score } else { nil }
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
          case .scored(let score, _, _, _, _) = result.outcome
        else { return nil }
        return score
      })
  }

  static func group(of name: String) -> String {
    String(name.prefix { $0 != "-" })
  }

  /// How many fixtures there are of each kind and language mix, keyed
  /// `<kind>/<language>` (`meeting/mixed`).
  public var fixturesByKindAndLanguage: [String: Int] {
    Dictionary(
      results.map { ("\(Self.group(of: $0.name))/\($0.language.rawValue)", 1) },
      uniquingKeysWith: +)
  }

  /// The summed cost, or `nil` when any scored fixture's cost is unknown.
  public var totalCost: Decimal? {
    var sum = Decimal(0)
    for result in results {
      guard case .scored(_, _, _, _, let cost) = result.outcome else { continue }
      guard let cost else { return nil }
      sum += cost
    }
    return sum
  }

  public var failures: Int { results.count - scores.count }
}

/// One number across the runs: each run's value, their mean and the worst.
public struct RunSpread: Codable, Hashable, Sendable {
  public let perRun: [Double]
  public let mean: Double
  /// The run furthest from the target: the lowest for a number that should be
  /// high, the highest for one that should be low.
  public let worst: Double

  init(_ perRun: [Double], higherIsBetter: Bool) {
    self.perRun = perRun
    mean = perRun.isEmpty ? 0 : perRun.reduce(0, +) / Double(perRun.count)
    worst = (higherIsBetter ? perRun.min() : perRun.max()) ?? 0
  }
}

/// Every run of the fixtures, with the variance between them.
public struct EvalReport: Hashable, Sendable {
  public let runs: [RunReport]

  public var groups: [String] {
    Set(runs.flatMap(\.groups)).sorted()
  }

  public var commitmentRecall: RunSpread {
    RunSpread(runs.map(\.total.commitmentRecall), higherIsBetter: true)
  }

  public var hallucinationRate: RunSpread {
    RunSpread(runs.map(\.total.hallucinationRate), higherIsBetter: false)
  }

  public var misattributionRate: RunSpread {
    RunSpread(runs.map(\.total.misattributionRate), higherIsBetter: false)
  }

  public func commitmentRecall(group: String) -> RunSpread {
    RunSpread(runs.map { $0.total(group: group).commitmentRecall }, higherIsBetter: true)
  }

  public func hallucinationRate(group: String) -> RunSpread {
    RunSpread(runs.map { $0.total(group: group).hallucinationRate }, higherIsBetter: false)
  }

  public func misattributionRate(group: String) -> RunSpread {
    RunSpread(runs.map { $0.total(group: group).misattributionRate }, higherIsBetter: false)
  }

  /// The cost of every run, or `nil` when any scored fixture's cost is unknown.
  public var totalCost: Decimal? {
    var sum = Decimal(0)
    for run in runs {
      guard let cost = run.totalCost else { return nil }
      sum += cost
    }
    return sum
  }

  /// The cost of one fixture run, averaged, or `nil` when any cost is unknown
  /// or nothing scored.
  public var meanCostPerFixture: Decimal? {
    guard scored > 0, let totalCost else { return nil }
    return totalCost / Decimal(scored)
  }

  /// The seconds every fixture run of every run took, added up.
  public var totalSeconds: Double {
    runs.flatMap(\.results).map {
      Double($0.elapsed.components.seconds) + Double($0.elapsed.components.attoseconds) / 1e18
    }.reduce(0, +)
  }

  /// The seconds one fixture run took, averaged over every fixture of every
  /// run, failed ones included.
  public var meanSecondsPerFixture: Double {
    let results = runs.flatMap(\.results)
    guard !results.isEmpty else { return 0 }
    let seconds = results.map {
      Double($0.elapsed.components.seconds) + Double($0.elapsed.components.attoseconds) / 1e18
    }
    return seconds.reduce(0, +) / Double(results.count)
  }

  public var scored: Int { runs.map(\.scores.count).reduce(0, +) }

  public var failures: Int { runs.map(\.failures).reduce(0, +) }
}
