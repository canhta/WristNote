import EngineKit
import Foundation

/// The `eval` command line:
///
///     eval [--set dev|golden] [--fixtures <root>] [--golden <dir>] [--results <dir>] [--env <file>]
///       [--runs <n>] [--no-keywords] [--show-items] [--extraction-model <id>]
///       [--reasoning-effort none|low|medium|high|xhigh|max]
public struct EvalOptions: Sendable {
  public var fixtureSet = FixtureSet.dev
  /// The folder holding one folder per set.
  public var fixturesRoot = URL(fileURLWithPath: "Eval/Fixtures", isDirectory: true)
  /// Overrides where the golden set is read from; else `WRISTNOTE_GOLDEN_DIR`
  /// in the env file, else the golden folder under the fixtures root, which
  /// git ignores (ADR-0008).
  public var goldenFolder: URL?
  /// Where a golden run writes its record.
  public var results = URL(fileURLWithPath: "Eval/Results", isDirectory: true)
  public var envFile = URL(fileURLWithPath: "privates/.env")
  public var keywords = true
  public var showItems = false
  public var runs = 1
  /// A configured candidate to extract with, instead of the app's model.
  public var extractionModel: String?
  public var reasoningEffort: ReasoningEffort?

  /// The env-file entry that overrides the golden set's folder.
  public static let goldenFolderKey = "WRISTNOTE_GOLDEN_DIR"

  /// The folder of the chosen set under the fixtures root. For golden,
  /// `--golden` or the env file's `WRISTNOTE_GOLDEN_DIR` override it.
  public var fixtures: URL {
    let folder = fixturesRoot.appending(path: fixtureSet.rawValue, directoryHint: .isDirectory)
    guard fixtureSet == .golden else { return folder }
    if let goldenFolder { return goldenFolder }
    guard let path = try? Secrets.value(named: Self.goldenFolderKey, inEnvFile: envFile) else {
      return folder
    }
    return URL(fileURLWithPath: NSString(string: path).expandingTildeInPath, isDirectory: true)
  }

  /// The app's model configuration with the extraction model and reasoning
  /// effort this run asks for. Throws when the model is not a configured
  /// candidate.
  public func configuration() throws -> ModelConfiguration {
    let current = ModelConfiguration.current
    guard extractionModel != nil || reasoningEffort != nil else { return current }
    guard let id = extractionModel ?? current.memoExtraction?.id else {
      throw ModelConfiguration.UnknownExtractionModel(modelID: "none")
    }
    return try current.extracting(with: id, reasoningEffort: reasoningEffort)
  }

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
      case "--golden":
        guard let path = arguments.popFirst() else { throw Usage() }
        goldenFolder = URL(
          fileURLWithPath: NSString(string: path).expandingTildeInPath, isDirectory: true)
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
      case "--extraction-model":
        guard let id = arguments.popFirst() else { throw Usage() }
        extractionModel = id
      case "--reasoning-effort":
        guard let name = arguments.popFirst(), let effort = ReasoningEffort(rawValue: name) else {
          throw Usage()
        }
        reasoningEffort = effort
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
      "usage: eval [--set dev|golden] [--fixtures <root>] [--golden <dir>] [--results <dir>] [--env <file>] [--runs <n>] [--no-keywords] [--show-items] [--extraction-model <id>] [--reasoning-effort <level>]"
    }
  }

  /// Items and transcripts of a golden fixture would feed prompt edits.
  public struct ShowItemsOnGolden: Error, CustomStringConvertible {
    public var description: String {
      "--show-items is refused for the golden set: it is held out and never feeds a prompt edit (ADR-0008)"
    }
  }
}
