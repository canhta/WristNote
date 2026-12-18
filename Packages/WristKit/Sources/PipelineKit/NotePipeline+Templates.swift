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
  /// No Engine is set up.
  case noEngine
  /// The Template is not among the Wearer's.
  case templateNotFound
  /// The one-off instruction is empty once trimmed.
  case emptyInstructions
}

/// Choosing the Template a Note is written with, and re-writing a Note with
/// another one from its stored transcript (ADR-0012).
extension NotePipeline {
  /// The language built-in Templates are read in: the Wearer's Note language
  /// when they chose one, else the app's.
  func templateLanguage() -> TemplateLanguage {
    profile().noteLanguage.templateLanguage(interface: interfaceLanguage())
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
    _ first: ResolvedTemplate, draft: NoteDraft, mode: Mode, recording: Recording,
    event: CalendarEvent?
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
    let settings = templates()
    let series = try existingSeries(of: event)
    return settings.resolve(
      TemplateContext(
        chosen: event.flatMap { settings.choice(forEventTitled: $0.title, startingAt: $0.start) },
        seriesDefault: series?.defaultTemplate,
        subject: RuleSubject(seriesID: series?.id, mode: mode, event: event?.context, texts: texts)
      ),
      rules: rules(), in: templateLanguage())
  }

  /// The Series of a recurring event if it already has one; nothing is made.
  func existingSeries(of event: CalendarEvent?) throws -> Series? {
    guard let eventID = event?.seriesID else { return nil }
    return try modelContext.fetch(
      FetchDescriptor<Series>(predicate: #Predicate { $0.eventID == eventID })
    ).first
  }

  /// Chooses another Template, or a one-off instruction, for a ready Note.
  /// The choice is kept on the Note (its `AppliedTemplate`) and stays with
  /// it if the Note is made again. No Engine writes with a Template yet
  /// (ADR-0012, #102), so nothing else of the Note changes and no Engine is
  /// called. On any failure the Note is unchanged.
  public func rewrite(noteID: UUID, with rewrite: TemplateRewrite) async throws {
    guard let note = try note(noteID), note.status == .ready else {
      throw RewriteError.noteNotReady
    }
    note.appliedTemplate = try template(for: rewrite).applied
    try modelContext.save()
    log.info("Note \(noteID, privacy: .public) given another Template")
  }

  /// What `template` would make of a ready Note's title, one-liner and
  /// sections. No Engine writes with a Template yet (#102), so it is the
  /// Note as it is, and nothing is spent. `template` is taken by value so
  /// the editor can preview a Template it has not saved.
  public func preview(noteID: UUID, template: Template) async throws -> NotePreview {
    guard let note = try note(noteID), note.status == .ready else {
      throw RewriteError.noteNotReady
    }
    return NotePreview(title: note.title, oneLiner: note.oneLiner, sections: note.sections)
  }

  /// The Template a re-write asks for, in the Wearer's language.
  private func template(for rewrite: TemplateRewrite) throws -> ResolvedTemplate {
    switch rewrite {
    case .template(let id):
      guard let template = templates().template(id, in: templateLanguage()) else {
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

extension NoteDraft {
  /// The draft's sections as they may be stored: each with a heading and
  /// something under it, at most as many as a Template may ask for.
  var validatedSections: [NoteSection] {
    sections.map {
      NoteSection(
        heading: $0.heading.trimmingCharacters(in: .whitespacesAndNewlines),
        text: $0.text.trimmingCharacters(in: .whitespacesAndNewlines))
    }
    .filter { !$0.heading.isEmpty && !$0.text.isEmpty }
    .prefix(Template.sectionLimit)
    .map { $0 }
  }
}
