import Foundation
import Testing

@testable import NoteKit

/// Editing a Rule, and spotting a Rule whose Series is gone.
@Suite struct RuleEditingTests {
  let reminders = DestinationID("reminders")
  let notion = DestinationID("notion")

  @Test func anEditedRuleReplacesTheOriginalInPlace() {
    let first = Rule(when: .mode(.meeting), sendTo: reminders)
    let second = Rule(when: .word("budget"), sendTo: reminders)
    let third = Rule(when: .mode(.lecture), sendTo: reminders)
    var rules = [first, second, third]

    var edited = second
    edited.condition = .word("deck")
    edited.action = .send(notion)
    rules.update(edited)

    #expect(rules.map(\.id) == [first.id, second.id, third.id])
    #expect(rules[1].condition == .word("deck"))
    #expect(rules[1].destination == notion)
    #expect(rules[0] == first && rules[2] == third)
  }

  @Test func anEditedRuleThatIsNoLongerThereIsNotAddedBack() {
    var rules = [Rule(when: .mode(.meeting), sendTo: reminders)]
    rules.update(Rule(when: .word("deck"), sendTo: notion))
    #expect(rules.count == 1)
    #expect(rules[0].condition == .mode(.meeting))
  }

  @Test func anEditedRuleSurvivesStorage() throws {
    let defaults = try #require(UserDefaults(suiteName: "RuleEditingTests-\(UUID())"))
    var rules = [Rule(when: .mode(.meeting), sendTo: reminders)]
    var edited = rules[0]
    edited.condition = .mode(.lecture)
    rules.update(edited)
    Rule.store(rules, in: defaults)
    #expect(Rule.stored(in: defaults) == rules)
  }

  @Test func aSeriesRuleIsOrphanedWhenItsSeriesIsNotAmongTheKnownOnes() {
    let gone = UUID()
    let kept = UUID()
    #expect(Rule(when: .series(gone), sendTo: reminders).isOrphaned(knownSeries: [kept]))
    #expect(Rule(when: .series(gone), sendTo: reminders).isOrphaned(knownSeries: []))
    #expect(!Rule(when: .series(kept), sendTo: reminders).isOrphaned(knownSeries: [kept]))
  }

  @Test func aModeOrWordRuleIsNeverOrphaned() {
    #expect(!Rule(when: .mode(.meeting), sendTo: reminders).isOrphaned(knownSeries: []))
    #expect(!Rule(when: .word("deck"), sendTo: reminders).isOrphaned(knownSeries: []))
  }
}
