import DesignKit
import NoteKit
import PipelineKit
import SwiftUI

/// Writing a ready Note again, with another Template or an instruction for
/// this Note alone: chosen from the Note's More menu or the Details row that
/// says its Template changed, and confirmed first, saying what changes.
@MainActor @Observable
final class NoteRewrite {
  /// A re-write the Wearer has chosen and not yet confirmed.
  struct Pending: Identifiable {
    let id = UUID()
    let rewrite: TemplateRewrite
    let name: String
  }

  var pending: Pending?
  var isGivingInstruction = false
  private(set) var isWriting = false
  private(set) var failure: (any Error)?

  func write(_ rewrite: TemplateRewrite, of noteID: UUID, with commands: NoteCommands) {
    isWriting = true
    failure = nil
    Task {
      do {
        try await commands.rewrite(noteID: noteID, with: rewrite)
      } catch {
        failure = error
      }
      isWriting = false
    }
  }
}

/// The Template a Note was written with, as rows of its Details: its name,
/// an offer to write it again when the Template has changed since, and
/// while it is written again, progress or what went wrong.
struct NoteTemplateRows: View {
  let note: Note
  let rewrite: NoteRewrite
  @Environment(TemplatesModel.self) private var templates
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  private var applied: AppliedTemplate? { note.appliedTemplate }

  private var appliedName: String {
    guard let applied else { return templates.name(of: .default) }
    return applied.id == nil ? templateString("Your instruction for this Note") : applied.name
  }

  var body: some View {
    LabeledContent {
      Text(appliedName)
    } label: {
      Text(template: "Written with")
    }
    if let applied, let id = applied.id, templates.isOutdated(applied) {
      // Why, then the action as a bordered button in the label colour, as
      // every action in a list is, so it never reads as plain text.
      let layout =
        dynamicTypeSize.isAccessibilitySize
        ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.s))
        : AnyLayout(HStackLayout(spacing: Spacing.m))
      layout {
        Text(template: "The Template has changed.")
          .foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, alignment: .leading)
        Button {
          rewrite.pending = .init(rewrite: .template(id), name: templates.name(of: id))
        } label: {
          Text(template: "Write Again")
        }
        .buttonStyle(.bordered)
        .disabled(rewrite.isWriting)
      }
    }
    if rewrite.isWriting {
      HStack(spacing: Spacing.s) {
        ProgressView()
        Text(template: "Writing the Note again…")
      }
      .foregroundStyle(.secondary)
      .accessibilityElement(children: .combine)
    }
    if let failure = rewrite.failure {
      ProblemLabel(failure.templateProblem)
        .font(.subheadline)
    }
  }
}

/// Write Again With…, a submenu of the Note's More menu: every Template, the
/// one it was written with ticked, then an instruction for this Note alone.
struct RewriteMenu: View {
  let note: Note
  let rewrite: NoteRewrite
  @Environment(TemplatesModel.self) private var templates

  var body: some View {
    Menu {
      ForEach(templates.all) { template in
        Button {
          rewrite.pending = .init(rewrite: .template(template.id), name: template.name)
        } label: {
          if note.appliedTemplate?.id == template.id {
            Label(template.name, systemImage: "checkmark")
          } else {
            Text(template.name)
          }
        }
      }
      Divider()
      Button {
        rewrite.isGivingInstruction = true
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
        Image(systemName: "doc.text")
      }
    }
    .disabled(rewrite.isWriting)
  }
}

extension View {
  /// The confirmation before a re-write, and the instruction sheet.
  func noteRewrite(_ rewrite: NoteRewrite, of note: Note) -> some View {
    modifier(NoteRewriteModifier(rewrite: rewrite, note: note))
  }
}

private struct NoteRewriteModifier: ViewModifier {
  @Bindable var rewrite: NoteRewrite
  let note: Note
  @Environment(\.noteCommands) private var commands

  func body(content: Content) -> some View {
    content
      .confirmationDialog(
        Text(template: "Write this Note again with \(rewrite.pending?.name ?? "")?"),
        isPresented: Binding(
          get: { rewrite.pending != nil }, set: { if !$0 { rewrite.pending = nil } }),
        titleVisibility: .visible, presenting: rewrite.pending
      ) { pending in
        Button {
          rewrite.write(pending.rewrite, of: note.id, with: commands)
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
      .sheet(isPresented: $rewrite.isGivingInstruction) {
        InstructionSheet { instruction in
          rewrite.write(.oneOff(instruction), of: note.id, with: commands)
        }
      }
  }
}

/// What writing a Note again changes and what it leaves alone, said before it
/// happens.
private struct RewriteConsequences: View {
  var body: some View {
    Text(
      template:
        "The title, summary, sections and unsent Items are rewritten from the transcript. Items already sent stay and aren’t sent again. Uses your OpenAI key."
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
            Text(template: "For example: three lines, focus on the budget.")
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
              "\(instruction.count) of \(Template.instructionLimit) characters. For this Note only. Items are written as usual."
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
