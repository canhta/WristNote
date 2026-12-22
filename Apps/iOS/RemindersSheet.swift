import DesignKit
import NoteKit
import PipelineKit
import SwiftUI

/// Add to Reminders from the iPhone Note: the Note's to-dos not yet in
/// Reminders, with the open ones of the kinds its Template counts as to-dos
/// switched on (Commitments and Tasks by default). The Wearer switches some
/// off, edits any, and adds them with the toolbar's "Add n" ("Add", off,
/// while none is chosen). From one
/// to-do's menu, only that to-do is on.
struct RemindersSheet: View {
  let note: Note
  @Environment(\.noteCommands) private var commands
  @Environment(RemindersSetupModel.self) private var reminders
  @Environment(Deletions.self) private var deletions
  @Environment(\.dismiss) private var dismiss
  @State private var drafts: [Draft]
  @State private var isAdding = false
  @State private var problem: LocalizedStringResource?
  @State private var added = false
  /// The to-do whose editor is open.
  @State private var editing: Int?

  /// One to-do as it will be added, and whether it is chosen.
  struct Draft: Identifiable, Hashable {
    var edit: ToDoEdit
    let kind: ItemKind
    let isDone: Bool
    var isChosen: Bool
    var id: Int { edit.position }
  }

  /// - Parameter position: The one to-do to choose; nil chooses what the
  ///   Note does (`Note.choosesForReminders`).
  init(note: Note, choosing position: Int? = nil) {
    self.note = note
    _drafts = State(
      initialValue: note.orderedItems
        .filter(\.canBeAddedToReminders)
        .map { item in
          Draft(
            edit: ToDoEdit(item), kind: item.kind, isDone: item.isDone,
            isChosen: position.map { $0 == item.position } ?? note.choosesForReminders(item))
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
                ChoiceRow(draft: $drafts[index]) { editing = drafts[index].id }
              }
            } header: {
              SectionHeading(Text(kind.heading()))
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
      .navigationDestination(item: $editing) { position in
        if let index = drafts.firstIndex(where: { $0.id == position }) {
          ToDoEditor(draft: $drafts[index])
        }
      }
      .sensoryFeedback(.success, trigger: added)
      // A to-do deleted and waiting out its Undo is not offered.
      .onAppear {
        drafts.removeAll {
          deletions.hidden.contains(.toDo($0.kind, position: $0.id, noteID: note.id))
        }
      }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button {
            Task { await add() }
          } label: {
            if chosenCount == 0 {
              Text("Add")
            } else {
              Text("Add \(chosenCount)")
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
      problem = LocalizedStringResource("Couldn’t add to Reminders.")
    } else {
      added = true
      dismiss()
    }
  }
}

/// A to-do to choose: its title, details (up to two lines, all of them at
/// accessibility sizes) and meta line beside a switch, so choosing never
/// looks like ticking it done. The row's menu and leading swipe open its
/// editor.
private struct ChoiceRow: View {
  @Binding var draft: RemindersSheet.Draft
  let edit: () -> Void
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    Toggle(isOn: $draft.isChosen) {
      VStack(alignment: .leading, spacing: Spacing.xxs) {
        Text(draft.edit.title)
        if !draft.edit.details.isEmpty {
          Text(draft.edit.details)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
        }
        if !parts.isEmpty {
          MetaLine(parts, wraps: true)
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
      }
    }
    .tint(Color.green)
    .swipeActions(edge: .leading) {
      Button("Edit", systemImage: "pencil", action: edit)
        .tint(.gray)
    }
    .contextMenu {
      Button("Edit", systemImage: "pencil", action: edit)
    }
  }

  /// When it is due, red once past as on the Note, and how urgent, as one
  /// meta line.
  private var parts: [MetaLine.Part] {
    var parts: [MetaLine.Part] = []
    if let due = draft.edit.due {
      let text =
        draft.edit.dueHasTime
        ? due.formatted(.dateTime.weekday().day().month().hour().minute())
        : due.formatted(.dateTime.weekday().day().month())
      let isOverdue =
        !draft.isDone && DueDate.isPast(due, hasTime: draft.edit.dueHasTime, now: .now)
      parts.append(MetaLine.due(text, isOverdue: isOverdue))
    }
    if let priority = draft.edit.priority { parts.append(MetaLine.Part(Text(priority.name()))) }
    return parts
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
          .tint(.green)
        if let due = Binding($draft.edit.due) {
          DatePicker("Date", selection: due, displayedComponents: .date)
          Toggle("Time", isOn: $draft.edit.dueHasTime)
            .tint(.green)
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
        .tint(.secondary)
      }
      Section {
        Toggle("Add to Reminders", isOn: $draft.isChosen)
          .tint(.green)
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
