import NoteKit
import SwiftData
import SwiftUI

/// The Wearer's Rules: when a Note is in a Series, has a Mode or contains a
/// word, send it to a Destination.
struct RulesSettingsView: View {
  @Environment(RulesSettingsModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @Query(sort: \Series.title) private var series: [Series]
  @State private var isAdding = false

  var body: some View {
    NavigationStack {
      List {
        Section {
          ForEach(model.rules) { rule in
            VStack(alignment: .leading, spacing: 2) {
              Text(condition(of: rule))
              Text("Send to \(model.title(ofDestination: rule.destination))")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
          }
          .onDelete { model.remove(atOffsets: $0) }
          Button("Add Rule", systemImage: "plus") { isAdding = true }
        } footer: {
          Text(
            "Each time a Note is ready, the Rules it matches send it to their Destination, even when that Destination is not turned on for every Note."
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
        NewRuleView(series: series)
      }
    }
  }

  private func condition(of rule: Rule) -> String {
    switch rule.condition {
    case .series(let id):
      "When a Note is in the Series “\(series.first { $0.id == id }?.title ?? "Unknown")”"
    case .mode(let mode): "When a Note is a \(mode.rawValue.capitalized)"
    case .word(let word): "When a Note contains “\(word)”"
    }
  }
}

/// Makes one Rule: what to look for, and where to send what matches.
private struct NewRuleView: View {
  private enum Kind: String, CaseIterable, Identifiable {
    case series = "Series"
    case mode = "Mode"
    case word = "Word"

    var id: Self { self }
  }

  let series: [Series]
  @Environment(RulesSettingsModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @State private var kind = Kind.mode
  @State private var seriesID: UUID?
  @State private var mode = Mode.meeting
  @State private var word = ""
  @State private var destination: DestinationID?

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
            ForEach(Kind.allCases.filter { $0 != .series || !series.isEmpty }) {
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
                Text($0.rawValue.capitalized)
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
            Text("Choose").tag(String?.none)
            ForEach(model.destinations) { Text($0.title).tag(Optional($0.id)) }
          }
        }
      }
      .navigationTitle("New Rule")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Add") {
            if let condition, let destination {
              model.add(Rule(when: condition, sendTo: destination))
              dismiss()
            }
          }
          .disabled(condition == nil || destination == nil)
        }
      }
    }
  }
}
