import Foundation
import NoteKit
import Observation
import PipelineKit
import SwiftData
import TransferKit

/// The Wearer's Templates as the screens edit them. Every change is saved at
/// once; the pipeline reads the stored settings for the next Note, and the
/// Watch's names follow them (ADR-0012).
@MainActor @Observable
final class TemplatesModel {
  private(set) var settings: TemplateSettings {
    didSet { settings.store() }
  }

  @ObservationIgnored private let container: ModelContainer?

  init(container: ModelContainer?) {
    self.container = container
    settings = TemplateSettings.stored()
  }

  /// The Templates as the pipeline reads them, with the settings being edited.
  private var wearer: WearerTemplates {
    WearerTemplates(settings: settings, rules: Rule.stored(), profile: Profile.stored())
  }

  /// The language Templates are read in, the way the pipeline reads them.
  var language: TemplateLanguage { wearer.language }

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
    wearer.predicted(for: event, in: container?.mainContext)
  }

  /// Picks the Template for one upcoming event.
  func choose(_ id: TemplateID, for event: CalendarEvent) {
    settings.choose(id, forEventTitled: event.title, startingAt: event.start, now: .now)
  }

  /// Whether the Template a Note was written with has changed since.
  func isOutdated(_ applied: AppliedTemplate) -> Bool {
    settings.isOutdated(applied, in: language)
  }
}
