import DestinationKit
import EngineKit
import Foundation
import NoteKit
import SwiftData
import os

/// How a Note is re-written with another Template: a Template from the
/// Wearer's list, or an instruction for this Note alone.
public enum TemplateRewrite: Hashable, Sendable {
  case template(TemplateID)
  /// Instructions the Wearer gives once, never saved as a Template. They go
  /// to the Engine under the same fixed rules as any Template.
  case oneOff(String)
}

/// What a Template would make of a Note's title, one-liner and sections, shown
/// before the Wearer chooses it. Nothing in it is stored.
public struct NotePreview: Hashable, Sendable {
  public var title: String
  public var oneLiner: String
  public var sections: [NoteSection]
}

/// Why a Note could not be re-written. The Note is left as it was.
public enum RewriteError: Error, Hashable, Sendable {
  /// Only a ready Note can be re-written.
  case noteNotReady
  /// Nothing can write the sections now, and why.
  case blocked(SectionsBlock)
  /// The Note's Recording holds no words to write from.
  case nothingHeard
  /// The Engine wrote no sections though the Template asks for some.
  case nothingWritten
  /// The app has no pipeline to ask.
  case unavailable
  /// The Template is not among the Wearer's.
  case templateNotFound
  /// The one-off instruction is empty once trimmed.
  case emptyInstructions
}

/// Choosing the Template a Note is written with, and re-writing a Note with
/// another one from its stored transcript (ADR-0012).
extension NotePipeline {
  /// The Wearer's Templates as they stand now.
  func wearerTemplates() -> WearerTemplates {
    WearerTemplates(
      settings: templates(), rules: rules(), profile: profile(), interface: interfaceLanguage())
  }

  /// The Template a Recording is first written with, from what is known
  /// before the Engine runs: a Template already chosen for the Note, or
  /// picked for its event, the Series, Rules on the event, and the Mode when
  /// the Recording's Mode is already known.
  func resolveTemplate(
    for note: Note, recording: Recording, event: CalendarEvent?
  ) throws -> ResolvedTemplate {
    if let kept = note.appliedTemplate, kept.source == .note || kept.source == .oneOff {
      return ResolvedTemplate(template: kept.template, source: kept.source)
    }
    return try resolvedTemplate(
      event: event,
      mode: recording.mode.known(durationMilliseconds: recording.durationMilliseconds),
      texts: [])
  }

  /// The Template once the first draft is in: the Mode is known and the
  /// Rules can read the Note's words. Nil when the first choice stands, as a
  /// choice made for the Note always does.
  func refinedTemplate(
    _ first: ResolvedTemplate, draft: NoteDraft, mode: Mode, event: CalendarEvent?
  ) throws -> ResolvedTemplate? {
    guard first.source != .note, first.source != .oneOff else { return nil }
    let refined = try resolvedTemplate(
      event: event, mode: mode,
      texts: [draft.title, draft.oneLiner] + draft.items.map(\.text) + draft.segments.map(\.text))
    return refined.template == first.template ? nil : refined
  }

  /// The Template precedence picks for a Recording around `event`, in
  /// `mode` when it is known, with Rules read against `texts`. A Template
  /// chosen for the event comes first; a Template chosen for the Note is
  /// the callers' to keep.
  private func resolvedTemplate(
    event: CalendarEvent?, mode: Mode?, texts: [String]
  ) throws -> ResolvedTemplate {
    let wearer = wearerTemplates()
    let settings = wearer.settings
    let series = try Series.existing(of: event, in: modelContext)
    return settings.resolve(
      TemplateContext(
        chosen: event.flatMap { settings.choice(forEventTitled: $0.title, startingAt: $0.start) },
        seriesDefault: series?.defaultTemplate,
        subject: RuleSubject(seriesID: series?.id, mode: mode, event: event?.context, texts: texts)
      ),
      rules: wearer.rules, in: wearer.language)
  }

  /// Writes a ready Note's sections again with another Template, or a
  /// one-off instruction, by the summary pass alone: from its stored
  /// transcript and Items, without transcribing or extracting. Its title,
  /// one-liner, Items and flagged Marks never change, so nothing is sent to
  /// a Destination; the Watch gets the Note with its new sections. The
  /// choice is kept on the Note (its `AppliedTemplate`) and stays with it if
  /// the Note is made again. On any failure the Note is unchanged, and one
  /// deleted or made again by then is `noteNotReady`.
  public func rewrite(noteID: UUID, with rewrite: TemplateRewrite) async throws {
    guard try note(noteID)?.status == .ready else { throw RewriteError.noteNotReady }
    let resolved = try template(for: rewrite)
    let (note, written) = try await sections(of: noteID, with: resolved.template)
    note.sections = written.sections.validated
    note.appliedTemplate = resolved.applied
    note.stages?.sections = written.writing
    note.problem = nil
    try modelContext.save()
    log.info("Note \(noteID, privacy: .public) given another Template")
    let delivery = Delivery(note, audioDirectory: audioDirectory)
    await watch?.send(delivery)
  }

