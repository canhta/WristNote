import EngineKit
import NaturalLanguage

extension SpokenLanguage {
  /// The language `text` is mostly in, English or Vietnamese, as the Mac
  /// recognises it; English when it cannot tell.
  public static func recognised(in text: String) -> SpokenLanguage {
    let recognizer = NLLanguageRecognizer()
    recognizer.languageConstraints = [.english, .vietnamese]
    recognizer.processString(text)
    return recognizer.dominantLanguage == .vietnamese ? .vietnamese : .english
  }
}
