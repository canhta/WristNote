#if DEBUG
  import EngineKit
  import NoteKit

  /// `-withoutOpenAIKey`: the app sees no saved OpenAI key and saves none,
  /// so a simulator whose Keychain holds one still shows the key's setup row.
  /// The Keychain is left alone.
  struct NoKeyStore: KeyStore {
    func value(for account: String) throws -> String? { nil }
    func set(_ value: String?, for account: String) throws {}
  }
#endif
