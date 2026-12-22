import Foundation
import Testing

@testable import NoteKit

/// Templates: the built-ins, the Wearer's own, and which one a Note is
/// written with (ADR-0012).
@Suite struct TemplateTests {
  let series = UUID()
  let standUpEvent = CalendarContext(title: "Daily stand-up", attendees: ["Lan Nguyễn", "Huy"])

  func subject(
    series: UUID? = nil, mode: Mode? = .meeting, event: CalendarContext? = nil,
    texts: [String] = []
  ) -> RuleSubject {
    RuleSubject(seriesID: series, mode: mode, event: event, texts: texts)
  }

  func resolve(
    _ context: TemplateContext, rules: [Rule] = [], settings: TemplateSettings = TemplateSettings(),
    language: TemplateLanguage = .english
  ) -> ResolvedTemplate {
    settings.resolve(context, rules: rules, in: language)
  }

  // MARK: - Built-ins

  @Test func everyBuiltInIsWrittenInBothLanguagesWithTheSameSections() throws {
    let english = Template.builtIns(in: .english)
    let vietnamese = Template.builtIns(in: .vietnamese)
    #expect(english.map(\.id) == vietnamese.map(\.id))
    #expect(
      english.map(\.id) == [
        .default, .oneOnOne, .standUp, .customerCall, .interview, .lecture, .brainstorm,
      ])
    for (en, vi) in zip(english, vietnamese) {
      #expect(en.sections.count == vi.sections.count)
      #expect(en.name != vi.name || en.id == .oneOnOne)
      #expect(en.limited() == en, "\(en.id.rawValue) stays within the limits")
      #expect(vi.limited() == vi, "\(vi.id.rawValue) stays within the limits")
      #expect(en.isBuiltIn && vi.isBuiltIn)
    }
  }

  @Test func defaultHasNoInstructionsAndNoSections() throws {
    let defaultTemplate = try #require(Template.builtIn(.default, in: .english))
    #expect(defaultTemplate.instructions.isEmpty)
    #expect(defaultTemplate.sections.isEmpty)
    #expect(defaultTemplate.isDefault)
  }

  @Test func everyBuiltInCountsCommitmentsAndTasksAsToDosAndATemplateOnlyToDoKinds() {
    for template in Template.builtIns(in: .english) + Template.builtIns(in: .vietnamese) {
      #expect(template.toDoKinds == [.commitment, .task])
    }
    let asks = Template(name: "Asks", instructions: "Short.", toDoKinds: [.ask, .keyPoint])
      .limited()

    #expect(asks.toDoKinds == [.ask])
    #expect(asks.duplicate(named: "Copy").toDoKinds == [.ask])
    #expect(AppliedTemplate(asks, source: .mode).template.toDoKinds == [.ask])
  }

  @Test func theInterfaceLanguagePicksTheBuiltInLanguage() {
    #expect(TemplateLanguage(locale: Locale(identifier: "vi_VN")) == .vietnamese)
    #expect(TemplateLanguage(locale: Locale(identifier: "en_US")) == .english)
    #expect(TemplateLanguage(locale: Locale(identifier: "fr_FR")) == .english)
  }

  // MARK: - The Wearer's own

  @Test func aDuplicatedBuiltInIsTheWearersOwnCopy() throws {
    let original = try #require(Template.builtIn(.standUp, in: .english))
    let copy = original.duplicate(named: "Team stand-up")
    #expect(copy.id != original.id)
    #expect(!copy.isBuiltIn)
    #expect(copy.name == "Team stand-up")
    #expect(copy.instructions == original.instructions)
    #expect(copy.sections == original.sections)
  }

  @Test func aTemplateIsCutToItsLimits() {
    let long = Template(
      name: "  " + String(repeating: "n", count: 100),
      instructions: String(repeating: "i", count: 1_500),
      sections: (0..<12).map {
        TemplateSection(
          heading: "Heading \($0) " + String(repeating: "h", count: 80),
          focus: String(repeating: "f", count: 200))
      } + [TemplateSection(heading: "   ")]
    ).limited()
    #expect(long.name.count == Template.nameLimit)
    #expect(long.instructions.count == Template.instructionLimit)
    #expect(long.sections.count == Template.sectionLimit)
    #expect(long.sections.allSatisfy { $0.heading.count <= TemplateSection.headingLimit })
    #expect(long.sections.allSatisfy { $0.focus.count <= TemplateSection.focusLimit })
  }

  @Test func savingReplacesInPlaceAndNeverReplacesABuiltIn() throws {
    var settings = TemplateSettings()
    let first = Template(name: "Client", instructions: "Focus on the client.")
    let second = Template(name: "Board", instructions: "Focus on numbers.")
    settings.save(first)
    settings.save(second)
    var edited = first
    edited.instructions = "Focus on the client's budget."
    settings.save(edited)
    #expect(settings.custom.map(\.id) == [first.id, second.id])
    #expect(settings.custom[0].instructions == "Focus on the client's budget.")

    var builtIn = try #require(Template.builtIn(.standUp, in: .english))
    builtIn.instructions = "Changed"
    settings.save(builtIn)
    #expect(settings.custom.count == 2)
    #expect(Template.builtIn(.standUp, in: .english)?.instructions != "Changed")
  }

  @Test func deletingATemplateClearsTheModeDefaultsAndChoicesThatNamedIt() {
    let client = Template(name: "Client", instructions: "Focus on the client.")
    var settings = TemplateSettings(
      custom: [client], modeDefaults: [.meeting: client.id, .lecture: .lecture])
    settings.choose(client.id, forEventTitled: "Call", startingAt: .now, now: .now)
    settings.delete(client.id)
    #expect(settings.custom.isEmpty)
    #expect(settings.modeDefaults == [.lecture: .lecture])
    #expect(settings.eventChoices.isEmpty)
  }

  @Test func settingsSurviveStorage() throws {
    let defaults = try #require(UserDefaults(suiteName: "TemplateTests-\(UUID())"))
    var settings = TemplateSettings(modeDefaults: [.lecture: .lecture])
    settings.save(
      Template(
        name: "Client", instructions: "Focus on the client.",
        sections: [TemplateSection(heading: "Budget", focus: "Numbers said.")]))
    settings.choose(
      .customerCall, forEventTitled: "Acme", startingAt: Date(timeIntervalSince1970: 1_000),
      now: Date(timeIntervalSince1970: 0))
    settings.store(in: defaults)
    #expect(TemplateSettings.stored(in: defaults) == settings)
    #expect(
      TemplateSettings.stored(in: try #require(UserDefaults(suiteName: "empty-\(UUID())")))
        == TemplateSettings())
  }

  @Test func aChoiceForAnEventReplacesTheEarlierOneAndOldChoicesAreForgotten() {
    let now = Date(timeIntervalSince1970: 30 * 24 * 60 * 60)
    var settings = TemplateSettings()
    settings.choose(
      .interview, forEventTitled: "Old", startingAt: Date(timeIntervalSince1970: 0), now: now)
    settings.choose(.oneOnOne, forEventTitled: "Sync", startingAt: now, now: now)
    settings.choose(.standUp, forEventTitled: "Sync", startingAt: now, now: now)
    #expect(settings.choice(forEventTitled: "Sync", startingAt: now) == .standUp)
    #expect(settings.choice(forEventTitled: "Sync", startingAt: now.addingTimeInterval(60)) == nil)
    settings.choose(.lecture, forEventTitled: "Class", startingAt: now, now: now)
    #expect(settings.eventChoices.map(\.eventTitle) == ["Sync", "Class"])
  }

  // MARK: - Precedence

  @Test func withNothingElseANoteIsWrittenWithDefault() {
    let resolved = resolve(TemplateContext(subject: subject()))
    #expect(resolved.template.id == .default)
    #expect(resolved.source == .default)
  }

  @Test func theModeDefaultBeatsDefault() {
    let settings = TemplateSettings(modeDefaults: [.lecture: .lecture])
    let lecture = resolve(TemplateContext(subject: subject(mode: .lecture)), settings: settings)
    #expect(lecture.template.id == .lecture)
    #expect(lecture.source == .mode)
    let meeting = resolve(TemplateContext(subject: subject(mode: .meeting)), settings: settings)
    #expect(meeting.template.id == .default)
  }

  @Test func anAutoRecordingWhoseModeIsNotKnownGetsNoModeDefault() {
    let settings = TemplateSettings(modeDefaults: [.meeting: .oneOnOne])
    let resolved = resolve(TemplateContext(subject: subject(mode: nil)), settings: settings)
    #expect(resolved.source == .default)
  }

  @Test func aMatchingRuleBeatsTheModeDefault() {
    let settings = TemplateSettings(modeDefaults: [.meeting: .oneOnOne])
    let rules = [Rule(when: .eventWord("stand-up"), useTemplate: .standUp)]
    let resolved = resolve(
      TemplateContext(subject: subject(event: standUpEvent)), rules: rules, settings: settings)
    #expect(resolved.template.id == .standUp)
    #expect(resolved.source == .rule)
  }

  @Test func theFirstMatchingTemplateRuleInTheWearersOrderWins() {
    let rules = [
      Rule(when: .mode(.meeting), sendTo: .reminders),
      Rule(when: .attendee("lan"), useTemplate: .oneOnOne),
      Rule(when: .eventWord("daily"), useTemplate: .standUp),
    ]
    let resolved = resolve(TemplateContext(subject: subject(event: standUpEvent)), rules: rules)
    #expect(resolved.template.id == .oneOnOne)
  }

  @Test func ruleConditionsMatchTheEventTitleAttendeesSeriesModeAndWords() {
    let full = subject(
      series: series, mode: .meeting, event: standUpEvent, texts: ["We picked the budget"])
    #expect(Rule(when: .eventWord("STAND-UP"), useTemplate: .standUp).matches(full))
    #expect(!Rule(when: .eventWord("stan"), useTemplate: .standUp).matches(full))
    #expect(Rule(when: .attendee("nguyen"), useTemplate: .oneOnOne).matches(full))
    #expect(!Rule(when: .attendee("Minh"), useTemplate: .oneOnOne).matches(full))
    #expect(Rule(when: .series(series), useTemplate: .oneOnOne).matches(full))
    #expect(Rule(when: .mode(.meeting), useTemplate: .oneOnOne).matches(full))
    #expect(Rule(when: .word("budget"), useTemplate: .brainstorm).matches(full))
    let unwritten = subject(mode: nil, event: nil, texts: [])
    #expect(!Rule(when: .word("budget"), useTemplate: .brainstorm).matches(unwritten))
    #expect(!Rule(when: .eventWord("daily"), useTemplate: .standUp).matches(unwritten))
    #expect(!Rule(when: .mode(.meeting), useTemplate: .standUp).matches(unwritten))
  }

  @Test func theSeriesDefaultBeatsARule() {
    let rules = [Rule(when: .eventWord("stand-up"), useTemplate: .standUp)]
    let resolved = resolve(
      TemplateContext(seriesDefault: .brainstorm, subject: subject(event: standUpEvent)),
      rules: rules)
    #expect(resolved.template.id == .brainstorm)
    #expect(resolved.source == .series)
  }

  @Test func aTemplateChosenForTheNoteBeatsEverything() {
    let settings = TemplateSettings(modeDefaults: [.meeting: .oneOnOne])
    let rules = [Rule(when: .eventWord("stand-up"), useTemplate: .standUp)]
    let resolved = resolve(
      TemplateContext(
        chosen: .interview, seriesDefault: .brainstorm, subject: subject(event: standUpEvent)),
      rules: rules, settings: settings)
    #expect(resolved.template.id == .interview)
    #expect(resolved.source == .note)
  }

  @Test func aStepNamingADeletedTemplateIsPassedOver() {
    let gone = TemplateID.custom()
    let settings = TemplateSettings(modeDefaults: [.meeting: gone])
    let rules = [
      Rule(when: .mode(.meeting), useTemplate: gone),
      Rule(when: .mode(.meeting), useTemplate: .standUp),
    ]
    let resolved = resolve(
      TemplateContext(chosen: gone, seriesDefault: gone, subject: subject()),
      rules: rules, settings: settings)
    #expect(resolved.template.id == .standUp)
    #expect(resolved.source == .rule)
    #expect(
      resolve(TemplateContext(chosen: gone, subject: subject()), settings: settings).source
        == .default)
  }

  @Test func theWearersOwnTemplateResolvesFromTheirSettings() {
    let client = Template(name: "Client", instructions: "Focus on the client.")
    let settings = TemplateSettings(custom: [client], modeDefaults: [.meeting: client.id])
    #expect(resolve(TemplateContext(subject: subject()), settings: settings).template == client)
  }

  @Test func builtInsResolveInTheWearersLanguage() {
    let resolved = resolve(
      TemplateContext(chosen: .standUp, subject: subject()), language: .vietnamese)
    #expect(resolved.template.name == "Họp nhanh")
  }

  // MARK: - Snapshot

  @Test func theSnapshotIsUnchangedByEditingOrDeletingTheTemplate() {
    var client = Template(
      name: "Client", instructions: "Focus on the client.",
      sections: [TemplateSection(heading: "Budget")])
    let applied = ResolvedTemplate(template: client, source: .mode).applied
    client.instructions = "Focus on the price."
    client.sections = []
    #expect(applied.instructions == "Focus on the client.")
    #expect(applied.sections == [TemplateSection(heading: "Budget")])
    #expect(applied.id == client.id)
    #expect(applied.isOutdated(comparedWith: client))
    #expect(!applied.isOutdated(comparedWith: nil))
    #expect(!applied.isOutdated(comparedWith: applied.template))
  }

  @Test func aSectionSayingOnlyNotDiscussedIsToldApartInBothLanguages() {
    #expect(NoteSection(heading: "Risks", text: "- Not discussed.").isNotDiscussed)
    #expect(NoteSection(heading: "Rủi ro", text: "- Không được nhắc đến.").isNotDiscussed)
    #expect(
      !NoteSection(heading: "Risks", text: "- Not discussed.\n- Budget slips.").isNotDiscussed)
    #expect(!NoteSection(heading: "Risks", text: "- Not discussed with Legal yet.").isNotDiscussed)
  }

  @Test func aOneOffInstructionKeepsNoTemplateID() {
    let oneOff = Template(name: "One-off", instructions: "Only the numbers.")
    let applied = ResolvedTemplate(template: oneOff, source: .oneOff).applied
    #expect(applied.id == nil)
    #expect(applied.instructions == "Only the numbers.")
    #expect(!applied.isOutdated(comparedWith: oneOff))
    #expect(applied.template.id == .oneOff)
  }
}

