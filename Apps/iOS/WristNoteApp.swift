import NoteKit
import SwiftData
import SwiftUI

@main
struct WristNoteApp: App {
  private let store: Result<ModelContainer, any Error>

  init() {
    // CloudKit sync stays off until just before App Store launch (ADR-0005).
    store = Result {
      try ModelContainer(
        for: NoteStore.schema,
        configurations: ModelConfiguration(cloudKitDatabase: .none)
      )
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
