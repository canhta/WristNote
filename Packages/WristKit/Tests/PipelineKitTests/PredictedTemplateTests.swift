import Foundation
import NoteKit
import Testing

@testable import PipelineKit

/// The Template the iPhone predicts for the next event and for each Mode, as
/// the next-event card and the Watch show it (ADR-0012).
@Suite struct PredictedTemplateTests {
  let start = Date(timeIntervalSince1970: 1_800_000_000)
  var event: CalendarEvent {
    CalendarEvent(
      title: "Daily stand-up", start: start, end: start.addingTimeInterval(900), isAllDay: false,
      attendees: ["Mai Tran"], seriesID: "daily")
  }

  @Test func aChoiceForTheEventBeatsTheSeriesWhichBeatsARuleWhichBeatsTheModeDefault() {
    let series = Series(eventID: "daily", title: "Daily stand-up")
    var settings = TemplateSettings(modeDefaults: [.meeting: .interview])
    let rules = [Rule(when: .eventWord("stand-up"), useTemplate: .standUp)]

    func predicted() -> ResolvedTemplate {
      settings.predictedTemplate(for: event, series: series, rules: rules, in: .english)
    }
    #expect(predicted().template.id == .standUp)
    #expect(predicted().source == .rule)
    series.defaultTemplate = .customerCall
    #expect(predicted().source == .series)
    #expect(predicted().template.id == .customerCall)
    settings.choose(.brainstorm, forEventTitled: event.title, startingAt: start, now: start)
    #expect(predicted().template.id == .brainstorm)
    #expect(predicted().source == .note)
  }

  @Test func withNothingElseTheModeDefaultAndThenDefaultApply() {
    var settings = TemplateSettings()
    #expect(
      settings.predictedTemplate(for: event, series: nil, rules: [], in: .english).source
        == .default)
    settings.modeDefaults[.meeting] = .oneOnOne
    let predicted = settings.predictedTemplate(for: event, series: nil, rules: [], in: .vietnamese)
    #expect(predicted.template == Template.builtIn(.oneOnOne, in: .vietnamese))
  }

  @Test func theWatchGetsOneNamePerModeAndTheNextEventsName() {
    let settings = TemplateSettings(modeDefaults: [.lecture: .lecture, .meeting: .oneOnOne])
    let rules = [Rule(when: .mode(.memo), useTemplate: .brainstorm)]

    let names = settings.watchNames(
      rules: rules, nextEvent: (event, nil), in: .english)

    #expect(names.name(for: .memo, at: .distantPast) == "Brainstorm / Project review")
    #expect(names.name(for: .meeting, at: .distantPast) == "1:1")
    #expect(names.name(for: .lecture, at: .distantPast) == "Lecture / Class")
    #expect(names.name(for: .auto, at: .distantPast) == "Brainstorm / Project review")
    #expect(names.name(for: .meeting, at: start) == "1:1", "no Rule or choice names this event")
    #expect(names.nextEvent?.templateName == "1:1")
  }

  @Test func theWatchNamesNoTemplateWhereTheDefaultApplies() {
    let settings = TemplateSettings(modeDefaults: [.meeting: .oneOnOne])

    let names = settings.watchNames(rules: [], nextEvent: (event, nil), in: .english)

    #expect(names.name(for: .memo, at: .distantPast) == nil)
    #expect(names.name(for: .lecture, at: .distantPast) == nil)
    #expect(names.name(for: .meeting, at: .distantPast) == "1:1")

    let plain = TemplateSettings().watchNames(rules: [], nextEvent: (event, nil), in: .english)
    #expect(plain.nextEvent?.templateName == nil)
    #expect(plain.name(for: .meeting, at: start) == nil)
  }
}
