import EngineKit
import Foundation
import NoteKit
import Testing

@testable import EvalKit

@Suite struct MarkScoreTests {
  /// Two Segments: the first around the Mark at 10 s, the second far from it.
  private let segments = [
    Segment(
      id: 0, startMilliseconds: 0, durationMilliseconds: 30_000,
      text: "Lan finished the onboarding illustrations. I'll send my notes by Friday."),
    Segment(
      id: 1, startMilliseconds: 30_000, durationMilliseconds: 30_000,
      text: "Minh says dark mode moves to the second release. The budget is 8000."),
  ]

  private func gold(_ marks: [GoldMark]) -> GoldNote {
    var gold = EvalFixture.gold(commitment: "Send notes.", mustMention: ["notes"])
    gold.marks = marks
    return gold
  }

  private let onboarding = GoldMark(
    milliseconds: 10_000, flag: GoldFlag(text: "Onboarding.", mustMention: ["onboarding"]))
  private let quiet = GoldMark(milliseconds: 300_000)

  private func draft(_ flags: [DraftFlag]) -> NoteDraft {
    NoteDraft(
      title: "t", oneLiner: "o", mode: .meeting, items: [], segments: segments, flags: flags)
  }

  private func score(_ marks: [GoldMark], _ flags: [DraftFlag], given: [Int] = [0]) -> MarkScore {
    MarkScore(
      draft: draft(flags), gold: gold(marks),
      contexts: given.map { index in
        MarkContext(
          index: index, milliseconds: marks[index].milliseconds,
          segmentIDs: marks[index].milliseconds < 30_000 ? [0] : [])
      }.filter { !$0.segmentIDs.isEmpty })
  }

  @Test func aMarkWithOneFlagIsFlaggedOnceAndTwoOrNoneAreNot() {
    let one = score([onboarding], [DraftFlag(markIndex: 0, summary: "Lan finished onboarding.")])
    let two = score(
      [onboarding],
      [
        DraftFlag(markIndex: 0, summary: "Lan finished onboarding."),
        DraftFlag(markIndex: 0, summary: "Notes by Friday."),
      ])
    let none = score([onboarding], [])

    #expect(one.counts.flaggedOnce == 1 && one.counts.marks == 1)
    #expect(two.counts.flaggedOnce == 0 && two.counts.marks == 1)
    #expect(none.counts.flaggedOnce == 0 && none.counts.marks == 1)
    #expect(one.counts.flaggedOnceRate == 1)
    #expect(none.counts.flaggedOnceRate == 0)
  }

  @Test func aBlankSummaryIsNoFlag() {
    let blank = score([onboarding], [DraftFlag(markIndex: 0, summary: "  \n")])

    #expect(blank.counts.flaggedOnce == 0)
    #expect(blank.counts.flags == 0)
  }

  @Test func aMarkWithNothingSaidAroundItShouldHaveNoFlag() {
    let marks = [onboarding, quiet]
    let silent = score(marks, [DraftFlag(markIndex: 0, summary: "Lan finished onboarding.")])
    let invented = score(
      marks,
      [
        DraftFlag(markIndex: 0, summary: "Lan finished onboarding."),
        DraftFlag(markIndex: 1, summary: "Something was discussed."),
      ])

    #expect(silent.counts.quietMarks == 1 && silent.counts.quietUnflagged == 1)
    #expect(invented.counts.quietMarks == 1 && invented.counts.quietUnflagged == 0)
    #expect(invented.counts.quietUnflaggedRate == 0)
    // The pipeline never gives the Engine that Mark, so a flag for it is a stray in no window.
    #expect(invented.outcomes[1].given == false)
    #expect(invented.counts.flags == 2 && invented.counts.flagsInWindow == 1)
  }

  @Test func aFlagMayOnlySayWhatTheMarksWindowSays() {
    let inside = score(
      [onboarding],
      [DraftFlag(markIndex: 0, summary: "Lan finished the illustrations; notes due Friday.")])
    let leaked = score(
      [onboarding],
      [
        DraftFlag(
          markIndex: 0, summary: "Lan finished the illustrations, and Minh moved dark mode.")
      ]
    )
    let numbers = score(
      [onboarding],
      [DraftFlag(markIndex: 0, summary: "Lan finished onboarding; the budget is 8000.")])

    // Content from another Segment, with no name, number or date to give it away.
    let phrase = score(
      [onboarding],
      [DraftFlag(markIndex: 0, summary: "Lan finished onboarding; dark mode comes later.")])
    // Words the window uses, and a verb of the other Segments' that no phrase of theirs repeats.
    let paraphrase = score(
      [onboarding],
      [DraftFlag(markIndex: 0, summary: "Lan finished the illustrations and the second notes.")])

    #expect(inside.counts.flagsInWindow == 1 && inside.outcomes[0].contentOutsideWindow == [])
    #expect(leaked.counts.flagsInWindow == 0)
    #expect(leaked.outcomes[0].contentOutsideWindow.contains("Minh"))
    #expect(numbers.outcomes[0].contentOutsideWindow.contains("8000"))
    #expect(leaked.counts.inWindowRate == 0)
    #expect(phrase.counts.flagsInWindow == 0)
    #expect(phrase.outcomes[0].contentOutsideWindow == ["dark mode"])
    #expect(paraphrase.counts.flagsInWindow == 1)
    #expect(inside.counts.inWindowRate == 1)
  }

  @Test func theFlagIsOnTheMomentWhenItMentionsWhatTheGoldFlagRequires() {
    let on = score([onboarding], [DraftFlag(markIndex: 0, summary: "Lan finished Onboarding.")])
    let off = score([onboarding], [DraftFlag(markIndex: 0, summary: "Notes are due on Friday.")])

    #expect(on.counts.onTheMoment == 1 && on.counts.onTheMomentRate == 1)
    #expect(off.counts.onTheMoment == 0 && off.counts.onTheMomentRate == 0)
  }

  @Test func aFlagForAMarkTheGoldNoteDoesNotHaveIsAStray() {
    let stray = score([onboarding], [DraftFlag(markIndex: 4, summary: "Hmm.")])

    #expect(stray.strayFlags == 1)
    #expect(stray.counts.flags == 1 && stray.counts.flagsInWindow == 0)
  }

  @Test func ratesAreAbsentWhereThereIsNothingToCount() {
    let onlyQuiet = score([quiet], [], given: [])

    #expect(onlyQuiet.counts.flaggedOnceRate == nil)
    #expect(onlyQuiet.counts.onTheMomentRate == nil)
    #expect(onlyQuiet.counts.inWindowRate == nil)
    #expect(onlyQuiet.counts.quietUnflaggedRate == 1)
  }

  @Test func countsAddUpAcrossFixtures() {
    let a = score([onboarding], [DraftFlag(markIndex: 0, summary: "Lan finished onboarding.")])
    let b = score([onboarding, quiet], [])

    let total = a.counts + b.counts

    #expect(total.marks == 2 && total.flaggedOnce == 1)
    #expect(total.quietMarks == 1 && total.quietUnflagged == 1)
  }
}