  /// What `template` would make of a ready Note's sections, from its stored
  /// transcript and Items. The Note is left as it is, apart from the call's
  /// usage, which is added because it spent the Wearer's key. Nothing goes to
  /// a Destination or the Watch. `template` is taken by value so the editor
  /// can preview a Template it has not saved.
  public func preview(noteID: UUID, template: Template) async throws -> NotePreview {
    let (note, written) = try await sections(of: noteID, with: template.limited())
    try modelContext.save()
    log.info("Note \(noteID, privacy: .public) previewed")
    return NotePreview(
      title: note.title, oneLiner: note.oneLiner, sections: written.sections.validated)
  }

  /// The summary pass on a ready Note, and the Note as it is after it, with
  /// what the call cost added; no call for a Template that asks for nothing.
  /// A pass that wrote nothing the Note can hold is a failure.
  private func sections(of noteID: UUID, with template: Template) async throws
    -> (note: Note, written: SectionsResult)
  {
    guard let note = try note(noteID), note.status == .ready else {
      throw RewriteError.noteNotReady
    }
    guard template.asksForSections else { return (note, .none) }
    guard note.segments.hasWords else { throw RewriteError.nothingHeard }
    let engine: any Engine
    do {
      engine = try self.engine()
    } catch {
      throw RewriteError.blocked(.engine(error))
    }
    // An unwritten Note has no one-liner or Items in the Note language to go
    // by, and its title may be an event's: its transcript says the language.
    var noteLanguage = profile().noteLanguage
    if note.isUnwritten, noteLanguage == .automatic {
      switch SpokenLanguage.recognised(in: note.segments.map(\.text).joined(separator: "\n")) {
      case .english: noteLanguage = .english
      case .vietnamese: noteLanguage = .vietnamese
      }
    }
    let input = SectionsInput(
      noteID: noteID, mode: note.mode, noteLanguage: noteLanguage,
      title: note.title, oneLiner: note.oneLiner,
      items: note.orderedItems.map { SectionsInput.Item(kind: $0.kind, text: $0.text) },
      segments: note.segments, template: template)
    let madeAt = note.processedAt
    // A Note made again meanwhile has another transcript than the one sent.
    guard
      let run = try await awaiting(noteID, in: .ready, { try await engine.writeSections(input) }),
      run.note.processedAt == madeAt
    else { throw RewriteError.noteNotReady }
    let written: SectionsResult
    do {
      written = try run.outcome.get()
    } catch let block as SectionsBlock {
      throw RewriteError.blocked(block)
    }
    run.note.usage = run.note.usage.adding(written.usage)
    guard !written.sections.validated.isEmpty else {
      try modelContext.save()
      throw RewriteError.nothingWritten
    }
    return (run.note, written)
  }

  /// The Template a re-write asks for, in the Wearer's language.
  private func template(for rewrite: TemplateRewrite) throws -> ResolvedTemplate {
    switch rewrite {
    case .template(let id):
      let wearer = wearerTemplates()
      guard let template = wearer.settings.template(id, in: wearer.language) else {
        throw RewriteError.templateNotFound
      }
      return ResolvedTemplate(template: template.limited(), source: .note)
    case .oneOff(let instructions):
      let template = Template(id: .oneOff, name: "", instructions: instructions).limited()
      guard !template.instructions.isEmpty else { throw RewriteError.emptyInstructions }
      return ResolvedTemplate(template: template, source: .oneOff)
    }
  }
}

extension [NoteSection] {
  /// The sections as they may be stored: each with a heading and something
  /// under it, at most as many as a Template may ask for.
  var validated: [NoteSection] {
    map {
      NoteSection(
        heading: $0.heading.trimmingCharacters(in: .whitespacesAndNewlines),
        text: $0.text.trimmingCharacters(in: .whitespacesAndNewlines))
    }
    .filter { !$0.heading.isEmpty && !$0.text.isEmpty }
    .prefix(Template.sectionLimit)
    .map { $0 }
  }
}
