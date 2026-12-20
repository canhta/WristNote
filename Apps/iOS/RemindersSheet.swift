import DesignKit
import NoteKit
import PipelineKit
import SwiftUI

/// Add to Reminders from the iPhone Note: the Note's to-dos not yet in
/// Reminders, with those of the kinds its Template counts as to-dos chosen
/// (Commitments and Tasks by default). The Wearer unticks some, edits any,
/// and adds them with the toolbar's confirmation action. From one to-do's
/// menu, only that to-do is chosen.
struct RemindersSheet: View {
  let note: Note
  @Environment(\.noteCommands) private var commands
  @Environment(RemindersSetupModel.self) private var reminders
  @Environment(\.dismiss) private var dismiss
  @State private var drafts: [Draft]
  @State private var isAdding = false
  @State private var problem: LocalizedStringResource?
  @State private var added = false

  /// One to-do as it will be added, and whether it is chosen.
  struct Draft: Identifiable, Hashable {
    var edit: ToDoEdit
    let kind: ItemKind
    var isChosen: Bool
    var id: Int { edit.position }
  }

  /// - Parameter position: The one to-do to choose; nil chooses the kinds
  ///   the Note's Template counts as to-dos.
  init(note: Note, choosing position: Int? = nil) {
    self.note = note
    let kinds = note.toDoKinds
    _drafts = State(
      initialValue: note.orderedItems
        .filter { $0.kind.isToDo && !$0.isInReminders }
        .map { item in
          Draft(
            edit: ToDoEdit(item), kind: item.kind,
            isChosen: position.map { $0 == item.position } ?? kinds.contains(item.kind))
        })
  }

  private var alreadyIn: [Item] {
    note.orderedItems.filter { $0.kind.isToDo && $0.isInReminders }
  }

  private var chosenCount: Int { drafts.filter(\.isChosen).count }

  var body: some View {
    NavigationStack {
      Form {
        ForEach(ItemKind.actionable.filter(\.isToDo), id: \.self) { kind in
          let indices = drafts.indices.filter { drafts[$0].kind == kind }
          if !indices.isEmpty {
            Section {
              ForEach(indices, id: \.self) { index in
                ChoiceRow(draft: $drafts[index])
              }
            } header: {
              KindHeader(Text(kind.heading()), systemImage: kind.systemImage, tint: kind.tint)
            }
          }
        }
        if drafts.isEmpty {
          Section {
            Text("Everything is in Reminders.")
              .foregroundStyle(.secondary)
          }
        }
        if !alreadyIn.isEmpty {
          Section("In Reminders") {
            ForEach(alreadyIn) { item in
              Label {
                Text(item.content.toDoTitle)
              } icon: {
                Image(systemName: "checklist")
              }
              .foregroundStyle(.secondary)
            }
          }
        }
        if let problem {
          Section { ProblemLabel(problem) }
        }
      }
      .sheetTitle(Text("Add to Reminders"))
      .navigationDestination(for: Int.self) { position in
        if let index = drafts.firstIndex(where: { $0.id == position }) {
          ToDoEditor(draft: $drafts[index])
        }
      }
      .sensoryFeedback(.success, trigger: added)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(role: .close) { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(role: .confirm) {
            Task { await add() }
          } label: {
            Label {
              Text("Add \(chosenCount)")
            } icon: {
              Image(systemName: "checkmark")
            }
          }
          .disabled(chosenCount == 0 || isAdding)
        }
      }
    }
  }

  private func add() async {
    isAdding = true
    defer { isAdding = false }
    problem = nil
    guard await reminders.allowAccess() else {
      problem = reminders.problem
      return
    }
    let outcome = await commands.addToReminders(
      drafts.filter(\.isChosen).map(\.edit), ofNote: note.id)
    if outcome == .failed {
      problem = LocalizedStringResource("Couldn't add to Reminders.")
    } else {
      added = true
      dismiss()
    }
  }
}

/// A to-do to choose: the system checklist tick, then its title and meta
/// line; the row opens its editor.
private struct ChoiceRow: View {
  @Binding var draft: RemindersSheet.Draft
  @ScaledMetric(relativeTo: .body) private var tickWidth: CGFloat = 24

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
      Button {
        draft.isChosen.toggle()
      } label: {
        Image(systemName: draft.isChosen ? "checkmark.circle.fill" : "circle")
          .font(.title3)
          .foregroundStyle(draft.isChosen ? draft.kind.tint : AnyShapeStyle(Color.secondary))
          .frame(width: tickWidth)
      }
      .buttonStyle(.borderless)
      .accessibilityLabel(Text(draft.edit.title))
      .accessibilityValue(draft.isChosen ? Text("Chosen") : Text("Not Chosen"))
      NavigationLink(value: draft.id) {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
          Text(draft.edit.title)
          if let facts {
            Text(facts)
              .font(.footnote)
              .foregroundStyle(.secondary)
          }
        }
      }
    }
  }

  /// When it is due and how urgent, as one meta line.
  private var facts: String? {
    var parts: [String] = []
    if let due = draft.edit.due {
      parts.append(
        draft.edit.dueHasTime
          ? due.formatted(.dateTime.weekday().day().month().hour().minute())
          : due.formatted(.dateTime.weekday().day().month()))
    }
    if let priority = draft.edit.priority { parts.append(priority.name()) }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
  }
}

/// One to-do before it goes to Reminders: its title, details, due date and
/// time, and priority.
private struct ToDoEditor: View {
  @Binding var draft: RemindersSheet.Draft

  var body: some View {
    Form {
      Section("Title") {
        TextField(text: $draft.edit.title, axis: .vertical) { Text("Title") }
      }
      Section("Details") {
        TextField(text: $draft.edit.details, axis: .vertical) { Text("Optional") }
          .lineLimit(3...8)
      }
      Section {
        Toggle("Due Date", isOn: hasDue)
        if let due = Binding($draft.edit.due) {
          DatePicker("Date", selection: due, displayedComponents: .date)
          Toggle("Time", isOn: $draft.edit.dueHasTime)
          if draft.edit.dueHasTime {
            DatePicker("Time", selection: due, displayedComponents: .hourAndMinute)
          }
        }
      }
      Section {
        Picker("Priority", selection: $draft.edit.priority) {
          Text("None").tag(ItemPriority?.none)
          ForEach(ItemPriority.allCases.reversed(), id: \.self) { priority in
            Text(priority.name()).tag(Optional(priority))
          }
        }
      }
      Section {
        Toggle("Add to Reminders", isOn: $draft.isChosen)
      }
    }
    .navigationTitle(Text(draft.kind.heading()))
    .navigationBarTitleDisplayMode(.inline)
  }

  /// A due date turned on starts tomorrow; turned off, the time goes too.
  private var hasDue: Binding<Bool> {
    Binding(
      get: { draft.edit.due != nil },
      set: { isOn in
        if isOn {
          let tomorrow = Calendar.current.date(
            byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: .now))
          draft.edit.due = tomorrow ?? .now
        } else {
          draft.edit.due = nil
          draft.edit.dueHasTime = false
        }
      })
  }
}
