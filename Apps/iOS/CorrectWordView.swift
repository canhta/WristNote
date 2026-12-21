import DesignKit
import NoteKit
import PipelineKit
import SwiftUI

/// Corrects a word everywhere in a Note, as a form of labelled rows: the
/// word as heard, then what it should be. From a paragraph's or a to-do's
/// menu the word is picked from its words; from the More menu it is typed,
/// as in Find and Replace, which says how many matches it found.
struct CorrectWordView: View {
  let note: Note
  /// The paragraph or to-do the word is picked from; nil when it is typed.
  let paragraph: String?
  /// The words Heard can be: the picked text's that a correction finds, or
  /// every word of the transcript, which a typed word must be one of.
  let words: [String]
  let save: (_ heard: String, _ meant: String) -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var heard: String
  @State private var meant: String
  @FocusState private var focus: Field?

  enum Field: Hashable {
    case heard
    case meant
  }

  /// Picks the word from `text`, a paragraph of the transcript or a to-do.
  init(
    picking text: String, of note: Note,
    save: @escaping (_ heard: String, _ meant: String) -> Void
  ) {
    self.note = note
    paragraph = text
    self.save = save
    words = Self.correctableWords(in: text, of: note)
    let first = words.first ?? ""
    _heard = State(initialValue: first)
    _meant = State(initialValue: first)
  }

  /// Types the word, from anywhere in the Note's transcript.
  init(note: Note, save: @escaping (_ heard: String, _ meant: String) -> Void) {
    self.note = note
    paragraph = nil
    self.save = save
    words = Self.words(in: note.segments.map(\.text).joined(separator: " "))
    _heard = State(initialValue: "")
    _meant = State(initialValue: "")
  }

  var body: some View {
    NavigationStack {
      Form {
        if let paragraph {
          Section {
            Text(paragraph)
          }
        }
        Section {
          if paragraph != nil {
            Picker("Heard", selection: $heard) {
              ForEach(words, id: \.self) { Text($0).tag($0) }
            }
            .tint(.secondary)
          } else {
            LabeledContent("Heard") {
              TextField(text: $heard, prompt: Text(verbatim: "")) { Text("Heard") }
                .multilineTextAlignment(.trailing)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .focused($focus, equals: .heard)
                .submitLabel(.next)
                .onSubmit { focus = .meant }
            }
          }
          LabeledContent("Should Be") {
            TextField(text: $meant, prompt: Text(verbatim: "")) { Text("Should Be") }
              .multilineTextAlignment(.trailing)
              .autocorrectionDisabled()
              .focused($focus, equals: .meant)
          }
        } footer: {
          VStack(alignment: .leading, spacing: Spacing.xs) {
            // What Save will change, as Find and Replace counts it.
            if let matches {
              if matches == 0 {
                Text("Not in the transcript")
              } else {
                Text("\(matches) matches")
              }
            }
            Text("Every match changes, and WristNote listens for the right word from now on.")
          }
        }
      }
      .navigationTitle("Correct a Word")
      .navigationBarTitleDisplayMode(.inline)
      .onChange(of: heard) { _, word in
        if paragraph != nil { meant = word }
      }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") {
            if let word = heardWord { save(word, meant) }
            dismiss()
          }
          .disabled(!canSave)
        }
      }
      // The keyboard is up on open: the word to type comes first.
      .onAppear { focus = paragraph == nil ? .heard : .meant }
    }
    .presentationDetents([.medium])
  }

  /// The transcript's own spelling of the word heard, when it holds it.
  private var heardWord: String? {
    let typed = heard.trimmingCharacters(in: .whitespacesAndNewlines)
    return words.first { $0.compare(typed, options: [.caseInsensitive]) == .orderedSame }
  }

  /// How many matches Save changes, everywhere the Note shows the word,
  /// as the correction counts them; nil until a word is typed.
  private var matches: Int? {
    let typed = heard.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !typed.isEmpty else { return nil }
    guard let heardWord else { return 0 }
    return note.correctionMatches(of: heardWord)
  }

  private var canSave: Bool {
    let meant = meant.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let heardWord, let matches, matches > 0 else { return false }
    return !meant.isEmpty && meant != heardWord
  }

  /// The distinct words of `text` a correction finds in `note`: none when
  /// the transcript says none of them, so nothing offers to correct it.
  static func correctableWords(in text: String, of note: Note) -> [String] {
    words(in: text).filter { note.correctionMatches(of: $0) > 0 }
  }

  /// The distinct words of `text` in order, without surrounding punctuation.
  private static func words(in text: String) -> [String] {
    var seen = Set<String>()
    return text.split(whereSeparator: \.isWhitespace)
      .map { $0.trimmingCharacters(in: .punctuationCharacters) }
      .filter { !$0.isEmpty && seen.insert($0).inserted }
  }
}
