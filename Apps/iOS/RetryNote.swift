import SwiftUI

/// What a Retry button runs: reprocesses a failed Note from its stored audio.
struct RetryNote: Sendable {
  let run: @Sendable (UUID) async -> Void

  func callAsFunction(_ noteID: UUID) async {
    await run(noteID)
  }
}

extension EnvironmentValues {
  @Entry var retryNote = RetryNote { _ in }
}
