import Foundation
import NoteKit

/// The `eval draft-gold` command line:
///
///     eval draft-gold <audio> --kind memo|meeting|lecture [--env <file>]
public struct DraftGoldOptions: Sendable {
  /// The Recording to draft a gold Note for. The draft goes next to it.
  public var audio: URL
  /// The kind of fixture, which is the Mode of its gold Note.
  public var kind: Mode
  public var envFile = URL(fileURLWithPath: "privates/.env")

  public init(_ arguments: [String]) throws {
    var arguments = arguments[...]
    var audio: URL?
    var kind: Mode?
    while let argument = arguments.popFirst() {
      switch argument {
      case "--kind":
        guard let name = arguments.popFirst(), let mode = Mode(rawValue: name), mode != .auto
        else { throw Usage() }
        kind = mode
      case "--env":
        guard let path = arguments.popFirst() else { throw Usage() }
        envFile = URL(fileURLWithPath: path)
      case let path where !path.hasPrefix("--") && audio == nil:
        audio = URL(fileURLWithPath: path)
      default:
        throw Usage()
      }
    }
    guard let audio, let kind else { throw Usage() }
    self.audio = audio
    self.kind = kind
  }

  public struct Usage: Error, CustomStringConvertible {
    public var description: String {
      "usage: eval draft-gold <audio> --kind memo|meeting|lecture [--env <file>]"
    }
  }
}
