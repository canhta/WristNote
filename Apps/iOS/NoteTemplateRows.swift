import DesignKit
import EngineKit
import NoteKit
import PipelineKit
import SwiftUI

/// Writing a ready Note again, with another Template or an instruction for
/// this Note alone: chosen from the Note's More menu or the Details row that
/// says its Template changed, and confirmed first where it was chosen.
@MainActor @Observable
final class NoteRewrite {
  /// Where a re-write was chosen, which its confirmation points at.
  enum Source {
    case details
    case menu
    /// Where the sections the Note was made without would be.
    case sections
  }

  /// A re-write the Wearer has chosen and not yet confirmed.
  struct Pending: Identifiable {
    let id = UUID()
    let rewrite: TemplateRewrite
    let name: String
    let source: Source
    /// Whether the Engine writes it: a Template that asks for nothing, such as
    /// Standard, needs none.
    var needsEngine = true
  }

  /// A re-write that did not work; the Note is unchanged.
  struct Failure {
    let error: any Error
    let rewrite: TemplateRewrite
  }

  var pending: Pending?
  var isGivingInstruction = false
  private(set) var isWriting = false
  private(set) var failure: Failure?
  /// Where the re-write under way, or the last one, was started: its progress
  /// and what went wrong show there.
  private(set) var source = Source.menu

  /// Whether there is something to say where `source` is.
  func hasStatus(at source: Source) -> Bool {
    self.source == source && (isWriting || failure != nil)
  }

  func clearFailure() {
    failure = nil
  }

  func write(
    _ rewrite: TemplateRewrite, of noteID: UUID, from source: Source, with commands: NoteCommands
  ) {
    self.source = source
    isWriting = true
    failure = nil
    Task {
      do {
        try await commands.rewrite(noteID: noteID, with: rewrite)
      } catch {
        failure = Failure(error: error, rewrite: rewrite)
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
          rewrite.pending = .init(
            rewrite: .template(id), name: templates.name(of: id), source: .details,
            needsEngine: templates.template(id)?.asksForSections ?? true)
        } label: {
          Text(template: "Write Again")
        }
        .buttonStyle(.bordered)
        .disabled(rewrite.isWriting)
        .rewriteConfirmation(rewrite, of: note, from: .details)
      }
    }
    if rewrite.hasStatus(at: .details) {
      RewriteStatus(note: note, rewrite: rewrite)
    }
  }
}

/// In place of the sections a Note was made without: that its Template was
/// not used, why, and what the Wearer does about it, Write Again once nothing
/// stops it.
struct MissingSections: View {
  let note: Note
  let rewrite: NoteRewrite
  @Environment(\.noteCommands) private var commands
  @Environment(\.openRemedy) private var openRemedy
  @Environment(EngineSetup.self) private var engineSetup

  private var block: SectionsBlock? { engineSetup.sectionsBlock }

  /// What stops the sections now, or what went wrong when the Note was made.
  private var reason: String? { block?.reason() ?? note.problem?.wearerText() }

  private var remedy: SetupRemedy? {
    block?.remedy ?? note.problem?.remedy(keySaved: engineSetup.hasOpenAIKey)
  }

