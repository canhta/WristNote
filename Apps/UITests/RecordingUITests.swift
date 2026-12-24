import XCTest

/// Recording on the iPhone while using the rest of the app, offline: a silent
/// microphone, a scripted live transcript, and no key, so nothing is sent.
@MainActor
final class RecordingUITests: XCTestCase {
  override func setUp() async throws {
    continueAfterFailure = false
  }

  private func keep(_ name: String, of app: XCUIApplication) {
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = name
    shot.lifetime = .keepAlways
    add(shot)
  }

  func testUsingTheAppWhileRecording() {
    let app = launch([
      "-seedTimelineNotes", "-withoutOpenAIKey", "-silentMicrophone", "-murmur",
      "-openNote", "Revised deck for Lan", "-recordOnPhone", "memo",
    ])
    let opensRecording = app.buttons.matching(
      NSPredicate(format: "label CONTAINS 'Recording' AND label CONTAINS 'second'")
    ).firstMatch
    XCTAssertTrue(app.buttons["Mark"].waitForExistence(timeout: 20), "No record screen.")
    let heard = app.staticTexts.matching(
      NSPredicate(format: "label BEGINSWITH 'Good morning, everyone.'")
    ).firstMatch
    XCTAssertTrue(heard.waitForExistence(timeout: 10), "No live transcript.")
    app.buttons["Mark"].tap()
    keep("1 record screen", of: app)

    // Swiped down, the Recording goes on in the bar, over the Note behind it.
    let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.09))
    top.press(
      forDuration: 0.05,
      thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)))
    XCTAssertTrue(app.buttons["Mark"].waitForNonExistence(timeout: 5), "It did not close.")
    XCTAssertTrue(app.buttons["More"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Stop"].exists, "No bar on a Note.")
    keep("2 note", of: app)
    app.buttons["Pause"].firstMatch.tap()
    XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 5))
    keep("3 paused", of: app)
    app.buttons["Resume"].tap()

    // Back is only Back: the record screen stays away until it is asked for.
    app.navigationBars.buttons["BackButton"].tap()
    XCTAssertTrue(app.navigationBars["Notes"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["Mark"].waitForExistence(timeout: 2), "Back opened it.")
    XCTAssertFalse(app.buttons["Record"].exists, "A second Recording could start.")
    keep("4 list", of: app)

    XCTAssertTrue(opensRecording.waitForExistence(timeout: 5), app.debugDescription)
    opensRecording.tap()
    XCTAssertTrue(app.buttons["Mark"].waitForExistence(timeout: 5), "It did not open again.")
    keep("5 opened again", of: app)
    app.buttons["Stop"].firstMatch.tap()
    XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 2))
    keep("6 undo", of: app)
    XCTAssertTrue(app.buttons["Undo"].waitForNonExistence(timeout: 8), "It never ended.")
    XCTAssertTrue(app.buttons["Record"].waitForExistence(timeout: 5), "Record did not return.")
  }

  func testReadingBackWhileRecording() {
    // Large text, so the words are soon longer than the screen.
    let app = launch([
      "-withoutOpenAIKey", "-silentMicrophone", "-murmur", "-recordOnPhone", "memo",
      "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL",
    ])
    XCTAssertTrue(app.buttons["Mark"].waitForExistence(timeout: 20), "No record screen.")
    let first = app.staticTexts.matching(
      NSPredicate(format: "label BEGINSWITH 'Good morning, everyone.'")
    ).firstMatch
    XCTAssertTrue(first.waitForExistence(timeout: 10), "No live transcript.")
    Thread.sleep(forTimeInterval: 14)

    let words = app.scrollViews.firstMatch
    words.swipeDown(velocity: .slow)
    Thread.sleep(forTimeInterval: 1)
    let place = first.frame.minY
    keep("7 reading back", of: app)
    Thread.sleep(forTimeInterval: 4)
    XCTAssertEqual(first.frame.minY, place, accuracy: 1, "New words took the Wearer away.")

    // Back at the end, it follows again: the newest words stay above the controls.
    let latest = app.buttons["Latest Words"]
    for _ in 0..<6 where latest.exists { words.swipeUp(velocity: .fast) }
    XCTAssertTrue(latest.waitForNonExistence(timeout: 2), "The end did not resume it.")
    Thread.sleep(forTimeInterval: 3)
    assertFollowing(app)

    // However short the way back, it is the Wearer's.
    let middle = words.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    middle.press(
      forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: 60)),
      withVelocity: .slow, thenHoldForDuration: 0.3)
    XCTAssertTrue(latest.waitForExistence(timeout: 2), "A short way back was undone.")
    Thread.sleep(forTimeInterval: 3)
    XCTAssertTrue(latest.exists, "New words took the Wearer away.")
    keep("8 short way back", of: app)
    latest.tap()
    XCTAssertTrue(latest.waitForNonExistence(timeout: 2))
    Thread.sleep(forTimeInterval: 2)
    assertFollowing(app)
    keep("9 following", of: app)
  }

  private func assertFollowing(_ app: XCUIApplication) {
    let paragraphs = app.scrollViews.firstMatch.staticTexts.allElementsBoundByIndex
    let end = paragraphs.map(\.frame.maxY).max() ?? .infinity
    XCTAssertLessThanOrEqual(end, app.buttons["Mark"].frame.minY, "It does not follow.")
  }
}
