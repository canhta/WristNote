/// What plays audio on this device besides a Recording, such as the player of
/// Evidence clips. A Recording and a clip share the one audio session, and
/// capture comes first: the `RecordingSession` holds playback from just before
/// it opens the microphone until the microphone is no longer needed, whatever
/// started the Recording. The players of the Watch and the iPhone adopt it.
@MainActor public protocol Playback: AnyObject {
  /// A Recording is about to open the microphone: what plays stops before
  /// this returns, and nothing plays until `endHold()`. The audio session is
  /// the Recording's from here on, so it is not deactivated, now or when a
  /// clip that was starting gives up. Holding twice is holding once.
  func hold()
  /// No Recording needs the microphone: clips may play again.
  func endHold()
}
