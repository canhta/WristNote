import Foundation
import SwiftData
import TestScratch
import Testing

@testable import NoteKit

/// ADR-0005: the stored models stay CloudKit-compatible.
@Suite struct NoteStoreTests {
  @Test func noAttributeIsUnique() {
    for entity in NoteStore.schema.entities {
      for attribute in entity.attributes {
        #expect(!attribute.isUnique, "\(entity.name).\(attribute.name) is unique")
      }
    }
  }

  @Test func everyRelationshipIsOptionalWithAnInverse() {
    let relationships = NoteStore.schema.entities.flatMap { entity in
      entity.relationships.map { (entity.name, $0) }
    }
    #expect(!relationships.isEmpty)
    for (entity, relationship) in relationships {
      #expect(relationship.isOptional, "\(entity).\(relationship.name) is required")
      #expect(relationship.inverseName != nil, "\(entity).\(relationship.name) has no inverse")
      #expect(relationship.deleteRule != .deny, "\(entity).\(relationship.name) denies deletes")
    }
  }

  @Test func everyAttributeHasADefaultOrIsOptional() {
    for entity in NoteStore.schema.entities {
      for attribute in entity.attributes {
        #expect(
          attribute.isOptional || attribute.defaultValue != nil,
          "\(entity.name).\(attribute.name) has no default")
      }
    }
  }

  /// A composite attribute read back from disk must decode: a stored NULL
  /// inside one fails a cast when the Note is read. Empty collections are
  /// the likely NULLs: a Template with no sections or no to-do kinds, a Note
  /// with no Segments, Marks or deliveries.
  @Test func aNoteWithEmptyCollectionsReadsBackFromDisk() throws {
    let url = TestScratch.path("NoteStoreTests").appending(path: "Notes.store")
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let noteID = UUID()
    do {
      let container = try ModelContainer(
        for: NoteStore.schema,
        configurations: ModelConfiguration(url: url, cloudKitDatabase: .none))
      let context = ModelContext(container)
      let note = Note(id: noteID)
      context.insert(note)
      note.appliedTemplate = AppliedTemplate(
        Template(id: TemplateID("custom.empty"), name: "Empty", instructions: "", toDoKinds: []),
        source: .note)
      note.stages = NoteStages(transcription: nil, writing: .openAI)
      note.calendarEvent = CalendarContext(title: "Design sync", attendees: [])
      try context.save()
    }
    let container = try ModelContainer(
      for: NoteStore.schema,
      configurations: ModelConfiguration(url: url, cloudKitDatabase: .none))
    let note = try #require(
      try ModelContext(container).fetch(
        FetchDescriptor<Note>(predicate: #Predicate { $0.id == noteID })
      ).first)
    #expect(note.appliedTemplate?.toDoKinds == [])
    #expect(note.appliedTemplate?.sections == [])
    #expect(note.toDoKinds == [])
    #expect(note.segments.isEmpty)
    #expect(note.calendarEvent?.attendees == [])
  }
}
