import XCTest

/// Single steps an agent runs on the iPhone through
/// `.github/scripts/ui-tests.sh --drive <step>`; skipped in a test run.
@MainActor
final class DriveSteps: XCTestCase {
  private var environment: [String: String] { ProcessInfo.processInfo.environment }

  override func setUp() async throws {
    continueAfterFailure = false
  }

  /// Launches the app with `--launch` arguments, then prints the
  /// accessibility tree and keeps a screenshot in the result bundle.
  func testScreen() throws {
    try XCTSkipUnless(environment["WRISTNOTE_DRIVE"] == "screen", "Not driving.")
    let arguments = (environment["WRISTNOTE_LAUNCH_ARGUMENTS"] ?? "")
      .split(separator: " ").map(String.init)
    let app = launch(arguments)
    RunLoop.current.run(until: .now.addingTimeInterval(3))
    print(app.debugDescription)
    let screenshot = XCTAttachment(screenshot: app.screenshot())
    screenshot.name = "screen"
    screenshot.lifetime = .keepAlways
    add(screenshot)
  }

  /// Taps Retry on every failed Note in the Note list.
  func testRetryFailedNotes() throws {
    try XCTSkipUnless(environment["WRISTNOTE_DRIVE"] == "retry-failed", "Not driving.")
    let app = launch([])
    let retries = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'Retry '"))
    _ = retries.firstMatch.waitForExistence(timeout: 5)
    let count = retries.count
    for _ in 0..<count where retries.firstMatch.exists {
      retries.firstMatch.tap()
      RunLoop.current.run(until: .now.addingTimeInterval(1))
    }
    print("Retried \(count) failed Notes.")
  }
}
