import Foundation
import NoteKit
import SwiftData
import Testing
import TransferKit
import WristKitTestSupport

@testable import PipelineKit

/// The Template names on the Watch follow every setting they depend on,
/// without the screen that changed it having to say so.
@Suite struct WatchTemplateNamesPublisherTests {
  @Test @MainActor func theNamesAreSentAgainInTheNewNoteLanguageWhenTheProfileChanges()
    async throws
  {
    let suiteName = "WatchTemplateNamesTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }
    var settings = TemplateSettings()
    settings.modeDefaults[.meeting] = .customerCall
    settings.store(in: defaults)
    Profile(noteLanguage: .english).store(in: defaults)
    let sent = Changeable<[WatchTemplateNames]>([])
    let publisher = WatchTemplateNamesPublisher(
      modelContainer: try Fixture.container(),
      templates: { .stored(in: UserDefaults(suiteName: suiteName) ?? .standard) },
      send: { names in sent.current.append(names) })
    await publisher.start()
    let english = try #require(Template.builtIn(.customerCall, in: .english)).name
    let vietnamese = try #require(Template.builtIn(.customerCall, in: .vietnamese)).name
    #expect(sent.current.last?.name(for: .meeting, at: .now) == english)

    Profile(noteLanguage: .vietnamese).store(in: defaults)

    try await waitUntil { sent.current.last?.name(for: .meeting, at: .now) == vietnamese }
  }
}