  var body: some View {
    if let applied = note.appliedTemplate {
      VStack(alignment: .leading, spacing: Spacing.s) {
        if applied.id == nil {
          Text(template: "Your instruction wasn’t used.")
        } else {
          Text(template: "Not written with “\(applied.name)”.")
        }
        if rewrite.hasStatus(at: .sections) {
          RewriteStatus(note: note, rewrite: rewrite)
        } else {
          if let reason {
            Text(reason)
              .foregroundStyle(.secondary)
          }
          Group {
            if let remedy {
              Button(remedy.title()) { openRemedy.wrappedValue = remedy }
            } else {
              Button {
                rewrite.write(
                  applied.id.map(TemplateRewrite.template) ?? .oneOff(applied.instructions),
                  of: note.id, from: .sections, with: commands)
              } label: {
                Text(template: "Write Again")
              }
              .disabled(rewrite.isWriting)
            }
          }
          .buttonStyle(.bordered)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}

/// A re-write under way, or what went wrong and what the Wearer does about it:
/// its remedy, or Write Again.
struct RewriteStatus: View {
  let note: Note
  let rewrite: NoteRewrite
  @Environment(\.noteCommands) private var commands
  @Environment(\.openRemedy) private var openRemedy
  @Environment(EngineSetup.self) private var engineSetup

  var body: some View {
    if rewrite.isWriting {
      HStack(spacing: Spacing.s) {
        ProgressView()
        Text(template: "Writing the Note again…")
      }
      .foregroundStyle(.secondary)
      .accessibilityElement(children: .combine)
    } else if let failure = rewrite.failure {
      VStack(alignment: .leading, spacing: Spacing.s) {
        ProblemLabel(failure.error.templateProblem)
        Group {
          if let remedy = failure.error.templateRemedy(keySaved: engineSetup.hasOpenAIKey) {
            Button(remedy.title()) {
              rewrite.clearFailure()
              openRemedy.wrappedValue = remedy
            }
          } else {
            Button {
              rewrite.write(failure.rewrite, of: note.id, from: rewrite.source, with: commands)
            } label: {
              Text(template: "Write Again")
            }
          }
        }
        .buttonStyle(.bordered)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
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
          rewrite.pending = .init(
            rewrite: .template(template.id), name: template.name, source: .menu,
            needsEngine: template.asksForSections)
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
  /// The instruction sheet.
  func noteRewrite(_ rewrite: NoteRewrite, of note: Note) -> some View {
    modifier(NoteRewriteModifier(rewrite: rewrite, note: note))
  }

  /// The confirmation of a re-write chosen from `source`, pointing at it.
  func rewriteConfirmation(
    _ rewrite: NoteRewrite, of note: Note, from source: NoteRewrite.Source
  ) -> some View {
    modifier(RewriteConfirmation(rewrite: rewrite, note: note, source: source))
  }
}

private struct NoteRewriteModifier: ViewModifier {
  @Bindable var rewrite: NoteRewrite
  let note: Note
  @Environment(\.noteCommands) private var commands

  func body(content: Content) -> some View {
    content
      .sheet(isPresented: $rewrite.isGivingInstruction) {
        InstructionSheet { instruction in
          rewrite.write(.oneOff(instruction), of: note.id, from: .menu, with: commands)
        }
      }
  }
}

/// Before a re-write: Write Again, or, while the Engine it needs can't run, why
/// and its remedy, since it would only fail.
private struct RewriteConfirmation: ViewModifier {
  let rewrite: NoteRewrite
  let note: Note
  let source: NoteRewrite.Source
  @Environment(\.noteCommands) private var commands
  @Environment(\.openRemedy) private var openRemedy
  @Environment(EngineSetup.self) private var engineSetup

  private var block: SectionsBlock? {
    rewrite.pending?.needsEngine == true ? engineSetup.sectionsBlock : nil
  }

  func body(content: Content) -> some View {
    content
      .confirmationDialog(
        Text(template: "Write this Note again with \(rewrite.pending?.name ?? "")?"),
        isPresented: Binding(
          get: { rewrite.pending?.source == source },
          set: { if !$0 { rewrite.pending = nil } }),
        titleVisibility: .visible, presenting: rewrite.pending
      ) { pending in
        if let remedy = block?.remedy {
          Button(remedy.title()) { openRemedy.wrappedValue = remedy }
        } else {
          Button {
            rewrite.write(pending.rewrite, of: note.id, from: pending.source, with: commands)
          } label: {
            Text(template: "Write Again")
          }
        }
        Button(role: .cancel) {
        } label: {
          Text(template: "Cancel")
        }
      } message: { _ in
        if let block {
          Text(block.reason())
        } else {
          RewriteConsequences(
            removesSections: rewrite.pending?.needsEngine == false && !note.sections.isEmpty)
        }
      }
  }
}

/// What writing a Note again removes and leaves alone, said before it happens.
private struct RewriteConsequences: View {
  /// The Template asks for no sections, and the Note has some.
  var removesSections = false

  var body: some View {
    if removesSections {
      Text(template: "The Note’s sections are removed. Items already sent stay as they are.")
    } else {
      Text(template: "Items already sent stay as they are.")
    }
  }
}

/// An instruction for one Note: not saved as a Template, and written under the
/// same rules, so it cannot turn off Items.
private struct InstructionSheet: View {
  let write: (String) -> Void
  @Environment(\.dismiss) private var dismiss
  @Environment(EngineSetup.self) private var engineSetup
  @State private var instruction = ""
  @State private var remedy: SetupRemedy?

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
        } footer: {
          Text(
            template:
              "\(instruction.count) of \(Template.instructionLimit) characters. For this Note only. Items are written as usual."
          )
        }
        Section {
          // What stops it is said before the words are sent, not after.
          if let block = engineSetup.sectionsBlock {
            ProblemLabel(Text(block.reason()))
            Button(block.remedy.fullTitle(), systemImage: block.remedy.systemImage) {
              remedy = block.remedy
            }
          } else {
            RewriteConsequences()
              .foregroundStyle(.secondary)
          }
        }
      }
      .remedySheet($remedy)
      .navigationTitle(Text(template: "Instruction"))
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
          .disabled(trimmed.isEmpty || engineSetup.sectionsBlock != nil)
        }
      }
    }
  }
}
