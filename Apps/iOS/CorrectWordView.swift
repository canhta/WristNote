import NoteKit
import SwiftUI

/// Corrects a word everywhere in a Note's transcript, as a form of labelled
/// rows: the word as heard, then what it should be. From a paragraph's menu
/// the word is picked from that paragraph; from the More menu it is typed,
/// as in Find and Replace.
struct CorrectWordView: View {
  /// The paragraph the word is picked from; nil when it is typed.
  let paragraph: String?
  /// Every word of the transcript, which a typed word must be one of.
  let words: [String]
  let save: (_ heard: String, _ meant: String) -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var heard: String
  @State private var meant: String

  /// Picks the word from one paragraph.
  init(paragraph: String, save: @escaping (_ heard: String, _ meant: String) -> Void) {
    self.paragraph = paragraph
    self.save = save
    words = Self.words(in: paragraph)
    let first = words.first ?? ""
    _heard = State(initialValue: first)
    _meant = State(initialValue: first)
  }

  /// Types the word, from anywhere in the transcript's paragraphs.
  init(transcript: [String], save: @escaping (_ heard: String, _ meant: String) -> Void) {
    paragraph = nil
    self.save = save
    words = Self.words(in: transcript.joined(separator: " "))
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
          } else {
            LabeledContent("Heard") {
              TextField(text: $heard, prompt: Text(verbatim: "")) { Text("Heard") }
                .multilineTextAlignment(.trailing)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            }
          }
          LabeledContent("Should Be") {
            TextField(text: $meant, prompt: Text(verbatim: "")) { Text("Should Be") }
              .multilineTextAlignment(.trailing)
              .autocorrectionDisabled()
          }
        } footer: {
          Text("Every match changes, and WristNote listens for the right word from now on.")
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
    }
    // The sheet's buttons in the system's ink: lime is Record's alone.
    .tint(Color.primary)
    .presentationDetents([.medium])
  }

  /// The transcript's own spelling of the word heard, when it holds it.
  private var heardWord: String? {
    let typed = heard.trimmingCharacters(in: .whitespacesAndNewlines)
    return words.first { $0.compare(typed, options: [.caseInsensitive]) == .orderedSame }
  }

  private var canSave: Bool {
    let meant = meant.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let heardWord else { return false }
    return !meant.isEmpty && meant != heardWord
  }

  /// The distinct words of `text` in order, without surrounding punctuation.
  static func words(in text: String) -> [String] {
    var seen = Set<String>()
    return text.split(whereSeparator: \.isWhitespace)
      .map { $0.trimmingCharacters(in: .punctuationCharacters) }
      .filter { !$0.isEmpty && seen.insert($0).inserted }
  }
}
