/// Holds whoever passes it until the test releases it, so a test can act
/// while a call is under way without waiting on a clock.
actor Gate {
  private var isReleased = false
  private var arrivals = 0
  private var held: [CheckedContinuation<Void, Never>] = []
  private var watchers: [CheckedContinuation<Void, Never>] = []

  /// Waits here until `release`; passes at once after it.
  func pass() async {
    arrivals += 1
    for watcher in watchers { watcher.resume() }
    watchers = []
    guard !isReleased else { return }
    await withCheckedContinuation { held.append($0) }
  }

  /// Returns once someone has come to the gate.
  func reached() async {
    guard arrivals == 0 else { return }
    await withCheckedContinuation { watchers.append($0) }
  }

  func release() {
    isReleased = true
    for caller in held { caller.resume() }
    held = []
  }
}
