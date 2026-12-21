import NaturalLanguage

extension SpokenLanguage {
  /// The language `text` is mostly in, English or Vietnamese, as the device
  /// recognises it; English when it cannot tell.
  public static func recognised(in text: String) -> SpokenLanguage {
    let recognizer = NLLanguageRecognizer()
    recognizer.languageConstraints = [.english, .vietnamese]
    recognizer.processString(text)
    return recognizer.dominantLanguage == .vietnamese ? .vietnamese : .english
  }

  /// The language as a prompt names it.
  var promptName: String {
    switch self {
    case .english: "English"
    case .vietnamese: "Vietnamese"
    }
  }
}
