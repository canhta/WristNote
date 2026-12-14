import WatchKit

/// The system dictation screen. Passing no suggestions opens the microphone
/// at once, where an empty list would open the keyboard and Scribble picker.
@MainActor
enum Dictation {
  /// The dictated text, or nil if the Wearer dismissed it or it is unavailable.
  static func text() async -> String? {
    #if DEBUG
      if let question = FixtureQuestion.dictatedQuestion { return question }
    #endif
    guard let controller = WKApplication.shared().visibleInterfaceController else { return nil }
    return await withCheckedContinuation { continuation in
      controller.presentTextInputController(withSuggestions: nil, allowedInputMode: .plain) {
        results in
        let text = (results as? [String])?.first?.trimmingCharacters(in: .whitespacesAndNewlines)
        continuation.resume(returning: text?.isEmpty == false ? text : nil)
      }
    }
  }
}
