import XCTest

/// The developer's OpenAI key, which `.github/scripts/ui-tests.sh` puts on
/// the iPhone's pasteboard from `privates/.env` for the run and empties
/// after it. The tests never hold the key: they paste it into the key field
/// through its Paste menu, never type it (XCTest records typed text).
enum OpenAIKey {
  /// Set to 1 by the script while the key is on the pasteboard.
  static let environmentName = "WRISTNOTE_KEY_ON_PASTEBOARD"

  /// Skips the test when the key is not on the pasteboard, so runs without
  /// one (CI) stay offline.
  static func requireOnPasteboard() throws {
    try XCTSkipUnless(
      ProcessInfo.processInfo.environment[environmentName] == "1",
      "No OpenAI key: run .github/scripts/ui-tests.sh with --env privates/.env.")
  }

  /// Pastes the pasteboard into a field through its Paste menu.
  @MainActor static func paste(into field: XCUIElement, of app: XCUIApplication) {
    field.tap()
    let menuItem = app.menuItems["Paste"]
    let button = app.buttons["Paste"]
    for _ in 0..<3 {
      field.press(forDuration: 1)
      if menuItem.waitForExistence(timeout: 3) {
        menuItem.tap()
        return
      }
      if button.exists {
        button.tap()
        return
      }
    }
    XCTFail("The key field showed no Paste menu.")
  }
}
