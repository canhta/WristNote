import Foundation
import NoteKit
import TransferKit

extension TemplateSettings {
  /// The Template a meeting Recording of `event` would be written with if it
  /// started now, by the same precedence as when the Note is written, from
  /// what is known before the Recording: the choice for the event, the
  /// event's Series default (`series`), and the Rules on its title and invitees. A word
  /// Rule cannot match yet.
  public func predictedTemplate(
    for event: CalendarEvent, series: Series?, rules: [Rule],
    in language: TemplateLanguage
  ) -> ResolvedTemplate {
    resolve(
      TemplateContext(
        chosen: choice(forEventTitled: event.title, startingAt: event.start),
        seriesDefault: series?.defaultTemplate,
        subject: RuleSubject(
          seriesID: series?.id, mode: .meeting, event: event.context, texts: [])),
      rules: rules, in: language)
  }

  /// What the Watch shows under the Mode: the Template each Mode is written
  /// with, and the one predicted for `nextEvent`. Default is left unnamed: a
  /// name under the ring is worth showing only when it is not the usual Note.
  public func watchNames(
    rules: [Rule], nextEvent: (event: CalendarEvent, series: Series?)?,
    in language: TemplateLanguage
  ) -> WatchTemplateNames {
    let modes: [(Mode, String)] = [Mode.memo, .meeting, .lecture].compactMap { mode in
      let template = resolve(
        TemplateContext(
          subject: RuleSubject(seriesID: nil, mode: mode, event: nil, texts: [])),
        rules: rules, in: language
      ).template
      return template.id == .default ? nil : (mode, template.name)
    }
    return WatchTemplateNames(
      modes: Dictionary(uniqueKeysWithValues: modes),
      nextEvent: nextEvent.map { next in
        let template = predictedTemplate(
          for: next.event, series: next.series, rules: rules, in: language
        ).template
        return WatchTemplateNames.Event(
          start: next.event.start, end: next.event.end,
          templateName: template.id == .default ? nil : template.name)
      })
  }
}
