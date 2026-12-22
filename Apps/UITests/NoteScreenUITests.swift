import XCTest

/// The Wearer's actions on a Note, offline: the fixture Recording goes
/// through the app's pipeline with a fake Engine (`-runFixtureRecording`), so
/// what the screens show is what the pipeline stored, and no key is needed.
@MainActor
final class NoteScreenUITests: XCTestCase {
  override func setUp() async throws {
    continueAfterFailure = false
  }

  /// Opens the fixture Note once the pipeline has made it.
  private func openFixtureNote() -> XCUIApplication {
    let app = launch(["-runFixtureRecording", "-openFirstNote"])
    XCTAssertTrue(app.buttons["More"].waitForExistence(timeout: 30), "The Note did not open.")
    return app
  }

  func testTickingAToDoShowsItDone() {
    let app = openFixtureNote()
    let tick = app.buttons["Book the review room"].firstMatch
    XCTAssertTrue(tick.waitForExistence(timeout: 10))
    XCTAssertEqual(tick.value as? String, "Not Done")

    tick.tap()

    let done = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "value == 'Done'"), object: tick)
    XCTAssertEqual(
      XCTWaiter.wait(for: [done], timeout: 5), .completed,
      "The tick was stored but the Note still shows it open.")
  }

  func testRenamingANoteShowsTheNewTitle() {
    let app = openFixtureNote()
    app.buttons["More"].tap()
    app.buttons["Rename"].tap()
    let alert = app.alerts["Rename Note"]
    let field = alert.textFields.firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    field.tap()
    // The cursor to the end of the old title, which is then deleted.
    field.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
    let old = (field.value as? String) ?? ""
    field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count + 2))
    field.typeText("Deck for Lan")
    // The alert redraws its buttons as the title changes; a tap in the
    // same instant as the last keystroke, faster than anyone types, is lost.
    RunLoop.current.run(until: .now.addingTimeInterval(1))
    alert.buttons["Save"].tap()

    XCTAssertTrue(
      app.staticTexts["Deck for Lan"].waitForExistence(timeout: 5),
      "The rename was stored but the Note still shows its old title.")
  }

  func testDeletingANoteFromItsScreenRemovesIt() {
    let app = openFixtureNote()
    app.navigationBars.buttons["BackButton"].tap()
    let row = app.buttons.matching(NSPredicate(format: "identifier ENDSWITH ' ready'")).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 5))
    let noteRow = app.buttons[row.identifier]
    row.tap()
    app.buttons["More"].tap()
    app.buttons["Delete"].tap()

    // Deleted at once, back on the list with Undo, as Mail deletes.
    XCTAssertTrue(app.navigationBars["Notes"].waitForExistence(timeout: 5))
    XCTAssertTrue(noteRow.waitForNonExistence(timeout: 5), "The Note is still listed.")
    XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 2), "No Undo was offered.")
    app.buttons["Undo"].tap()
    XCTAssertTrue(noteRow.waitForExistence(timeout: 5), "Undo did not bring the Note back.")
    XCTAssertEqual(app.state, .runningForeground)
  }

  func testASeriesOpensItsNotes() {
    let app = launch(["-seedTimelineNotes", "-noteFilter", "series"])
    let series = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Design sync'"))
      .firstMatch
    XCTAssertTrue(series.waitForExistence(timeout: 10))

    series.tap()

    XCTAssertTrue(
      app.navigationBars["Design sync"].waitForExistence(timeout: 5), "The Series did not open.")
    let note = app.buttons.matching(NSPredicate(format: "identifier ENDSWITH ' ready'")).firstMatch
    XCTAssertTrue(note.waitForExistence(timeout: 5))
    note.tap()
    XCTAssertTrue(app.buttons["More"].waitForExistence(timeout: 5), "The Note did not open.")
  }
}
