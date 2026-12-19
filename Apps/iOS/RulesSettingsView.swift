import DesignKit
import NoteKit
import SwiftData
import SwiftUI

/// The Wearer's Rules: when a Note is in a Series, has a Mode or contains a
/// word, send it to a Destination or write it with a Template. Tap a Rule to
/// change it; the order of the list is the order Rules that pick a Template
/// are tried in. A Rule whose
/// Series is gone is marked, and stays until the Wearer edits or deletes it.
struct RulesSettingsView: View {
  @Environment(RulesSettingsModel.self) private var model
  @Environment(TemplatesModel.self) private var templates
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
              VStack(alignment: .leading, spacing: Spacing.xxs) {
                condition(of: rule)
                action(of: rule)
                  .font(.subheadline)
                  .foregroundStyle(.secondary)
                if let id = rule.template, templates.template(id) == nil {
                  ProblemLabel(Text(template: "This Template is gone, so the Rule does nothing"))
                    .font(.subheadline)
                }
                if isOrphaned(rule) {
                  ProblemLabel(
                    LocalizedStringResource("This Series is gone, so the Rule does nothing")
                  )
                  .font(.subheadline)
                }
              }
            }
            .foregroundStyle(.primary)
          }
          .onDelete { model.remove(atOffsets: $0) }
          .onMove { model.move(fromOffsets: $0, toOffset: $1) }
          Button("Add Rule", systemImage: "plus") { isAdding = true }
        } footer: {
          VStack(alignment: .leading, spacing: Spacing.s) {
            Text(
              "A Rule sends matching Notes even when that app's own switch, such as Add to Reminders Automatically, is off."
            )
            Text(
              template:
                "When more than one Rule picks a Template, the first of them in this list that matches wins. A Rule applies to Notes you record from now on."
            )
          }
        }
      }
      .sheetTitle(Text("Rules"))
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(role: .close) { dismiss() }
        }
        ToolbarItem(placement: .primaryAction) {
          if model.rules.count > 1 { EditButton() }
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

  private func condition(of rule: Rule) -> Text {
    switch rule.condition {
    case .series(let id):
      Text(
        "When a Note is in the Series “\(series.first { $0.id == id }?.title ?? String(localized: "Deleted Series"))”"
      )
    case .mode(let mode):
      Text("When a Note is a \(mode.wearerName() ?? String(localized: "Note"))")
    case .word(let word): Text("When a Note contains “\(word)”")
    case .eventWord(let word): Text("When the event title contains “\(word)”")
    case .attendee(let name): Text("When “\(name)” is invited")
    }
  }

  private func action(of rule: Rule) -> Text {
    switch rule.action {
    case .send(let destination): Text("Send to \(model.title(ofDestination: destination))")
    case .useTemplate(let template):
      Text(template: "Write with the Template “\(templates.name(of: template))”")
    }
  }
}

/// Makes a Rule, or changes `editing`: what to look for, and where to send
/// what matches.
private struct RuleEditorView: View {
  private enum Kind: String, CaseIterable, Identifiable {
    case series
    case mode
    case word
    case eventWord
    case attendee

    var id: Self { self }

    var title: LocalizedStringKey {
      switch self {
      case .series: "Series"
      case .mode: "Mode"
      case .word: "Word"
      case .eventWord: "Event Title"
      case .attendee: "Attendee"
      }
    }
  }

  let series: [Series]
  let editing: Rule?
  @Environment(RulesSettingsModel.self) private var model
  @Environment(TemplatesModel.self) private var templates
  @Environment(\.dismiss) private var dismiss
  @State private var kind: Kind
  @State private var seriesID: UUID?
  @State private var mode: Mode
  @State private var word: String
  @State private var destination: DestinationID?
  @State private var picksTemplate: Bool
  @State private var templateID: TemplateID?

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
    case .eventWord(let editedWord):
      kind = .eventWord
      word = editedWord
    case .attendee(let editedName):
      kind = .attendee
      word = editedName
    case nil:
      break
    }
    _kind = State(initialValue: kind)
    _seriesID = State(initialValue: seriesID)
    _mode = State(initialValue: mode)
    _word = State(initialValue: word)
    _destination = State(initialValue: editing?.destination)
    _picksTemplate = State(initialValue: editing?.template != nil)
    _templateID = State(initialValue: editing?.template)
  }

  private var condition: RuleCondition? {
    switch kind {
    case .series: seriesID.map(RuleCondition.series)
    case .mode: .mode(mode)
    case .word, .eventWord, .attendee:
      word.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        ? nil
        : kind == .word ? .word(word) : kind == .eventWord ? .eventWord(word) : .attendee(word)
    }
  }

  /// Adds the Rule, or saves the one being edited, and closes.
  private func save() {
    guard let condition, let action else { return }
    if var rule = editing {
      rule.condition = condition
      rule.action = action
      model.update(rule)
    } else {
      model.add(Rule(when: condition, then: action))
    }
    dismiss()
  }

  /// What the Rule does, once it is complete.
  private var action: RuleAction? {
    picksTemplate ? templateID.map(RuleAction.useTemplate) : destination.map(RuleAction.send)
  }

  var body: some View {
    NavigationStack {
      Form {
        Section("When a Note") {
          Picker("Condition", selection: $kind) {
            ForEach(Kind.allCases.filter { $0 != .series || !series.isEmpty || editing != nil }) {
              Text($0.title).tag($0)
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
                Text($0.wearerName() ?? "")
              }
            }
          case .word, .eventWord:
            TextField("Word or Phrase", text: $word)
              .textInputAutocapitalization(.never)
              .autocorrectionDisabled()
          case .attendee:
            TextField("Name", text: $word)
              .textInputAutocapitalization(.words)
              .autocorrectionDisabled()
          }
        }
        Section {
          Picker(selection: $picksTemplate) {
            Text(template: "Send to a Destination").tag(false)
            Text(template: "Write With a Template").tag(true)
          } label: {
            Text(template: "Then")
          }
          if picksTemplate {
            Picker(selection: $templateID) {
              Text(template: "Choose").tag(TemplateID?.none)
              ForEach(templates.all) { Text($0.name).tag(Optional($0.id)) }
            } label: {
              Text(template: "Template")
            }
          } else {
            Picker("Destination", selection: $destination) {
              Text("Choose").tag(DestinationID?.none)
              ForEach(model.destinations) { Text($0.title).tag(Optional($0.id)) }
            }
          }
        }
      }
      .sheetTitle(editing == nil ? Text("New Rule") : Text("Edit Rule"))
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(role: .close) { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(
            editing == nil ? LocalizedStringKey("Add") : LocalizedStringKey("Save"),
            systemImage: "checkmark", role: .confirm, action: save
          )
          .disabled(condition == nil || action == nil)
        }
      }
    }
  }
}
