import EngineKit
import Foundation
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

  /// The most confidence an Item whose owner is unknown may carry (ADR-0014).
  static let unknownOwnerConfidenceLimit = 0.5

  /// The draft's Items as they may be stored: each must cite at least one
  /// Segment, and only Segments the draft contains; wrist text keeps at most
  /// `ItemContent.wristTextWordLimit` words; confidence is within 0 to 1, and
  /// at most `unknownOwnerConfidenceLimit` when the owner is unknown; a
  /// spoken due date becomes a day counted from when and where the Recording
  /// was made, at the time of day said with it; only a to-do keeps a title
  /// (its sentence when the Engine gave none), details and a priority; the
  /// Evidence timestamp points into the original Recording audio.
  func validatedItems(
    mappedThrough offsetMap: OffsetMap,
    recordedAt: Date,
    timeZone: TimeZone
  ) -> [ItemContent] {
    let known = Set(segments.map(\.id))
    return
      items
      .filter { item in
        !item.evidence.segmentIDs.isEmpty && item.evidence.segmentIDs.allSatisfy(known.contains)
      }
      .map { item in
        let confidence = min(max(item.confidence, 0), 1)
        var evidence = item.evidence
        evidence.timestampMilliseconds = offsetMap.originalMilliseconds(
          evidence.timestampMilliseconds)
        let day = item.due?.resolved(recordedAt: recordedAt, timeZone: timeZone)
        let timed = day.flatMap { day in item.dueTime?.on(day, timeZone: timeZone) }
        let isToDo = item.kind.isToDo
        let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return ItemContent(
          kind: item.kind,
          text: item.text,
          title: isToDo ? (title.isEmpty ? item.text : title) : "",
          details: isToDo ? item.details.trimmingCharacters(in: .whitespacesAndNewlines) : "",
          wristText: item.wristText
            .split(whereSeparator: \.isWhitespace)
            .prefix(ItemContent.wristTextWordLimit)
            .joined(separator: " "),
          owner: item.owner,
          due: timed ?? day,
          dueHasTime: timed != nil,
          priority: isToDo ? item.priority : nil,
          confidence: item.owner == .unknown
            ? min(confidence, Self.unknownOwnerConfidenceLimit) : confidence,
          evidence: evidence,
          quote: item.quote
        )
      }
  }
}
