import EngineKit
import Foundation

/// `eval calibrate [--split tuning|held-out] [--env <file>]`: the judge on
/// one calibration split, alone. Tune a judge prompt with the tuning split,
/// which prints every pair the judge got wrong; check the gate with the
/// held-out split, which prints aggregates only (ADR-0009).
public struct CalibrateCommand: Sendable {
  public let split: CalibrationSplit
  public let envFile: URL

  public init(_ arguments: [String]) throws {
    var split = CalibrationSplit.tuning
    var envFile = URL(fileURLWithPath: "privates/.env")
    var arguments = arguments[...]
    while let argument = arguments.popFirst() {
      switch argument {
      case "--split":
        switch arguments.popFirst() {
        case "tuning": split = .tuning
        case "held-out": split = .heldOut
        default: throw Usage()
        }
      case "--env":
        guard let path = arguments.popFirst() else { throw Usage() }
        envFile = URL(fileURLWithPath: path)
      default: throw Usage()
      }
    }
    self.split = split
    self.envFile = envFile
  }

  public struct Usage: Error, CustomStringConvertible {
    public var description: String {
      "usage: eval calibrate [--split tuning|held-out] [--env <file>]"
    }
  }

  /// Runs and returns the exit code: 0, or 1 when the held-out split fails
  /// the gate; 2 when it could not run.
  public func run(
    makeJudge: () throws -> any Judge, print: (String) -> Void, fail: (String) -> Void
  ) async -> Int32 {
    do {
      let judge = try makeJudge()
      print(
        "Judge \(judge.model), prompts \(JudgePrompt.allCases.map(\.rawValue).joined(separator: ", "))"
      )
      let calibration = try await split.calibrate(judge)
      EvalCommand.calibrationLines(calibration, disagreements: true).forEach(print)
      print(
        "Judge cost          \(EvalCommand.dollars(OpenAIJudge.cost(of: await judge.tokens())))")
      return split == .heldOut && !calibration.agreement.passesGate ? 1 : 0
    } catch {
      fail("eval calibrate: \(error)")
      return 2
    }
  }
}
