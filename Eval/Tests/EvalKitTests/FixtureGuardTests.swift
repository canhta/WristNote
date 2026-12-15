import Foundation
import Testing

/// The held-out set stays held out: no source or test file may name a golden
/// fixture or its folder, and unit tests build their own audio instead of
/// reading the dev or golden fixtures.
@Suite struct FixtureGuardTests {
  /// The repository root, found from this file's place at Eval/Tests/EvalKitTests.
  private static let repository = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent()

  private static func fixtureNames(in set: String, under fixtures: URL) -> [String] {
    let folder = fixtures.appending(path: set)
    let names =
      (try? FileManager.default.contentsOfDirectory(atPath: folder.path())) ?? []
    return names.filter {
      FileManager.default.fileExists(atPath: folder.appending(path: "\($0)/gold.json").path())
    }
  }

  /// The Swift files under `roots` that mention any of `needles`, with the
  /// needle each mentions. Skips `except` (this guard names what it hunts).
  static func mentions(
    _ needles: [String], inSwiftFilesUnder roots: [URL], except: String = #filePath
  ) -> [String] {
    var found: [String] = []
    for root in roots {
      guard
        let files = FileManager.default.enumerator(
          at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
      else { continue }
      for case let file as URL in files
      where file.pathExtension == "swift" && file.path() != except
        && !file.path().contains("/.build/")
      {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
        for needle in needles where text.contains(needle) {
          found.append("\(file.lastPathComponent) mentions \(needle)")
        }
      }
    }
    return found
  }

  /// What no code may name for the golden set: its folder and each fixture.
  static func goldenNeedles(under fixtures: URL) -> [String] {
    ["Fixtures/golden", "golden/"] + fixtureNames(in: "golden", under: fixtures)
  }

  /// Every place Swift code lives in this repository.
  private static var codeRoots: [URL] {
    ["Eval/Sources", "Eval/Tests", "Packages/WristKit/Sources", "Packages/WristKit/Tests", "Apps"]
      .map { repository.appending(path: $0) }
  }

  @Test func noCodeOrTestReferencesAGoldenFixture() {
    let fixtures = Self.repository.appending(path: "Eval/Fixtures")
    let needles = Self.goldenNeedles(under: fixtures)
    #expect(Self.mentions(needles, inSwiftFilesUnder: Self.codeRoots) == [])
  }

  @Test func theGuardCatchesAGoldenFixtureNamedInATestAndInASource() throws {
    let tree = FileManager.default.temporaryDirectory.appending(path: "guard-\(UUID().uuidString)")
    let golden = tree.appending(path: "Fixtures/golden/call-with-minh")
    try FileManager.default.createDirectory(at: golden, withIntermediateDirectories: true)
    try Data("{}".utf8).write(to: golden.appending(path: "gold.json"))
    let tests = tree.appending(path: "Tests")
    let sources = tree.appending(path: "Sources")
    for folder in [tests, sources] {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    try Data(#"let gold = "call-with-minh/gold.json""#.utf8).write(
      to: tests.appending(path: "Leak.swift"))
    try Data(#"let path = "Eval/Fixtures/golden""#.utf8).write(
      to: sources.appending(path: "Peek.swift"))
    try Data("let fine = 1".utf8).write(to: sources.appending(path: "Fine.swift"))

    let needles = Self.goldenNeedles(under: tree.appending(path: "Fixtures"))
    let found = Self.mentions(needles, inSwiftFilesUnder: [tests, sources])

    #expect(found.contains("Leak.swift mentions call-with-minh"))
    #expect(found.contains("Peek.swift mentions Fixtures/golden"))
    #expect(!found.contains { $0.hasPrefix("Fine.swift") })
  }

  @Test func unitTestsDoNotReadTheDevFixtures() {
    let fixtures = Self.repository.appending(path: "Eval/Fixtures")
    let needles = ["Fixtures/dev", "Eval/Fixtures"] + Self.fixtureNames(in: "dev", under: fixtures)
    let tests = Self.repository.appending(path: "Eval/Tests")
    #expect(Self.mentions(needles, inSwiftFilesUnder: [tests]) == [])
  }
}
