import Foundation
import NoteKit
import SwiftData
import TransferKit

/// The Wearer's Templates as every reader takes them: their settings, the
/// Rules that pick among them, and the language built-ins are read in (the
/// Wearer's Note language when they chose one, else the app's). The pipeline
/// writing a Note, the Templates screens and the names on the Watch all read
/// them through this, so they never disagree (ADR-0012).
public struct WearerTemplates: Sendable {
  public let settings: TemplateSettings
  public let rules: [Rule]
  public let language: TemplateLanguage

  public init(
    settings: TemplateSettings, rules: [Rule], profile: Profile,
    interface: TemplateLanguage = TemplateLanguage(locale: .current)
  ) {
    self.settings = settings
    self.rules = rules
    language = profile.noteLanguage.templateLanguage(interface: interface)
  }

  /// As they are stored on this device.
  public static func stored(in defaults: UserDefaults = .standard) -> WearerTemplates {
    WearerTemplates(
      settings: .stored(in: defaults), rules: Rule.stored(in: defaults),
      profile: .stored(in: defaults))
  }

  /// The Template the next Recording of `event` would be written with, and
  /// why, with the event's Series looked up in `context` when there is one.
  public func predicted(for event: CalendarEvent, in context: ModelContext?) -> ResolvedTemplate {
    settings.predictedTemplate(
      for: event, series: context.flatMap { try? Series.existing(of: event, in: $0) },
      rules: rules,
      in: language)
  }

  /// What the Watch shows under the Mode while it records, around
  /// `nextEvent`.
  public func watchNames(nextEvent: CalendarEvent?, in context: ModelContext)
    -> WatchTemplateNames
  {
    settings.watchNames(
      rules: rules,
      nextEvent: nextEvent.map { ($0, try? Series.existing(of: $0, in: context)) },
      in: language)
  }
}

extension Series {
  /// The Series of a recurring event if it already has one; nothing is made.
  public static func existing(of event: CalendarEvent?, in context: ModelContext) throws
    -> Series?
  {
    guard let eventID = event?.seriesID else { return nil }
    return try context.fetch(
      FetchDescriptor<Series>(predicate: #Predicate { $0.eventID == eventID })
    ).first
  }
}
