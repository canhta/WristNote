import XCTest

/// The steps the tests and the driver share.
@MainActor
extension XCTestCase {
  /// Launches the app afresh in English with the given arguments.
  func launch(_ arguments: [String]) -> XCUIApplication {
    let app = XCUIApplication()
    app.terminate()
    app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + arguments
    app.launch()
    return app
  }

  /// On the open OpenAI screen: removes a saved key, puts a new one on the
  /// key field with `enter`, and saves it, which closes the screen.
  func saveKey(in app: XCUIApplication, enter: (XCUIElement, XCUIApplication) -> Void) {
    let field = app.secureTextFields["OpenAI API key"]
    let remove = app.buttons["Remove Key"]
    XCTAssertTrue(waitForEither(field, remove), "The OpenAI screen did not open.")
    if remove.exists {
      remove.tap()
      XCTAssertTrue(field.waitForExistence(timeout: 10))
    }
    enter(field, app)
    let save = app.buttons["Agree and Save Key"]
    XCTAssertTrue(save.waitForExistence(timeout: 5))
    XCTAssertTrue(save.isEnabled, "The key field stayed empty.")
    save.tap()
    XCTAssertTrue(field.waitForNonExistence(timeout: 10), "The key was not saved.")
  }

  /// Saves the key on the pasteboard when the iPhone has none; a saved key
  /// stays.
  func ensureKey() {
    let app = launch(["-openEngineSetup"])
    let saved = app.staticTexts["Your OpenAI key is saved on this iPhone."]
    let field = app.secureTextFields["OpenAI API key"]
    XCTAssertTrue(waitForEither(saved, field), "The OpenAI screen did not open.")
    guard !saved.exists else { return }
    saveKey(in: app) { OpenAIKey.paste(into: $0, of: $1) }
  }

  /// The Note's status once it is ready or failed, read from its row in the
  /// Note list; nil, and a failure, when it settles on neither in time.
  func settledStatus(of noteID: UUID, in app: XCUIApplication, timeout: TimeInterval = 240)
    -> String?
  {
    let row = app.descendants(matching: .any)
      .matching(NSPredicate(format: "identifier BEGINSWITH %@", noteID.uuidString)).firstMatch
    let deadline = Date.now.addingTimeInterval(timeout)
    var status: String?
    while Date.now < deadline {
      if row.exists {
        status = row.identifier.split(separator: " ").last.map(String.init)
        if status == "ready" || status == "failed" { return status }
      }
      RunLoop.current.run(until: .now.addingTimeInterval(2))
    }
    XCTFail("The Note was still \(status ?? "missing") after \(Int(timeout)) s.")
    return nil
  }

  private func waitForEither(_ first: XCUIElement, _ second: XCUIElement) -> Bool {
    let deadline = Date.now.addingTimeInterval(15)
    while Date.now < deadline {
      if first.exists || second.exists { return true }
      RunLoop.current.run(until: .now.addingTimeInterval(0.5))
    }
    return false
  }
}
