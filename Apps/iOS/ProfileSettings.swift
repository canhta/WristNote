import NoteKit
import Observation

/// The Wearer's profile as the settings screen edits it. Every change is
/// saved at once; the pipeline reads the stored profile for the next Note.
@MainActor @Observable
final class ProfileSettings {
  var profile: Profile {
    didSet {
      guard profile != oldValue else { return }
      profile.store()
    }
  }

  init() {
    profile = Profile.stored()
  }

  /// Adds a name or term to the vocabulary, ignoring blanks and repeats.
  func addVocabularyTerm(_ term: String) {
    guard let term = TranscriptionKeywords.sanitised(term),
      !profile.vocabulary.contains(where: { $0.caseInsensitiveCompare(term) == .orderedSame })
    else { return }
    profile.vocabulary.append(term)
  }
}
