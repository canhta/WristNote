import EngineKit
import NoteKit

extension NoteDraft {
  /// The draft's Items as they may be stored: each must cite at least one
  /// Segment, and only Segments the draft contains; wrist text keeps at most
  /// `ItemContent.wristTextWordLimit` words.
  var validatedItems: [ItemContent] {
    let known = Set(segments.map(\.id))
    return
      items
      .filter { item in
        !item.evidence.segmentIDs.isEmpty && item.evidence.segmentIDs.allSatisfy(known.contains)
      }
      .map { item in
        var item = item
        item.wristText = item.wristText
          .split(whereSeparator: \.isWhitespace)
          .prefix(ItemContent.wristTextWordLimit)
          .joined(separator: " ")
        return item
      }
  }
}
