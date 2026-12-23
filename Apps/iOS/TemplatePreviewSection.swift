import DesignKit
import EngineKit
import NoteKit
import PipelineKit
import SwiftData
import SwiftUI

/// The Template applied to one of the Wearer's Notes, re-written from its
/// stored transcript without changing the Note, so the effect is seen before
/// the Template is saved or chosen. After a preview the Wearer uses it for
/// that Note, or makes it the default for the Note's Mode.
struct TemplatePreviewSection: View {
  /// The Template as it stands now, saved or not.
  let template: Template
  /// Whether the Template says enough to preview.
  var isReady = true
  /// Saves the Template if needed, then writes the Note with it.
  let useForNote: (UUID) async throws -> Void
  /// Saves the Template if needed, then makes it the default for the Mode.
  let makeDefault: (Mode) -> Void

  @Environment(\.noteCommands) private var commands
  @Query(sort: \Note.recordedAt, order: .reverse) private var notes: [Note]
  @State private var noteID: UUID?
  @State private var phase = Phase.idle
  @State private var remedy: SetupRemedy?
  @Environment(EngineSetup.self) private var engineSetup
  @Environment(Deletions.self) private var deletions

  private enum Phase {
    case idle
    case working
    case applying
    case showing(NotePreview, noteID: UUID, mode: Mode)
    case failed(any Error)
  }

  private var candidates: [Note] {
    deletions.listed(notes).filter { $0.status == .ready && $0.segments.hasWords }
  }

  private var selected: Note? {
    candidates.first { $0.id == noteID } ?? candidates.first
  }

  /// Why the Template can't be previewed now, said before it is tried.
  private var block: SectionsBlock? {
    template.asksForSections ? engineSetup.sectionsBlock : nil
  }

  private var isWorking: Bool {
    switch phase {
    case .working, .applying: true
    default: false
    }
  }

  var body: some View {
    Section {
      if candidates.isEmpty {
        Text(template: "Record a Note to preview this Template.")
          .foregroundStyle(.secondary)
      } else {
        Picker(
          selection: Binding(get: { selected?.id }, set: { noteID = $0 })
        ) {
          ForEach(candidates) { note in
            Text(Self.title(of: note)).tag(Optional(note.id))
          }
        } label: {
          Text(template: "Try it on")
        }
        .tint(.secondary)
        if let block {
          problem(Text(block.reason()), remedy: block.remedy)
        } else {
          previewRows
        }
      }
    } header: {
      Text(template: "Preview")
    } footer: {
      Text(
        template:
          "A preview rewrites a Note without changing it, using your OpenAI key."
      )
    }
    .remedySheet($remedy)
    .onChange(of: template) { phase = .idle }
  }

  /// Why there is no preview, and the row that does something about it.
  @ViewBuilder private func problem(_ why: Text, remedy: SetupRemedy?) -> some View {
    ProblemLabel(why)
      .font(.subheadline)
    if let remedy {
      Button(remedy.fullTitle(), systemImage: remedy.systemImage) {
        phase = .idle
        self.remedy = remedy
      }
    }
  }

  /// Preview, then what it made of the Note and what to do with it.
  @ViewBuilder private var previewRows: some View {
    Button {
      guard let note = selected else { return }
      preview(note)
    } label: {
      Label {
        Text(template: "Preview")
      } icon: {
        Image(systemName: "eye")
      }
    }
    .disabled(!isReady || isWorking)
    switch phase {
    case .idle:
      EmptyView()
    case .working, .applying:
      HStack(spacing: Spacing.s) {
        ProgressView()
        if case .applying = phase {
          Text(template: "Writing the Note again…")
        } else {
          Text(template: "Writing a preview…")
        }
      }
      .foregroundStyle(.secondary)
      .accessibilityElement(children: .combine)
    case .failed(let error):
      problem(
        error.templateProblem,
        remedy: error.templateRemedy(keySaved: engineSetup.hasOpenAIKey))
    case .showing(let result, let noteID, let mode):
      PreviewResult(result: result, template: template)
      Button {
        Task { await use(on: noteID) }
      } label: {
        Label {
          Text(template: "Use for This Note")
        } icon: {
          Image(systemName: "checkmark.circle")
        }
      }
      if mode != .auto {
        Button {
          makeDefault(mode)
        } label: {
          Label {
            Text(template: "Make Default for \(mode.templateName)")
          } icon: {
            Image(systemName: "star")
          }
        }
      }
    }
  }

  private func preview(_ note: Note) {
    let noteID = note.id
    let mode = note.mode
    let template = template
    phase = .working
    Task {
      do {
        let result = try await commands.preview(noteID: noteID, template: template)
        phase = .showing(result, noteID: noteID, mode: mode)
      } catch {
        phase = .failed(error)
      }
    }
  }

  private func use(on noteID: UUID) async {
    phase = .applying
    do {
      try await useForNote(noteID)
    } catch {
      phase = .failed(error)
    }
  }

  static func title(of note: Note) -> String {
    let title = note.status.title(for: note.title, mode: note.mode, recordedAt: note.recordedAt)
    return "\(title) · \(note.recordedAt.formatted(.dateTime.day().month()))"
  }
}

/// What a preview made of a Note: its title, one-liner and sections.
private struct PreviewResult: View {
  let result: NotePreview
  let template: Template

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.s) {
      Text(result.title)
        .font(.headline)
      if !result.oneLiner.isEmpty {
        Text(result.oneLiner)
      }
      ForEach(result.sections, id: \.heading) { section in
        VStack(alignment: .leading, spacing: Spacing.xxs) {
          Text(section.heading)
            .font(.subheadline.weight(.semibold))
          Text(section.text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
      }
      if template.sections.isEmpty && result.sections.isEmpty {
        Text(template: "This Template adds no sections.")
          .font(.footnote)
          .foregroundStyle(.secondary)
      }
    }
    .accessibilityElement(children: .contain)
  }
}
