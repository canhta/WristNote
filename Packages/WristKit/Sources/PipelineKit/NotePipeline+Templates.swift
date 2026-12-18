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

  /// Writes a ready Note again from its stored transcript with another
  /// Template, without transcribing. Its title, one-liner, sections and
  /// flagged Marks are replaced, and its Items are updated in place: an Item
  /// that already reached a Destination stays exactly as it is, and a new
  /// Item that repeats it is dropped. Nothing is sent to a Destination; the
  /// Watch gets the new Note. The Template chosen this way stays with the
  /// Note if it is made again. On any failure the Note is unchanged.
  public func rewrite(noteID: UUID, with rewrite: TemplateRewrite) async throws {
    guard let note = try note(noteID), note.status == .ready else {
      throw RewriteError.noteNotReady
    }
    let resolved = try template(for: rewrite)
    let (result, marks) = try await extract(note, with: resolved.template)
    let kept = note.orderedItems.filter { !$0.deliveredTo.isEmpty }
    let drafted = result.draft.validatedItems(
      mappedThrough: OffsetMap(spans: []), recordedAt: note.recordedAt, timeZone: timeZone()
    ).filter { content in !kept.contains { $0.repeats(content) } }
    for item in note.orderedItems where item.deliveredTo.isEmpty {
      modelContext.delete(item)
    }
    note.items =
      kept.enumerated().map { position, item in
        item.position = position
        return item
      } + drafted.enumerated().map { Item(position: kept.count + $0.offset, content: $0.element) }
    note.title = result.draft.title
    note.oneLiner = result.draft.oneLiner
    note.sections = result.draft.validatedSections
    note.flaggedMarks = result.draft.validatedFlags(for: marks)
    note.appliedTemplate = resolved.applied
    note.usage = note.usage.adding(result.usage)
    if let written = result.stages?.writing {
      note.stages = NoteStages(transcription: note.stages?.transcription, writing: written)
    }
    try modelContext.save()
    log.info(
      "Note \(noteID, privacy: .public) re-written, kept \(kept.count) delivered items")
    await watch?.send(Delivery(note, audioDirectory: audioDirectory))
  }

  /// What `template` would make of a ready Note, from its stored transcript
  /// and without transcribing. The Note is left as it is, apart from the
  /// call's usage, which is added because it spent the Wearer's key. Nothing
  /// goes to a Destination or the Watch. `template` is taken by value so the
  /// editor can preview a Template it has not saved.
  public func preview(noteID: UUID, template: Template) async throws -> NotePreview {
    guard let note = try note(noteID), note.status == .ready else {
      throw RewriteError.noteNotReady
    }
    let (result, _) = try await extract(note, with: template.limited())
    note.usage = note.usage.adding(result.usage)
    try modelContext.save()
    log.info("Note \(noteID, privacy: .public) previewed")
    return NotePreview(
      title: result.draft.title, oneLiner: result.draft.oneLiner,
      sections: result.draft.validatedSections)
  }

  /// Runs extraction on a Note's stored transcript with `template`.
  private func extract(_ note: Note, with template: Template) async throws -> (
    EngineResult, [MarkContext]
  ) {
    guard let engine = try engine() else { throw RewriteError.noEngine }
    let wearer = profile()
    let marks = FlaggedMarks.contexts(
      marks: note.recording?.markMilliseconds ?? [], segments: note.segments)
    let input = EngineInput(
      noteID: note.id,
      segments: [],
      durationMilliseconds: note.recording?.durationMilliseconds ?? 0,
      mode: note.mode,
      recordedAt: note.recordedAt,
      timeZone: timeZone(),
      wearerName: wearer.name,
      wearerRole: wearer.role,
      vocabulary: [],
      marks: marks,
      eventTitle: note.calendarEvent?.title ?? "",
      noteLanguage: wearer.noteLanguage,
      template: template)
    return (try await engine.extractNote(from: note.segments, input: input), marks)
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

extension Item {
  /// Whether `content` is this Item drafted again: the same kind, drawn from
  /// a Segment this Item also cites.
  fileprivate func repeats(_ content: ItemContent) -> Bool {
    content.kind == kind
      && !Set(content.evidence.segmentIDs).isDisjoint(with: evidence.segmentIDs)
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
