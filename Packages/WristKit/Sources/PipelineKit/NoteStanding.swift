import EngineKit
import Foundation
import NoteKit

/// Where a Note stands, why, and the one thing the Wearer does about it,
/// decided once from the Note, what blocks the Engine and whether a key is
/// saved. Rows, the Note's screen and their menus only put it into words.
public struct NoteStanding: Hashable, Sendable {
  /// Why the Note is where it is, in a few words on every surface.
  public enum Reason: Hashable, Sendable {
    /// Its status says all there is.
    case status(NoteStatus)
    /// The Engine can't run until the Wearer acts.
    case blocked(EngineSelection.Block)
    case waitingForConnection
    /// Tried again on its own at a time.
    case retrying(at: Date)
    case failed(NoteProblem)
  }

  /// One sentence of the reason in full, on the Note's screen.
  public enum Explanation: Hashable, Sendable {
    case stillRecording
    case stillArriving(from: RecordingSource)
    case blocked(EngineSelection.Block)
    case problem(NoteProblem)
    case audioKept
    /// A key would let OpenAI do what this iPhone could not.
    case keyWouldHelp
  }

  public enum Fix: Hashable, Sendable {
    case retry
    case setup(SetupRemedy)
  }

  public let reason: Reason
  public let explanation: [Explanation]
  /// Nil when the Note only needs time, or nothing.
  public let fix: Fix?

  public init(_ note: Note, block: EngineSelection.Block?, keySaved: Bool) {
    switch note.status {
    case .ready:
      (reason, explanation, fix) = (.status(.ready), [], nil)
    case .recording:
      (reason, explanation, fix) = (.status(.recording), [.stillRecording], nil)
    case .syncing:
      (reason, explanation, fix) = (.status(.syncing), [.stillArriving(from: note.source)], nil)
    case .processing:
      (reason, explanation, fix) = (.status(.processing), [.audioKept], nil)
    case .queued:
      if let block {
        (reason, explanation, fix) = (.blocked(block), [.blocked(block)], .setup(block.remedy))
      } else if note.waitsForNetwork || note.problem == .noConnection {
        (reason, explanation, fix) = (.waitingForConnection, [.audioKept], nil)
      } else if let retryAt = note.retryAt {
        let why = note.problem.map { [Explanation.problem($0)] } ?? []
        (reason, explanation, fix) = (.retrying(at: retryAt), why + [.audioKept], nil)
      } else {
        (reason, explanation, fix) = (.status(.queued), [.audioKept], nil)
      }
    case .failed:
      let problem = note.problem ?? .other
      reason = .failed(problem)
      // A refused key is replaced, not sent again: saving the new one makes
      // the Note (`NotePipeline.engineBecameReady`).
      let remedy = problem.remedy(keySaved: keySaved)
      fix = remedy.map(Fix.setup) ?? .retry
      // An unknown cause adds nothing to the reason.
      explanation =
        (problem == .other ? [] : [.problem(problem)]) + [.audioKept]
        + (remedy == nil && !keySaved ? [.keyWouldHelp] : [])
    }
  }
}

extension Error {
  /// The problem the Wearer reads when making or re-writing a Note failed
  /// with this error.
  public var noteProblem: NoteProblem { (self as? EngineError)?.problem ?? .other }
}
