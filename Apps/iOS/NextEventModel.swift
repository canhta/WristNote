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
  /// Told each time the next event is looked up, so the Watch can name its
  /// Template.
  @ObservationIgnored private let templateNames: WatchTemplateNamesPublisher?

  init(
    calendar: CalendarSetup, outbox: WatchOutbox, templateNames: WatchTemplateNamesPublisher?
  ) {
    self.calendar = calendar
    self.outbox = outbox
    self.templateNames = templateNames
  }

  /// Looks the next event up again. Nothing shows while calendar context is
  /// off or nothing is coming up.
  func refresh() async {
    let next = await calendar.nextEvent()
    if next != event { promptSent = false }
    event = next
    await templateNames?.nextEventChanged(next)
  }

  /// Asks the Watch to offer a meeting Recording named after the event. With
  /// no Watch app to ask, the button stays as it was.
  func recordOnWatch() {
    guard let event else { return }
    promptSent = outbox.send(RecordPrompt(eventTitle: event.title, mode: .meeting))
  }
}
