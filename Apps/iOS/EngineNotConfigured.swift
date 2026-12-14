import EngineKit

/// The Engine until the Wearer's Engine is set up (#10 adds the OpenAI Engine,
/// #21 the Apple Engine). A Recording still arrives and its audio is
/// reassembled and playable; the Note is marked failed so Retry (#25) can
/// process it later.
struct EngineNotConfigured: Engine {
  struct Unavailable: Error {}

  func makeNote(from input: EngineInput) async throws -> EngineResult {
    throw Unavailable()
  }
}
