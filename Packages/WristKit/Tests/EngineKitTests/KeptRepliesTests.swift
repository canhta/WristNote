import Foundation
import NoteKit
import Testing

@testable import EngineKit

/// Replies kept for a rerun are Note data: filed under their Note, protected
/// like the Notes, and gone with the Note or after a day.
@Suite struct KeptRepliesTests {
  let directory: URL
  let replies: KeptReplies

  init() throws {
    directory = FileManager.default.temporaryDirectory
      .appending(path: "KeptRepliesTests-\(UUID().uuidString)")
    replies = try KeptReplies(directory: directory)
  }

  static func key(_ text: String) -> UploadKey {
    var request = URLRequest(url: URL(string: "https://api.openai.com/v1/responses")!)
    request.httpMethod = "POST"
    request.httpBody = Data(text.utf8)
    return UploadKey(request)
  }

  static func protection(of url: URL) throws -> FileProtectionType? {
    try FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))[
      .protectionKey] as? FileProtectionType
  }

  func files(of noteID: UUID) -> [String] {
    (try? FileManager.default.contentsOfDirectory(
      atPath: directory.appending(path: noteID.uuidString).path(percentEncoded: false))) ?? []
  }

  @Test func aKeptReplyIsFiledUnderItsNoteWithTheNoteProtectionClass() throws {
    let noteID = UUID()
    let key = Self.key("extraction")

    try replies.keep(Data("{}".utf8), for: key, of: noteID)

    let folder = directory.appending(path: noteID.uuidString)
    let file = folder.appending(path: key.rawValue)
    #expect(files(of: noteID) == [key.rawValue])
    #expect(try Self.protection(of: file) == StoragePolicy.fileProtection)
    #expect(try Self.protection(of: folder) == StoragePolicy.fileProtection)
    #expect(try Self.protection(of: directory) == StoragePolicy.fileProtection)
  }

  @Test func aKeptReplyIsTakenOnceAndOnlyForItsNote() throws {
    let noteID = UUID()
    let key = Self.key("extraction")
    try replies.keep(Data("{}".utf8), for: key, of: noteID)

    #expect(replies.take(key, of: UUID()) == nil)
    #expect(replies.take(key, of: noteID) == Data("{}".utf8))
    #expect(replies.take(key, of: noteID) == nil)
  }

  @Test func removingANotesRepliesLeavesOtherNotesReplies() throws {
    let deleted = UUID()
    let other = UUID()
    try replies.keep(Data("a".utf8), for: Self.key("a"), of: deleted)
    try replies.keep(Data("b".utf8), for: Self.key("b"), of: deleted)
    try replies.keep(Data("c".utf8), for: Self.key("c"), of: other)

    try replies.remove(noteID: deleted)

    #expect(files(of: deleted).isEmpty)
    #expect(
      !FileManager.default.fileExists(
        atPath: directory.appending(path: deleted.uuidString).path(percentEncoded: false)))
    #expect(files(of: other).count == 1)
  }

  @Test func removingRepliesOfANoteWithNoneDoesNothing() throws {
    try replies.remove(noteID: UUID())
  }

  @Test func repliesOlderThanADayAreDeletedWhenTheStoreOpens() throws {
    let noteID = UUID()
    try replies.keep(Data("old".utf8), for: Self.key("old"), of: noteID)
    try replies.keep(Data("new".utf8), for: Self.key("new"), of: noteID)
    let old = directory.appending(path: noteID.uuidString).appending(
      path: Self.key("old").rawValue)
    try FileManager.default.setAttributes(
      [.modificationDate: Date.now.addingTimeInterval(-2 * 86_400)],
      ofItemAtPath: old.path(percentEncoded: false))

    _ = try KeptReplies(directory: directory)

    #expect(files(of: noteID) == [Self.key("new").rawValue])
  }

  @Test func aFileOutsideAnyNoteFolderIsRemovedWhenTheStoreOpens() throws {
    let stray = directory.appending(path: "stray")
    try Data("{}".utf8).write(to: stray)

    _ = try KeptReplies(directory: directory)

    #expect(!FileManager.default.fileExists(atPath: stray.path(percentEncoded: false)))
  }

  @Test func aKeptReplyThatCannotBeReadIsNotUsedAndIsRemoved() throws {
    let noteID = UUID()
    let key = Self.key("extraction")
    try replies.keep(Data("{}".utf8), for: key, of: noteID)
    let file = directory.appending(path: noteID.uuidString).appending(path: key.rawValue)
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o000], ofItemAtPath: file.path(percentEncoded: false))

    #expect(replies.take(key, of: noteID) == nil)
    #expect(files(of: noteID).isEmpty)
  }
}
