import Foundation
import SwiftData

/// Keeps the main context's models current with what another context saves,
/// such as the pipeline's on its actor. A screen's query fetches its Notes
/// again after such a save, which refreshes them, but a model the main
/// context holds and no query fetches keeps its old values: an Item ticked
/// off or added to Reminders still showed open until a relaunch. Each save
/// elsewhere fetches its updated models again on the main context, which
/// refreshes them in place for the screens observing them.
@MainActor public final class MainContextRefresher {
  private let container: ModelContainer
  private var observer: (any NSObjectProtocol)?

  public init(container: ModelContainer) {
    self.container = container
    let main = ObjectIdentifier(container.mainContext)
    observer = NotificationCenter.default.addObserver(
      forName: ModelContext.didSave, object: nil, queue: nil
    ) { [weak self] notification in
      guard let context = notification.object as? ModelContext,
        ObjectIdentifier(context) != main,
        let updated = notification.userInfo?[
          ModelContext.NotificationKey.updatedIdentifiers.rawValue] as? [PersistentIdentifier],
        !updated.isEmpty
      else { return }
      Task { @MainActor in self?.refresh(Set(updated)) }
    }
  }

  isolated deinit {
    if let observer { NotificationCenter.default.removeObserver(observer) }
  }

  private func refresh(_ identifiers: Set<PersistentIdentifier>) {
    refetch(Note.self, identifiers)
    refetch(Item.self, identifiers)
    refetch(Recording.self, identifiers)
    refetch(Series.self, identifiers)
  }

  private func refetch<Model: PersistentModel>(
    _ type: Model.Type, _ identifiers: Set<PersistentIdentifier>
  ) {
    let mine = identifiers.filter { $0.entityName == Schema.entityName(for: type) }
    guard !mine.isEmpty else { return }
    _ = try? container.mainContext.fetch(
      FetchDescriptor<Model>(predicate: #Predicate { mine.contains($0.persistentModelID) }))
  }
}
