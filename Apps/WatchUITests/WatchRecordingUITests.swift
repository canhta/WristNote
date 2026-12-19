import XCTest

/// Drives the Watch app on the owner's Watch or the `WristNote Watch`
/// simulator. Recording needs the paired iPhone to receive the Chunks; the
/// iPhone then makes the Note, which pays OpenAI for a few seconds of audio.
@MainActor
final class WatchRecordingUITests: XCTestCase {
  override func setUp() async throws {
    continueAfterFailure = false
    try XCTSkipUnless(
      ProcessInfo.processInfo.environment["WRISTNOTE_WATCH_RECORDING"] == "1",
      "Recording makes a paid Note: run .github/scripts/ui-tests.sh watch.")
  }

  func testRecordsAndSendsToIPhone() {
    let app = XCUIApplication()
    app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    addUIInterruptionMonitor(withDescription: "Microphone") { alert in
      let allow = alert.buttons["Allow"]
      guard allow.exists else { return false }
      allow.tap()
      return true
    }
    app.launch()

    let record = app.buttons["Record"]
    XCTAssertTrue(record.waitForExistence(timeout: 15))
    record.tap()
    let gotIt = app.buttons["Got it"]
    if gotIt.waitForExistence(timeout: 3) { gotIt.tap() }
    let stop = app.buttons["Stop"].firstMatch
    XCTAssertTrue(stop.waitForExistence(timeout: 10), "The Recording did not start.")
    RunLoop.current.run(until: .now.addingTimeInterval(5))
    stop.tap()

    let sent = app.staticTexts["Sent to iPhone"]
    XCTAssertTrue(sent.waitForExistence(timeout: 120), "The Chunks did not reach the iPhone.")
  }
}
