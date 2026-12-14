import NoteKit
import SwiftUI

/// Picks a word of one Segment and what it should be.
struct CorrectWordView: View {
  let segment: Segment
  let save: (_ heard: String, _ meant: String) -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var heard: String
  @State private var meant: String

  init(segment: Segment, save: @escaping (_ heard: String, _ meant: String) -> Void) {
    self.segment = segment
    self.save = save
    let first = Self.words(in: segment.text).first ?? ""
    _heard = State(initialValue: first)
    _meant = State(initialValue: first)
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Text(segment.text)
        }
        Section {
          Picker("Heard", selection: $heard) {
            ForEach(Self.words(in: segment.text), id: \.self) { Text($0).tag($0) }
          }
          TextField("Should Be", text: $meant)
            .autocorrectionDisabled()
        } footer: {
          Text(
            "Every match in this part of the transcript changes, and WristNote listens for the right word from now on."
          )
        }
      }
      .navigationTitle("Correct a Word")
      .navigationBarTitleDisplayMode(.inline)
      .onChange(of: heard) { _, word in meant = word }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") {
            save(heard, meant)
            dismiss()
          }
          .disabled(!canSave)
        }
      }
    }
    .presentationDetents([.medium])
  }

  private var canSave: Bool {
    let meant = meant.trimmingCharacters(in: .whitespacesAndNewlines)
    return !heard.isEmpty && !meant.isEmpty && meant != heard
  }

  /// The distinct words of `text` in order, without surrounding punctuation.
  static func words(in text: String) -> [String] {
    var seen = Set<String>()
    return text.split(whereSeparator: \.isWhitespace)
      .map { $0.trimmingCharacters(in: .punctuationCharacters) }
      .filter { !$0.isEmpty && seen.insert($0).inserted }
  }
}
