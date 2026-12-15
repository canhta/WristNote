import DesignKit
import NoteKit
import PipelineKit
import SwiftUI

/// The Template a Note was written with, and ways to write it again: with
/// another Template, with an instruction for this Note alone, or, when the
/// Template has changed since, with its new text. Every re-write asks first
/// and says what changes.
struct NoteTemplateSection: View {
  let note: Note
  @Environment(TemplatesModel.self) private var templates
  @Environment(\.templateActions) private var actions
  @State private var pending: Pending?
  @State private var isWriting = false
  @State private var isGivingInstruction = false
  @State private var failure: (any Error)?

  /// A re-write the Wearer has chosen and not yet confirmed.
  private struct Pending: Identifiable {
    let id = UUID()
    let rewrite: TemplateRewrite
    let name: String
  }

  private var applied: AppliedTemplate? { note.appliedTemplate }

  private var appliedName: String {
    guard let applied else { return templates.name(of: .default) }
    return applied.id == nil ? templateString("Your instruction for this Note") : applied.name
  }

  var body: some View {
    Section {
      Label {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
          Text(template: "Written with")
            .font(.footnote)
            .foregroundStyle(.secondary)
          Text(appliedName)
        }
      } icon: {
        Image(systemName: "doc.text")
      }
      .accessibilityElement(children: .combine)
      if let applied, let id = applied.id, templates.isOutdated(applied) {
        Button {
          pending = Pending(rewrite: .template(id), name: templates.name(of: id))
        } label: {
          Label {
            Text(template: "Template changed. Write this Note again")
          } icon: {
            Image(systemName: "arrow.triangle.2.circlepath")
          }
        }
        .disabled(isWriting)
      }
      Menu {
        ForEach(templates.all) { template in
          Button {
            pending = Pending(rewrite: .template(template.id), name: template.name)
          } label: {
            if applied?.id == template.id {
              Label(template.name, systemImage: "checkmark")
            } else {
              Text(template.name)
            }
          }
        }
        Divider()
        Button {
          isGivingInstruction = true
        } label: {
          Label {
            Text(template: "Instruction for This Note…")
          } icon: {
            Image(systemName: "text.bubble")
          }
        }
      } label: {
        Label {
          Text(template: "Write Again With…")
        } icon: {
          Image(systemName: "arrow.clockwise")
        }
      }
      .disabled(isWriting)
      if isWriting {
        HStack(spacing: Spacing.s) {
          ProgressView()
          Text(template: "Writing the Note again…")
        }
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
      }
      if let failure {
        ProblemLabel(failure.templateProblem)
          .font(.subheadline)
      }
    }
    .confirmationDialog(
      Text(template: "Write this Note again with \(pending?.name ?? "")?"),
      isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
      titleVisibility: .visible, presenting: pending
    ) { pending in
      Button {
        write(pending.rewrite)
      } label: {
        Text(template: "Write Again")
      }
      Button(role: .cancel) {
      } label: {
        Text(template: "Cancel")
      }
    } message: { _ in
      RewriteConsequences()
    }
    .sheet(isPresented: $isGivingInstruction) {
      InstructionSheet { instruction in
        write(.oneOff(instruction))
      }
    }
  }

  private func write(_ rewrite: TemplateRewrite) {
    let noteID = note.id
    isWriting = true
    failure = nil
    Task {
      do {
        try await actions.rewrite(noteID, rewrite)
      } catch {
        failure = error
      }
      isWriting = false
    }
  }
}

/// What writing a Note again changes and what it leaves alone, said before it
/// happens.
private struct RewriteConsequences: View {
  var body: some View {
    Text(
      template:
        "The title, summary and sections are replaced, and Items you haven't sent anywhere are written again from the same transcript. Items already sent to Reminders or another app stay as they are and are not sent again. The audio is not transcribed again. This uses your OpenAI key."
    )
  }
}

/// An instruction for one Note: not saved as a Template, and written under the
/// same rules, so it cannot turn off Items.
private struct InstructionSheet: View {
  let write: (String) -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var instruction = ""

  private var trimmed: String { instruction.trimmingCharacters(in: .whitespacesAndNewlines) }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextField(text: $instruction, axis: .vertical) {
            Text(template: "For example: keep it to three lines, and focus on the budget.")
          }
          .lineLimit(4...12)
          .onChange(of: instruction) {
            instruction = String(instruction.prefix(Template.instructionLimit))
          }
        } header: {
          Text(template: "Instruction")
        } footer: {
          Text(
            template:
              "\(instruction.count) of \(Template.instructionLimit) characters. It applies to this Note only and is not saved as a Template. Items are always written the usual way."
          )
        }
        Section {
          RewriteConsequences()
            .foregroundStyle(.secondary)
        }
      }
      .navigationTitle(Text(template: "Instruction for This Note"))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button {
            dismiss()
          } label: {
            Text(template: "Cancel")
          }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button {
            write(trimmed)
            dismiss()
          } label: {
            Text(template: "Write Again")
          }
          .disabled(trimmed.isEmpty)
        }
      }
    }
  }
}
