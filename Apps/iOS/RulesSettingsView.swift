import NoteKit
import SwiftData
import SwiftUI

/// The Wearer's Rules: when a Note is in a Series, has a Mode or contains a
/// word, send it to a Destination. Tap a Rule to change it. A Rule whose
/// Series is gone is marked, and stays until the Wearer edits or deletes it.
struct RulesSettingsView: View {
  @Environment(RulesSettingsModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @Query(sort: \Series.title) private var series: [Series]
  @State private var isAdding = false
  @State private var editing: Rule?

  var body: some View {
    NavigationStack {
      List {
        Section {
          ForEach(model.rules) { rule in
            Button {
              editing = rule
            } label: {
              VStack(alignment: .leading, spacing: 2) {
                Text(condition(of: rule))
                Text("Send to \(model.title(ofDestination: rule.destination))")
                  .font(.subheadline)
                  .foregroundStyle(.secondary)
                if isOrphaned(rule) {
                  Label(
                    "This Series is gone, so the Rule does nothing",
                    systemImage: "exclamationmark.triangle"
                  )
                  .font(.subheadline)
                  .foregroundStyle(.orange)
                }
              }
            }
            .foregroundStyle(.primary)
          }
          .onDelete { model.remove(atOffsets: $0) }
          Button("Add Rule", systemImage: "plus") { isAdding = true }
        } footer: {
          Text(
            "A Rule sends matching Notes even when that app's own switch, such as Add Commitments to Reminders, is off."
          )
        }
      }
      .navigationTitle("Rules")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close") { dismiss() }
        }
      }
      .sheet(isPresented: $isAdding) {
        RuleEditorView(series: series, editing: nil)
      }
      .sheet(item: $editing) {
        RuleEditorView(series: series, editing: $0)
      }
    }
  }

  private func isOrphaned(_ rule: Rule) -> Bool {
    rule.isOrphaned(knownSeries: series.map(\.id))
  }

  private func condition(of rule: Rule) -> String {
    switch rule.condition {
    case .series(let id):
      "When a Note is in the Series “\(series.first { $0.id == id }?.title ?? "Deleted Series")”"
    case .mode(let mode): "When a Note is a \(mode.wearerName ?? "Note")"
    case .word(let word): "When a Note contains “\(word)”"
    }
  }
}

/// Makes a Rule, or changes `editing`: what to look for, and where to send
/// what matches.
private struct RuleEditorView: View {
  private enum Kind: String, CaseIterable, Identifiable {
    case series = "Series"
    case mode = "Mode"
    case word = "Word"

    var id: Self { self }
  }

  let series: [Series]
  let editing: Rule?
  @Environment(RulesSettingsModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @State private var kind: Kind
  @State private var seriesID: UUID?
  @State private var mode: Mode
  @State private var word: String
  @State private var destination: DestinationID?

  init(series: [Series], editing: Rule?) {
    self.series = series
    self.editing = editing
    var kind = Kind.mode
    var seriesID: UUID?
    var mode = Mode.meeting
    var word = ""
    switch editing?.condition {
    case .series(let id):
      kind = .series
      seriesID = series.contains { $0.id == id } ? id : nil
    case .mode(let editedMode):
      mode = editedMode
    case .word(let editedWord):
      kind = .word
      word = editedWord
    case nil:
      break
    }
    _kind = State(initialValue: kind)
    _seriesID = State(initialValue: seriesID)
    _mode = State(initialValue: mode)
    _word = State(initialValue: word)
    _destination = State(initialValue: editing?.destination)
  }

  private var condition: RuleCondition? {
    switch kind {
    case .series: seriesID.map(RuleCondition.series)
    case .mode: .mode(mode)
    case .word:
      word.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : .word(word)
    }
  }

  var body: some View {
    NavigationStack {
      Form {
        Section("When a Note") {
          Picker("Condition", selection: $kind) {
            ForEach(Kind.allCases.filter { $0 != .series || !series.isEmpty || editing != nil }) {
              Text($0.rawValue).tag($0)
            }
          }
          switch kind {
          case .series:
            Picker("Series", selection: $seriesID) {
              Text("Choose").tag(UUID?.none)
              ForEach(series) { Text($0.title).tag(Optional($0.id)) }
            }
          case .mode:
            Picker("Mode", selection: $mode) {
              ForEach([Mode.memo, .meeting, .lecture], id: \.self) {
                Text($0.wearerName ?? "Auto")
              }
            }
          case .word:
            TextField("Word or Phrase", text: $word)
              .textInputAutocapitalization(.never)
              .autocorrectionDisabled()
          }
        }
        Section("Send It To") {
          Picker("Destination", selection: $destination) {
            Text("Choose").tag(DestinationID?.none)
            ForEach(model.destinations) { Text($0.title).tag(Optional($0.id)) }
          }
        }
      }
      .navigationTitle(editing == nil ? "New Rule" : "Edit Rule")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(editing == nil ? "Add" : "Save") {
            if let condition, let destination {
              if var rule = editing {
                rule.condition = condition
                rule.destination = destination
                model.update(rule)
              } else {
                model.add(Rule(when: condition, sendTo: destination))
              }
              dismiss()
            }
          }
          .disabled(condition == nil || destination == nil)
        }
      }
    }
  }
}
