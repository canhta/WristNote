import DesignKit
import NoteKit
import PipelineKit
import SwiftUI

/// Writes a Template of the Wearer's own, or edits one: a name, what it is
/// for, instructions in plain words and, if they like, the headings of the
/// sections they want. Nothing is saved until Save, and the preview shows
/// what the Template does to one of their Notes first.
struct TemplateEditorView: View {
  let template: Template
  let isNew: Bool
  @Environment(TemplatesModel.self) private var templates
  @Environment(\.noteCommands) private var commands
  @Environment(\.dismiss) private var dismiss
  @State private var name: String
  @State private var summary: String
  @State private var instructions: String
  @State private var sections: [EditableSection]
  @State private var toDoKinds: Set<ItemKind>
  @State private var isConfirmingDiscard = false
  @State private var editMode = EditMode.inactive

  struct EditableSection: Identifiable, Hashable {
    let id = UUID()
    var heading: String
    var focus: String
  }

  init(template: Template, isNew: Bool) {
    self.template = template
    self.isNew = isNew
    _name = State(initialValue: template.name)
    _summary = State(initialValue: template.summary)
    _instructions = State(initialValue: template.instructions)
    _sections = State(
      initialValue: template.sections.map { EditableSection(heading: $0.heading, focus: $0.focus) })
    _toDoKinds = State(initialValue: template.toDoKinds)
  }

  /// The Template as the fields have it now.
  private var draft: Template {
    Template(
      id: template.id, name: name, summary: summary, instructions: instructions,
      sections: sections.map { TemplateSection(heading: $0.heading, focus: $0.focus) },
      toDoKinds: toDoKinds
    ).limited()
  }

  private var isSaveable: Bool {
    !draft.name.isEmpty && !(draft.instructions.isEmpty && draft.sections.isEmpty)
  }

  private var hasChanges: Bool { draft != template.limited() }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextField(text: $name) { Text(template: "Name") }
            .onChange(of: name) { name = String(name.prefix(Template.nameLimit)) }
        } header: {
          Text(template: "Name")
        }
        Section {
          TextField(text: $summary) { Text(template: "Optional") }
        } header: {
          Text(template: "What it's for")
        }
        Section {
          TextField(text: $instructions, axis: .vertical) {
            Text(template: "How should the Note be written?")
          }
          .lineLimit(4...12)
          .onChange(of: instructions) {
            instructions = String(instructions.prefix(Template.instructionLimit))
          }
        } header: {
          Text(template: "Instructions")
        } footer: {
          VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(
              template:
                "\(instructions.count) of \(Template.instructionLimit) characters. Say what to focus on and how long the summary is. Items are written as usual."
            )
          }
        }
        Section {
          ForEach($sections) { $section in
            VStack(alignment: .leading, spacing: Spacing.xs) {
              TextField(text: $section.heading) { Text(template: "Heading") }
                .onChange(of: section.heading) {
                  section.heading = String(section.heading.prefix(TemplateSection.headingLimit))
                }
              TextField(text: $section.focus) { Text(template: "What goes in it (optional)") }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .onChange(of: section.focus) {
                  section.focus = String(section.focus.prefix(TemplateSection.focusLimit))
                }
            }
          }
          .onDelete { sections.remove(atOffsets: $0) }
          .onMove { sections.move(fromOffsets: $0, toOffset: $1) }
          if sections.count < Template.sectionLimit {
            Button {
              sections.append(EditableSection(heading: "", focus: ""))
            } label: {
              Label {
                Text(template: "Add Section")
              } icon: {
                Image(systemName: "plus")
              }
            }
            .labelStyle(.tight)
            .buttonStyle(.bordered)
          }
        } header: {
          HStack {
            Text(template: "Sections")
            Spacer()
            if sections.count > 1 {
              Button {
                withAnimation { editMode = editMode.isEditing ? .inactive : .active }
              } label: {
                Text(template: editMode.isEditing ? "Done" : "Reorder")
              }
              .buttonStyle(.bordered)
              .controlSize(.small)
              .textCase(nil)
            }
          }
        } footer: {
          Text(
            template:
              "Optional. Up to \(Template.sectionLimit) headings, in order."
          )
        }
        Section {
          ForEach(ItemKind.actionable.filter(\.isToDo), id: \.self) { kind in
            Toggle(
              isOn: Binding(
                get: { toDoKinds.contains(kind) },
                set: { isOn in
                  if isOn { toDoKinds.insert(kind) } else { toDoKinds.remove(kind) }
                })
            ) {
              Text(kind.heading())
            }
            // Apple's green: the app's tint is the label colour.
            .tint(.green)
          }
        } header: {
          Text(template: "Add to Reminders")
        } footer: {
          Text(
            template:
              "Which Items Add to Reminders picks for Notes written with this Template, and which go automatically."
          )
        }
        TemplatePreviewSection(
          template: draft, isReady: isSaveable,
          useForNote: { noteID in
            templates.save(draft)
            try await commands.rewrite(noteID: noteID, with: .template(draft.id))
            dismiss()
          },
          makeDefault: { mode in
            templates.save(draft)
            templates.setDefault(draft.id, for: mode)
            dismiss()
          })
      }
      .sheetTitle(Text(template: isNew ? "New Template" : "Edit Template"))
      .environment(\.editMode, $editMode)
      .interactiveDismissDisabled(hasChanges)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(role: .close) {
            if hasChanges { isConfirmingDiscard = true } else { dismiss() }
          }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(role: .confirm) {
            templates.save(draft)
            dismiss()
          } label: {
            Label {
              Text(template: "Save")
            } icon: {
              Image(systemName: "checkmark")
            }
          }
          .disabled(!isSaveable)
        }
      }
      .confirmationDialog(
        Text(template: "Discard your changes?"), isPresented: $isConfirmingDiscard,
        titleVisibility: .visible
      ) {
        Button(role: .destructive) {
          dismiss()
        } label: {
          Text(template: "Discard Changes")
        }
        Button(role: .cancel) {
        } label: {
          Text(template: "Keep Editing")
        }
      }
    }
  }
}
