import Observation
import PipelineKit
import TransferKit

/// The next calendar event, for the card on top of the Notes, and the
/// shortcut that offers a Recording of it on the Watch.
@MainActor @Observable
final class NextEventModel {
  private(set) var event: CalendarEvent?
  private(set) var promptSent = false

  @ObservationIgnored private let calendar: CalendarSetup
  @ObservationIgnored private let outbox: WatchOutbox
  /// Called when the next event is looked up again, so the Watch can be told
  /// its Template.
  @ObservationIgnored var refreshed: () -> Void = {}

  init(calendar: CalendarSetup, outbox: WatchOutbox) {
    self.calendar = calendar
    self.outbox = outbox
  }

  /// Looks the next event up again. Nothing shows while calendar context is
  /// off or nothing is coming up.
  func refresh() async {
    let next = await calendar.nextEvent()
    if next != event { promptSent = false }
    event = next
    refreshed()
  }

  /// Asks the Watch to offer a meeting Recording named after the event.
  func recordOnWatch() {
    guard let event else { return }
    outbox.send(RecordPrompt(eventTitle: event.title, mode: .meeting))
    promptSent = true
  }
}
