import DesignKit
import NoteKit
import SwiftUI

/// The Templates the Wearer can write Notes with: the built-ins, which can be
/// read and copied, and their own, which they write and edit.
struct TemplateLibraryView: View {
  @Environment(TemplatesModel.self) private var templates
  @State private var editing: TemplateEdit?

  var body: some View {
    List {
      Section {
        ForEach(templates.builtIns) { template in
          Button {
            editing = TemplateEdit(template: template)
          } label: {
            TemplateRow(template: template)
          }
          .foregroundStyle(.primary)
        }
      } header: {
        Text(template: "Built-in")
      } footer: {
        Text(template: "To change a built-in Template, make a copy and edit the copy.")
      }
      Section {
        ForEach(templates.custom) { template in
          Button {
            editing = TemplateEdit(template: template)
          } label: {
            TemplateRow(template: template)
          }
          .foregroundStyle(.primary)
        }
        .onDelete { offsets in
          let doomed = offsets.map { templates.custom[$0].id }
          for id in doomed { templates.delete(id) }
        }
        Button {
          editing = TemplateEdit(
            template: Template(name: "", instructions: ""), isNew: true)
        } label: {
          Label {
            Text(template: "New Template")
          } icon: {
            Image(systemName: "plus")
          }
        }
      } header: {
        Text(template: "Yours")
      } footer: {
        Text(
          template:
            "Notes already written keep what they were written with, even if you change or delete a Template."
        )
      }
    }
    .navigationTitle(Text(template: "Templates"))
    .navigationBarTitleDisplayMode(.inline)
    .sheet(item: $editing) { edit in
      if edit.template.isBuiltIn {
        TemplateDetailView(template: edit.template) { copy in
          editing = TemplateEdit(template: copy, isNew: true)
        }
      } else {
        TemplateEditorView(template: edit.template, isNew: edit.isNew)
      }
    }
  }
}

/// A Template to read or to edit in a sheet.
struct TemplateEdit: Identifiable {
  let id = UUID()
  let template: Template
  var isNew = false
}

/// A Template's name and the one line on what it is for.
struct TemplateRow: View {
  let template: Template
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.xxs) {
      Text(template.name)
      let line =
        template.summary.isEmpty
        ? template.instructions.split(separator: "\n").first.map(String.init) ?? ""
        : template.summary
      if !line.isEmpty {
        Text(line)
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .contentShape(.rect)
  }
}

/// A built-in Template, read-only: what it asks for, a copy to edit, and a
/// preview on one of the Wearer's Notes.
struct TemplateDetailView: View {
  let template: Template
  let duplicated: (Template) -> Void
  @Environment(TemplatesModel.self) private var templates
  @Environment(\.templateActions) private var actions
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      Form {
        if !template.summary.isEmpty {
          Section { Text(template.summary) }
        }
        if template.instructions.isEmpty && template.sections.isEmpty {
          Section {
            Text(template: "Writes the Note the usual way: a title, a one-liner and your Items.")
              .foregroundStyle(.secondary)
          }
        }
        if !template.instructions.isEmpty {
          Section {
            Text(template.instructions)
          } header: {
            Text(template: "Instructions")
          }
        }
        if !template.sections.isEmpty {
          Section {
            ForEach(template.sections, id: \.heading) { section in
              VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(section.heading)
                if !section.focus.isEmpty {
                  Text(section.focus)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
              }
            }
          } header: {
            Text(template: "Sections")
          }
        }
        TemplatePreviewSection(
          template: template,
          useForNote: { noteID in
            try await actions.rewrite(noteID, .template(template.id))
            dismiss()
          },
          makeDefault: { mode in
            templates.setDefault(template.id, for: mode)
            dismiss()
          })
      }
      .navigationTitle(template.name)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button {
            dismiss()
          } label: {
            Text(template: "Close")
          }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button {
            duplicated(
              template.duplicate(
                named: templateString("\(template.name) copy")))
          } label: {
            Text(template: "Make a Copy")
          }
        }
      }
    }
  }
}
