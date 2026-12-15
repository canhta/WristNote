import EngineKit
import Foundation

/// The cassette folder: one cassette per dev fixture, and the baseline of
/// their scores.
public struct CassetteFolder: Sendable {
  public let root: URL

  public init(root: URL) { self.root = root }

  /// The dev set's cassettes. There is no folder for the golden set: it is
  /// never recorded (ADR-0008).
  public var dev: URL { root.appending(path: FixtureSet.dev.rawValue, directoryHint: .isDirectory) }

  public var baseline: URL { root.appending(path: Baseline.fileName) }

  /// Every cassette scored again, offline.
  public func replay(configuration: ModelConfiguration = .current) throws -> EvalReport {
    let cassettes = try Cassette.load(folder: dev)
    guard !cassettes.isEmpty else { throw NoCassettes(folder: dev.path()) }
    return try Replay(cassettes: cassettes, configuration: configuration).report()
  }

  /// Scores the cassettes and writes the result as the baseline.
  @discardableResult
  public func rewriteBaseline() throws -> Baseline {
    let baseline = Baseline(report: try replay())
    try baseline.write(to: self.baseline)
    return baseline
  }

  public struct NoCassettes: Error, CustomStringConvertible {
    public let folder: String
    public var description: String {
      "no cassettes in \(folder). Record them with `eval record`"
    }
  }
}

/// `eval record`: runs the dev fixtures through the Engine as `eval` does and
/// saves the raw responses of every run, transcription and extraction, as
/// cassettes, with the judge's verdicts on them unless `--no-judge`, then
/// rewrites the baseline from all the cassettes. Never for
/// the golden set (ADR-0008): a cassette holds the transcript and the gold
/// Note.
public struct RecordCommand: Sendable {
  public let options: EvalOptions
  public let configuration: ModelConfiguration

  public init(options: EvalOptions, configuration: ModelConfiguration) {
    self.options = options
    self.configuration = configuration
  }

  /// Runs and returns the exit code: 0 when every fixture was recorded, 1
  /// when some failed in every take (no cassette is written for those), 2
  /// when the recording could not start. `makeEngine` is not called unless
  /// there is something to record, nor `makeJudge` with `--no-judge`.
  public func run(
    makeEngine: () throws -> any EvaluatedEngine,
    makeJudge: () throws -> any Judge,
    print: (String) -> Void,
    fail: (String) -> Void
  ) async -> Int32 {
    guard options.fixtureSet == .dev else {
      fail(
        "eval record: only the dev set is recorded. A cassette holds the transcript and the gold Note, and the golden set is held out (ADR-0008)"
      )
      return 2
    }
    let evaluation = Evaluation(
      fixtures: options.fixtures, configuration: configuration, keywords: options.keywords,
      runs: options.runs, filter: options.filter, sample: options.sample)
    let folder = CassetteFolder(root: options.cassettes)
    do {
      let count = try evaluation.fixtureNames().count
      let engine = try makeEngine()
      let judge = options.judge ? RecordingJudge(try makeJudge()) : nil
      if let judge {
        let calibration = try await CalibrationSet.bundled().calibrate(judge)
        EvalCommand.calibrationLines(calibration, disagreements: false).forEach(print)
      }
      let report = try await evaluation.run(engine, judge: judge)
      let book = await judge?.book
      var recorded = 0
      var unrecorded: [String] = []
      for name in report.runs.first?.results.map(\.name) ?? [] {
        let results = report.runs.compactMap { run in run.results.first { $0.name == name } }
        guard let scored = results.compactMap(\.scored).first else {
          unrecorded.append(name)
          continue
        }
        let cassette = Cassette(
          fixture: name, gold: scored.gold,
          durationMilliseconds: Int((scored.score.recordingSeconds * 1000).rounded()),
          results: results, verdicts: book)
        let file = try cassette.write(into: folder.dev)
        let bytes = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        print("\(name)  \(options.runs) \(options.runs == 1 ? "take" : "takes")  \(bytes) bytes")
        recorded += 1
      }
      try folder.rewriteBaseline()
      print(
        "Recorded \(recorded) of \(count) fixtures in \(folder.dev.path()); baseline rewritten from every cassette there. Cost \(EvalCommand.dollars(report.totalCost))"
      )
      if let judge {
        print(
          "Judge cost \(EvalCommand.dollars(OpenAIJudge.cost(of: await judge.tokens()))) (\(judge.model): calibration, matching and questions)"
        )
      }
      for name in unrecorded { print("\(name)  FAILED in every take, no cassette written") }
      return unrecorded.isEmpty ? 0 : 1
    } catch {
      fail("eval record: \(error)")
      return 2
    }
  }
}
