import Foundation
import NoteKit
import Testing

@testable import EvalKit

@Suite struct FixtureFilterTests {
  private static func gold(
    _ mode: Mode, _ language: LanguageMix, _ condition: Condition = .clean
  ) -> GoldNote {
    GoldNote(
      recordedAt: Date(timeIntervalSince1970: 0), timeZone: "UTC", mode: mode, language: language,
      condition: condition, vocabulary: [], reviewed: true, items: [])
  }

  @Test func anEmptyFilterMatchesEveryFixture() throws {
    let filter = try FixtureFilter("")
    #expect(filter.matches(Self.gold(.memo, .english)))
    #expect(filter.matches(Self.gold(.lecture, .vietnamese, .long)))
  }

  @Test func eachKeyNarrowsTheFixtures() throws {
    let filter = try FixtureFilter("kind=meeting,lang=vi,cond=noise")
    #expect(filter.matches(Self.gold(.meeting, .vietnamese, .noise)))
    #expect(!filter.matches(Self.gold(.memo, .vietnamese, .noise)))
    #expect(!filter.matches(Self.gold(.meeting, .english, .noise)))
    #expect(!filter.matches(Self.gold(.meeting, .vietnamese, .clean)))
  }

  @Test func aBarSeparatesAlternativesOfOneKey() throws {
    let filter = try FixtureFilter("kind=memo|lecture,cond=far-mic|fast")
    #expect(filter.matches(Self.gold(.lecture, .english, .farMic)))
    #expect(filter.matches(Self.gold(.memo, .mixed, .fast)))
    #expect(!filter.matches(Self.gold(.meeting, .english, .fast)))
    #expect(!filter.matches(Self.gold(.memo, .english, .noise)))
  }

  @Test func anUnknownKeyOrValueIsRefused() {
    #expect(throws: FixtureFilter.Invalid.self) { try FixtureFilter("mode=memo") }
    #expect(throws: FixtureFilter.Invalid.self) { try FixtureFilter("kind=podcast") }
    #expect(throws: FixtureFilter.Invalid.self) { try FixtureFilter("lang=fr") }
    #expect(throws: FixtureFilter.Invalid.self) { try FixtureFilter("cond=rain") }
    #expect(throws: FixtureFilter.Invalid.self) { try FixtureFilter("kind") }
    #expect(throws: FixtureFilter.Invalid.self) { try FixtureFilter("kind=memo,kind=meeting") }
  }

  @Test func theOptionsTakeAFilterAndASample() throws {
    let options = try EvalOptions(["--filter", "kind=memo,lang=en", "--sample", "5"])
    #expect(options.filter == (try FixtureFilter("kind=memo,lang=en")))
    #expect(options.sample == 5)
    #expect(try EvalOptions([]).sample == nil)
    #expect(throws: EvalOptions.Usage.self) { try EvalOptions(["--sample", "0"]) }
    #expect(throws: EvalOptions.Usage.self) { try EvalOptions(["--filter"]) }
  }

  @Test func theGoldenSetRefusesAFilterAndASample() {
    #expect(throws: EvalOptions.FilterOnGolden.self) {
      try EvalOptions(["--set", "golden", "--filter", "kind=memo"])
    }
    #expect(throws: EvalOptions.FilterOnGolden.self) {
      try EvalOptions(["--sample", "3", "--set", "golden"])
    }
  }

  @Test func aSampleCoversEveryCellBeforeRepeatingOne() {
    let fixtures: [(name: String, gold: GoldNote)] = [
      ("a1", Self.gold(.memo, .english)), ("a2", Self.gold(.memo, .english)),
      ("a3", Self.gold(.memo, .english)), ("b1", Self.gold(.meeting, .vietnamese)),
      ("b2", Self.gold(.meeting, .vietnamese)), ("c1", Self.gold(.lecture, .mixed, .noise)),
    ]

    #expect(FixtureFilter.sample(3, of: fixtures).map(\.name) == ["a1", "b1", "c1"])
    #expect(FixtureFilter.sample(5, of: fixtures).map(\.name) == ["a1", "a2", "b1", "b2", "c1"])
    #expect(FixtureFilter.sample(99, of: fixtures).map(\.name) == fixtures.map(\.name))
  }
}
