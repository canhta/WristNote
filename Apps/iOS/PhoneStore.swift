import Foundation
import NoteKit
import SwiftData

/// The one Note store of this process, opened on first use by the app or by a
/// Shortcuts action that the system runs without opening the app.
enum PhoneStore {
  /// CloudKit sync stays off until just before App Store launch (ADR-0005).
  static let container = Result<ModelContainer, any Error> {
    let directory = try PhoneStorage.store()
    let container = try ModelContainer(
      for: NoteStore.schema,
      configurations: ModelConfiguration(
        url: directory.appending(path: "WristNote.store"), cloudKitDatabase: .none)
    )
    try StoragePolicy.protectContents(of: directory)
    return container
  }
}
