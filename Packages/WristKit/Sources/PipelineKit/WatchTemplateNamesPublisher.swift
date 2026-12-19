import Foundation
import NoteKit
import SwiftData
import TransferKit

/// Keeps the Template names the Watch shows current: it derives them the way
/// the pipeline resolves a Note's Template (`WearerTemplates`) and sends them
/// again whenever anything they depend on changes: the Templates, the Rules
/// or the Profile's Note language (any change to the app's defaults), a
/// Series default (any save to the Note store), or the next calendar event.
/// Names that have not changed are not sent again.
public actor WatchTemplateNamesPublisher: ModelActor {
  public nonisolated let modelContainer: ModelContainer
  public nonisolated let modelExecutor: any ModelExecutor

  private let templates: @Sendable () -> WearerTemplates
  private let send: @Sendable (WatchTemplateNames) -> Void
  private var nextEvent: CalendarEvent?
  private var lastSent: WatchTemplateNames?
  private var observers: [any NSObjectProtocol] = []

  /// - Parameters:
  ///   - templates: The Wearer's Templates as they stand.
  ///   - send: Hands the names to the Watch, such as `WatchContextOutbox`.
  public init(
    modelContainer: ModelContainer,
    templates: @escaping @Sendable () -> WearerTemplates = { .stored() },
    send: @escaping @Sendable (WatchTemplateNames) -> Void
  ) {
    self.modelContainer = modelContainer
    self.modelExecutor = DefaultSerialModelExecutor(modelContext: ModelContext(modelContainer))
    self.templates = templates
    self.send = send
  }

  isolated deinit {
    for observer in observers { NotificationCenter.default.removeObserver(observer) }
  }

  /// Starts watching for changes and sends the names once.
  public func start() {
    guard observers.isEmpty else { return }
    let changed: @Sendable (Notification) -> Void = { [weak self] _ in
      Task { await self?.publish() }
    }
    observers = [
      NotificationCenter.default.addObserver(
        forName: UserDefaults.didChangeNotification, object: nil, queue: nil,
        using: changed),
      NotificationCenter.default.addObserver(
        forName: ModelContext.didSave, object: nil, queue: nil, using: changed),
    ]
    publish()
  }

  /// The next calendar event was looked up again.
  public func nextEventChanged(_ event: CalendarEvent?) {
    nextEvent = event
    publish()
  }

  /// Sends the names even when they have not changed, such as when a Watch
  /// app can be reached again.
  public func resend() {
    lastSent = nil
    publish()
  }

  private func publish() {
    let names = templates().watchNames(nextEvent: nextEvent, in: modelContext)
    guard names != lastSent else { return }
    lastSent = names
    send(names)
  }
}
