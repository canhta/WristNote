import Foundation
import NoteKit

public enum TransferError: Error, Equatable {
  /// A received file carried no readable Chunk metadata.
  case missingChunkMetadata
}

extension ChunkMetadata {
  private enum Field {
    static let noteID = "noteID"
    static let sequence = "sequence"
    static let startMilliseconds = "startMilliseconds"
    static let durationMilliseconds = "durationMilliseconds"
    static let isFinal = "isFinal"
    static let mode = "mode"
    static let marks = "marks"
    static let isPartial = "isPartial"
    static let noticeGiven = "noticeGiven"
    static let startedAt = "startedAt"
    static let source = "source"
  }

  /// The metadata as a property-list dictionary, the form WatchConnectivity
  /// carries alongside a transferred file.
  public var transferMetadata: [String: Any] {
    [
      Field.noteID: recording.noteID.uuidString,
      Field.sequence: sequence,
      Field.startMilliseconds: startMilliseconds,
      Field.durationMilliseconds: durationMilliseconds,
      Field.isFinal: isFinal,
      Field.mode: recording.mode.rawValue,
      Field.marks: marks,
      Field.isPartial: isPartial,
      Field.noticeGiven: recording.noticeGiven,
      Field.startedAt: recording.startedAt.timeIntervalSinceReferenceDate,
      Field.source: recording.source.rawValue,
    ]
  }

  /// Reads the metadata back from a transferred file's dictionary.
  public init(transferMetadata dictionary: [String: Any]?) throws {
    guard let dictionary,
      let noteIDText = dictionary[Field.noteID] as? String,
      let noteID = UUID(uuidString: noteIDText),
      let sequence = dictionary[Field.sequence] as? Int,
      let startMilliseconds = dictionary[Field.startMilliseconds] as? Int,
      let durationMilliseconds = dictionary[Field.durationMilliseconds] as? Int,
      let isFinal = dictionary[Field.isFinal] as? Bool,
      let modeText = dictionary[Field.mode] as? String,
      let mode = Mode(rawValue: modeText),
      let marks = dictionary[Field.marks] as? [Int],
      let isPartial = dictionary[Field.isPartial] as? Bool,
      let noticeGiven = dictionary[Field.noticeGiven] as? Bool,
      let startedAtSeconds = dictionary[Field.startedAt] as? Double,
      let sourceText = dictionary[Field.source] as? String,
      let source = RecordingSource(rawValue: sourceText)
    else { throw TransferError.missingChunkMetadata }
    self.init(
      recording: RecordingStart(
        noteID: noteID, mode: mode, noticeGiven: noticeGiven,
        startedAt: Date(timeIntervalSinceReferenceDate: startedAtSeconds), source: source),
      sequence: sequence,
      startMilliseconds: startMilliseconds,
      durationMilliseconds: durationMilliseconds,
      isFinal: isFinal,
      marks: marks,
      isPartial: isPartial
    )
  }
}
