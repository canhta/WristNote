#if DEBUG
  import EngineKit

  /// `-withoutOpenAIKey`: the app sees no saved OpenAI key and saves none,
  /// so a simulator whose Keychain holds one still shows the key's setup row.
  /// The Keychain is left alone.
  struct NoKeyStore: KeyStore {
    static let launchArgument = "-withoutOpenAIKey"

    func value(for account: String) throws -> String? { nil }
    func set(_ value: String?, for account: String) throws {}
  }
#endif
