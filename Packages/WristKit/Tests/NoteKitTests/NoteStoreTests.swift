import SwiftData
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
}
