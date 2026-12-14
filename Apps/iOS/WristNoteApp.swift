import NoteKit
import SwiftData
import SwiftUI
import os

@main
struct WristNoteApp: App {
  private let store: Result<ModelContainer, any Error>
  private let reception: ChunkReception?

  init() {
    // CloudKit sync stays off until just before App Store launch (ADR-0005).
    store = Result {
      try ModelContainer(
        for: NoteStore.schema,
        configurations: ModelConfiguration(cloudKitDatabase: .none)
      )
    }
    do {
      reception = try ChunkReception(modelContainer: store.get())
      reception?.start()
    } catch {
      reception = nil
      Logger(subsystem: "com.canhta.wristnote", category: "app").error(
        "Chunks from the Watch can't be received: \(error)")
    }
  }

  var body: some Scene {
    WindowGroup {
      switch store {
      case .success(let modelContainer):
        NoteListView()
          .modelContainer(modelContainer)
      case .failure:
        ContentUnavailableView(
          "Notes Unavailable",
          systemImage: "exclamationmark.triangle",
          description: Text("WristNote could not open its Note store.")
        )
      }
    }
  }
}
