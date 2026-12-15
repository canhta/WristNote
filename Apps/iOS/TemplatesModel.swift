import Foundation
import NoteKit
import Observation
import PipelineKit
import SwiftData
import TransferKit

/// The Wearer's Templates as the screens edit them. Every change is saved at
/// once, and the Watch is told the names it shows. The pipeline reads the
/// stored settings for the next Note (ADR-0012).
@MainActor @Observable
final class TemplatesModel {
  private(set) var settings: TemplateSettings {
    didSet {
      settings.store()
      publish()
    }
  }

  @ObservationIgnored private let container: ModelContainer?
  @ObservationIgnored private let nextEvent: NextEventModel
  @ObservationIgnored private let outbox: WatchContextOutbox

  init(container: ModelContainer?, nextEvent: NextEventModel, outbox: WatchContextOutbox) {
    self.container = container
    self.nextEvent = nextEvent
    self.outbox = outbox
    settings = TemplateSettings.stored()
  }

  /// The language Templates are read in, the way the pipeline reads them: the
  /// Wearer's Note language, else the app's.
  var language: TemplateLanguage {
    Profile.stored().noteLanguage.templateLanguage(interface: TemplateLanguage(locale: .current))
  }

  var builtIns: [Template] { Template.builtIns(in: language) }
  var custom: [Template] { settings.custom }
  var all: [Template] { settings.all(in: language) }

  func template(_ id: TemplateID) -> Template? {
    settings.template(id, in: language)
  }

  /// What the Wearer calls a Template; a deleted one has no name left.
  func name(of id: TemplateID) -> String {
    template(id)?.name ?? templateString("Deleted Template")
  }

  func save(_ template: Template) {
    settings.save(template)
  }

  func delete(_ id: TemplateID) {
    settings.delete(id)
  }

  /// The Template Notes of `mode` are written with when nothing closer applies.
  func modeDefault(for mode: Mode) -> TemplateID {
    settings.modeDefaults[mode].flatMap { template($0) }?.id ?? .default
  }

  func setDefault(_ id: TemplateID, for mode: Mode) {
    if id == .default {
      settings.modeDefaults[mode] = nil
    } else {
      settings.modeDefaults[mode] = id
    }
  }

  /// The Template the next Recording of `event` would be written with, and why.
  func predicted(for event: CalendarEvent) -> ResolvedTemplate {
    settings.predictedTemplate(
      for: event, series: series(of: event), rules: Rule.stored(), in: language)
  }

  /// Picks the Template for one upcoming event.
  func choose(_ id: TemplateID, for event: CalendarEvent) {
    settings.choose(id, forEventTitled: event.title, startingAt: event.start, now: .now)
  }

  /// Whether the Template a Note was written with has changed since.
  func isOutdated(_ applied: AppliedTemplate) -> Bool {
    settings.isOutdated(applied, in: language)
  }

  /// Tells the Watch which Template names to show, from the Mode defaults,
  /// the Rules and the next event. Called after any of them changes.
  func publish() {
    let next = nextEvent.event.map { (event: $0, series: series(of: $0)) }
    outbox.send(settings.watchNames(rules: Rule.stored(), nextEvent: next, in: language))
  }

  private func series(of event: CalendarEvent) -> Series? {
    guard let eventID = event.seriesID else { return nil }
    return try? container?.mainContext.fetch(
      FetchDescriptor<Series>(predicate: #Predicate { $0.eventID == eventID })
    ).first
  }
}
