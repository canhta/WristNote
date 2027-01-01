#if DEBUG
  import EngineKit
  import NoteKit

  /// `-keychainUnreadable`: every Keychain read fails, as it does before the
  /// iPhone's first unlock, so Settings shows that the key can't be read.
  /// The Keychain is left alone.
  struct UnreadableKeyStore: KeyStore {
    struct Refused: Error {}

    func value(for account: String) throws -> String? {
      throw Refused()
    }
    func set(_ value: String?, for account: String) throws {
      throw Refused()
    }
  }
#endif
