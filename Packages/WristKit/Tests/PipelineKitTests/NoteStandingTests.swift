import EngineKit
import Foundation
import NoteKit
import Testing

@testable import PipelineKit

/// Every surface's one answer for a Note that is not ready, over its status,
/// its problem, what blocks the Engine and whether a key is saved.
@Suite struct NoteStandingTests {
  typealias Block = EngineSelection.Block

  static let blocks: [(Block, SetupRemedy)] = [
    (.openAIKeyNeeded, .addKey), (.openAIAgreementNeeded, .review),
    (.openAIKeyUnreadable, .openSettings),
    (.appleIntelligenceUnavailable(.modelNotReady), .openSettings),
    (.onDeviceTranscriptionUnavailable, .openSettings),
  ]
  static let anyBlock: [Block?] = [nil] + blocks.map(\.0)
  static let problems: [NoteProblem?] = [nil] + NoteProblem.allCases
  static let retryAt = Date(timeIntervalSince1970: 1_797_235_200)

  func standing(
    _ status: NoteStatus, problem: NoteProblem? = nil, retryAt: Date? = nil,
    waitsForNetwork: Bool = false, block: Block? = nil, keySaved: Bool = true
  ) -> NoteStanding {
    let note = Note(id: UUID(), recordedAt: .now)
    note.status = status
    note.problem = problem
    note.retryAt = retryAt
    note.waitsForNetwork = waitsForNetwork
    return NoteStanding(note, block: block, keySaved: keySaved)
  }

  @Test(arguments: problems, [true, false])
  func aBlockedWaitingNoteSaysTheBlockAndOffersItsRemedyWhateverWentBefore(
    _ problem: NoteProblem?, _ keySaved: Bool
  ) {
    for (block, remedy) in Self.blocks {
      let standing = standing(
        .queued, problem: problem, retryAt: Self.retryAt, waitsForNetwork: true, block: block,
        keySaved: keySaved)
      #expect(standing.reason == .blocked(block))
      #expect(standing.explanation == [.blocked(block)])
      #expect(standing.fix == .setup(remedy))
    }
  }

  @Test func aWaitingNoteNothingBlocksOnlyNeedsTime() {
    let network = standing(
      .queued, problem: .noConnection, retryAt: Self.retryAt, waitsForNetwork: true)
    #expect(network.reason == .waitingForConnection)
    #expect(network.explanation == [.audioKept])
    let busy = standing(.queued, problem: .serviceBusy, retryAt: Self.retryAt)
    #expect(busy.reason == .retrying(at: Self.retryAt))
    #expect(busy.explanation == [.problem(.serviceBusy), .audioKept])
    let next = standing(.queued)
    #expect(next.reason == .status(.queued))
    #expect([network, busy, next].allSatisfy { $0.fix == nil })
  }

  /// A block never changes what a failed Note says: it failed before it.
  @Test(arguments: problems, anyBlock)
  func aFailedNoteOffersRetryUnlessItsKeyWasRefused(_ problem: NoteProblem?, _ block: Block?) {
    for keySaved in [true, false] {
      let standing = standing(.failed, problem: problem, block: block, keySaved: keySaved)
      #expect(standing.reason == .failed(problem ?? .other))
      #expect(standing.explanation.contains(.audioKept))
      if problem == .keyProblem {
        #expect(standing.fix == .setup(keySaved ? .replaceKey : .addKey))
        #expect(!standing.explanation.contains(.keyWouldHelp))
      } else {
        #expect(standing.fix == .retry)
        #expect(standing.explanation.contains(.keyWouldHelp) == !keySaved)
      }
    }
  }

  @Test(arguments: [NoteStatus.ready, .recording, .syncing, .processing], anyBlock)
  func aNoteUnderWayOrReadyAsksNothing(_ status: NoteStatus, _ block: Block?) {
    let standing = standing(status, block: block, keySaved: false)
    #expect(standing.reason == .status(status))
    #expect(standing.fix == nil)
  }
}
