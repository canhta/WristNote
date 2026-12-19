import XCTest

/// Drives the iPhone app on a device or the simulator. Every test needs the
/// developer's OpenAI key from the script and is skipped without it; the
/// Note tests pay OpenAI for a few seconds of speech each. A key already
/// saved on the iPhone stays: it is pasted only when none is saved, or when
/// the key test is run on its own to replace it.
@MainActor
final class WristNoteUITests: XCTestCase {
  override func setUp() async throws {
    continueAfterFailure = false
    try OpenAIKey.requireOnPasteboard()
  }

  func testSavesTheOpenAIKey() {
    if ProcessInfo.processInfo.environment["WRISTNOTE_REPLACE_KEY"] == "1" {
      saveKey(in: launch(["-openEngineSetup"])) { OpenAIKey.paste(into: $0, of: $1) }
    } else {
      ensureKey()
    }

    let app = launch(["-openEngineSetup"])
    XCTAssertTrue(
      app.staticTexts["Your OpenAI key is saved on this iPhone."].waitForExistence(timeout: 10))
  }

  func testRecordsANote() {
    ensureKey()

    let noteID = UUID()
    let app = launch(["-recordSpokenNote", noteID.uuidString])
    XCTAssertEqual(settledStatus(of: noteID, in: app), "ready")
  }

  func testRetriesAFailedNote() {
    ensureKey()
    let noteID = UUID()
    XCTAssertEqual(
      settledStatus(
        of: noteID, in: launch(["-recordSpokenNote", noteID.uuidString, "-refuseNotes"])),
      "failed")

    let app = launch([])
    let retry = app.buttons["Retry \(noteID.uuidString)"]
    XCTAssertTrue(retry.waitForExistence(timeout: 10))
    retry.tap()
    XCTAssertEqual(settledStatus(of: noteID, in: app), "ready")
  }
}