/// Whether a Note's Template has changed since, as the Note's screen asks.
@Suite struct OutdatedTemplateTests {
  @Test func aChangedCustomTemplateIsOutdatedAndAnEditedNameIsNot() {
    var client = Template(name: "Client", instructions: "Focus on the budget.")
    var settings = TemplateSettings()
    settings.save(client)
    let applied = ResolvedTemplate(template: client, source: .note).applied
    #expect(!settings.isOutdated(applied, in: .english))

    client.name = "Client call"
    settings.save(client)
    #expect(!settings.isOutdated(applied, in: .english), "only the text counts")
    client.instructions = "Focus on risks."
    settings.save(client)
    #expect(settings.isOutdated(applied, in: .english))
    settings.delete(client.id)
    #expect(!settings.isOutdated(applied, in: .english), "nothing newer to write it with")
  }

  @Test func aBuiltInWrittenInOneLanguageIsNotOutdatedInTheOther() throws {
    let settings = TemplateSettings()
    let vietnamese = ResolvedTemplate(
      template: try #require(Template.builtIn(.oneOnOne, in: .vietnamese)), source: .mode
    ).applied

    #expect(!settings.isOutdated(vietnamese, in: .english))
    #expect(!settings.isOutdated(vietnamese, in: .vietnamese))
    var changed = vietnamese
    changed.instructions += " Changed."
    #expect(settings.isOutdated(changed, in: .english))
  }

  @Test func aOneOffInstructionIsNeverOutdated() {
    let applied = ResolvedTemplate(
      template: Template(name: "", instructions: "Be brief."), source: .oneOff
    ).applied
    #expect(!TemplateSettings().isOutdated(applied, in: .english))
  }
}

@Suite struct NoteSectionLinesTests {
  @Test func listMarkersAreStrippedAndBlankLinesDropped() {
    let section = NoteSection(
      heading: "Budget",
      text:
        "- The pricing slide is still open.\n\n* Launch moves to May.\n   \n  - Indented.\nPlain line\n-5 degrees\n-"
    )
    #expect(
      section.lines == [
        "The pricing slide is still open.", "Launch moves to May.", "Indented.", "Plain line",
        "-5 degrees", "-",
      ])
    #expect(NoteSection(heading: "Empty", text: " \n\n").lines.isEmpty)
  }
}
