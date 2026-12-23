#if DEBUG
  import EngineKit
  import Synchronization

  /// `-olderDisclosure`: a key is saved, accepted under the disclosure before
  /// the current one, so Notes wait until the Wearer agrees again. Kept in
  /// memory with a key OpenAI refuses; the Keychain is left alone.
  final class OlderDisclosureKeyStore: KeyStore {
    static let launchArgument = "-olderDisclosure"

    private let entries = Mutex([
      "openai.key": "sk-not-a-real-key",
      "openai.disclosure": String(OpenAIDisclosure.currentVersion - 1),
    ])

    func value(for account: String) throws -> String? {
      entries.withLock { $0[account] }
    }

    func set(_ value: String?, for account: String) throws {
      entries.withLock { $0[account] = value }
    }
  }
#endif
