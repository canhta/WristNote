import Foundation
import Testing

@testable import NoteKit

@Suite struct StoragePolicyTests {
  static func protection(of url: URL) throws -> FileProtectionType? {
    try FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))[
      .protectionKey] as? FileProtectionType
  }

  @Test func protectingAFileSetsTheNoteStorageProtectionClass() throws {
    let directory = FileManager.default.temporaryDirectory.appending(
      path: "StoragePolicy-\(UUID())")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let file = directory.appending(path: "audio.m4a")
    try Data("audio".utf8).write(to: file)

    try StoragePolicy.protect(file)

    #expect(try Self.protection(of: file) == StoragePolicy.fileProtection)
  }

  @Test func aProtectedDirectoryIsCreatedWithItsParentsProtected() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "StoragePolicy-\(UUID())")
    let directory = root.appending(path: "Audio", directoryHint: .isDirectory)

    try StoragePolicy.createProtectedDirectory(at: directory)

    #expect(try Self.protection(of: directory) == StoragePolicy.fileProtection)
  }

  @Test func protectingEverythingInAFolderCoversNestedFiles() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "StoragePolicy-\(UUID())")
    let nested = root.appending(path: "a/b", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
    let file = nested.appending(path: "x.store-wal")
    try Data("x".utf8).write(to: file)

    try StoragePolicy.protectContents(of: root)

    #expect(try Self.protection(of: file) == StoragePolicy.fileProtection)
    #expect(try Self.protection(of: nested) == StoragePolicy.fileProtection)
  }

  @Test func protectingAMissingFileThrows() {
    let missing = FileManager.default.temporaryDirectory.appending(path: "gone-\(UUID())")
    #expect(throws: (any Error).self) { try StoragePolicy.protect(missing) }
  }
}
