import EngineKit
import Foundation

/// `eval calibrate [--split tuning|held-out] [--task item|adherence] [--env <file>] [--inference openai|opencode-go] [--judge-model <id>]`:
/// the judge on one calibration split, alone. Tune a judge prompt with the tuning split,
/// which prints every pair the judge got wrong; check the gate with the
/// held-out split, which prints aggregates only (ADR-0009). `--task
/// adherence` calibrates the template-adherence check instead of the Item and
/// answer checks (#77).
public struct CalibrateCommand: Sendable {
  public enum Task: Sendable { case item, adherence }

  public let split: CalibrationSplit
  public let task: Task
  /// The endpoint, key file and judge model the judge runs with.
  public let options: EvalOptions
  public var envFile: URL { options.envFile }

  public init(_ arguments: [String]) throws {
    var split = CalibrationSplit.tuning
    var task = Task.item
    var shared: [String] = []
    var arguments = arguments[...]
    while let argument = arguments.popFirst() {
      switch argument {
      case "--split":
        switch arguments.popFirst() {
        case "tuning": split = .tuning
        case "held-out": split = .heldOut
        default: throw Usage()
        }
      case "--task":
        switch arguments.popFirst() {
        case "item": task = .item
        case "adherence": task = .adherence
        default: throw Usage()
        }
      case "--env", "--inference", "--judge-model":
        guard let value = arguments.popFirst() else { throw Usage() }
        shared += [argument, value]
      default: throw Usage()
      }
    }
    self.split = split
    self.task = task
    options = try EvalOptions.commandLine(shared)
  }

  public struct Usage: Error, CustomStringConvertible {
    public var description: String {
      "usage: eval calibrate [--split tuning|held-out] [--task item|adherence] [--env <file>] [--inference openai|opencode-go] [--judge-model <id>]"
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
      let agreement: Agreement
      switch task {
      case .item:
        let calibration = try await split.calibrate(judge)
        EvalCommand.calibrationLines(calibration, disagreements: true).forEach(print)
        agreement = calibration.agreement
      case .adherence:
        let calibration = try await split.calibrateAdherence(judge)
        EvalCommand.adherenceCalibrationLines(calibration, disagreements: true).forEach(print)
        agreement = calibration.agreement
      }
      print(
        "Judge cost          \(EvalCommand.dollars(ModelConfiguration.judge.cost(of: await judge.tokens())))"
      )
      return split == .heldOut && !agreement.passesGate ? 1 : 0
    } catch {
      fail("eval calibrate: \(error)")
      return 2
    }
  }
}
