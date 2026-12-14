import EngineKit
import NoteKit

extension NoteDraft {
  /// The draft's Segments placed in the original Recording audio.
  func segments(mappedThrough offsetMap: OffsetMap) -> [Segment] {
    segments.map { segment in
      var segment = segment
      segment.startMilliseconds = offsetMap.originalMilliseconds(segment.startMilliseconds)
      return segment
    }
  }

  /// The draft's Items as they may be stored: each must cite at least one
  /// Segment, and only Segments the draft contains; wrist text keeps at most
  /// `ItemContent.wristTextWordLimit` words; the Evidence timestamp points
  /// into the original Recording audio.
  func validatedItems(mappedThrough offsetMap: OffsetMap) -> [ItemContent] {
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
        item.evidence.timestampMilliseconds = offsetMap.originalMilliseconds(
          item.evidence.timestampMilliseconds)
        return item
      }
  }
}
