import Foundation

/// The `eval` command line:
///
///     eval [--set dev|golden] [--fixtures <root>] [--results <dir>] [--env <file>]
///       [--runs <n>] [--no-keywords] [--show-items]
public struct EvalOptions: Sendable {
  public var fixtureSet = FixtureSet.dev
  /// The folder holding one folder per set.
  public var fixturesRoot = URL(fileURLWithPath: "Eval/Fixtures", isDirectory: true)
  /// Where a golden run writes its record.
  public var results = URL(fileURLWithPath: "Eval/Results", isDirectory: true)
  public var envFile = URL(fileURLWithPath: "privates/.env")
  public var keywords = true
  public var showItems = false
  public var runs = 1

  /// The folder of the chosen set.
  public var fixtures: URL { fixtureSet.folder(in: fixturesRoot) }

  public init(_ arguments: [String]) throws {
    var arguments = arguments[...]
    while let argument = arguments.popFirst() {
      switch argument {
      case "--set":
        guard let name = arguments.popFirst(), let chosen = FixtureSet(rawValue: name) else {
          throw Usage()
        }
        fixtureSet = chosen
      case "--fixtures":
        guard let path = arguments.popFirst() else { throw Usage() }
        fixturesRoot = URL(fileURLWithPath: path, isDirectory: true)
      case "--results":
        guard let path = arguments.popFirst() else { throw Usage() }
        results = URL(fileURLWithPath: path, isDirectory: true)
      case "--env":
        guard let path = arguments.popFirst() else { throw Usage() }
        envFile = URL(fileURLWithPath: path)
      case "--runs":
        guard let count = arguments.popFirst().flatMap({ Int($0) }), count >= 1 else {
          throw Usage()
        }
        runs = count
      case "--no-keywords":
        keywords = false
      case "--show-items":
        showItems = true
      default:
        throw Usage()
      }
    }
    if fixtureSet == .golden && showItems { throw ShowItemsOnGolden() }
  }

  public struct Usage: Error, CustomStringConvertible {
    public var description: String {
      "usage: eval [--set dev|golden] [--fixtures <root>] [--results <dir>] [--env <file>] [--runs <n>] [--no-keywords] [--show-items]"
    }
  }

  /// Items and transcripts of a golden fixture would feed prompt edits.
  public struct ShowItemsOnGolden: Error, CustomStringConvertible {
    public var description: String {
      "--show-items is refused for the golden set: it is held out and never feeds a prompt edit (ADR-0008)"
    }
  }
}
