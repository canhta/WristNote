import EngineKit
import Foundation
import NoteKit

/// How a Recording's Marks become flagged entries: the pipeline works out
/// which Segments sit around each Mark, the Engine summarises them, and the
/// pipeline keeps one summary per Mark with Evidence it chose itself.
public enum FlaggedMarks {
  /// The Marks that have speech within `FlaggedMark.windowMilliseconds` of
  /// them, with the Segments spoken there. `marks` and the Segments' places
  /// are on the original Recording's timeline.
  public static func contexts(
    marks: [Int],
    segments: [SegmentAudio],
    mappedThrough offsetMap: OffsetMap
  ) -> [MarkContext] {
    contexts(
      marks: marks,
      spoken: segments.map { segment in
        let start = offsetMap.originalMilliseconds(segment.startMilliseconds)
        return (id: segment.id, range: start..<start + segment.durationMilliseconds)
      })
  }

  /// The same for a stored transcript, whose Segments are already on the
  /// original Recording's timeline: a Note being re-written.
  static func contexts(marks: [Int], segments: [Segment]) -> [MarkContext] {
    contexts(
      marks: marks,
      spoken: segments.map {
        (id: $0.id, range: $0.startMilliseconds..<$0.startMilliseconds + $0.durationMilliseconds)
      })
  }

  private static func contexts(marks: [Int], spoken: [(id: Int, range: Range<Int>)])
    -> [MarkContext]
  {
    marks.sorted().enumerated().compactMap { index, mark in
      let window = (mark - FlaggedMark.windowMilliseconds)...(mark + FlaggedMark.windowMilliseconds)
      let nearby = spoken.filter { $0.range.overlaps(window) }.map(\.id)
      return nearby.isEmpty
        ? nil : MarkContext(index: index, milliseconds: mark, segmentIDs: nearby)
    }
  }
}

extension Range<Int> {
  fileprivate func overlaps(_ window: ClosedRange<Int>) -> Bool {
    lowerBound <= window.upperBound && upperBound > window.lowerBound
  }
}

extension NoteDraft {
  /// The draft's flags as they may be stored: one per Mark in `contexts`, the
  /// first the Engine gave, with a summary that says something. The Evidence
  /// is the Segments around the Mark that the draft's transcript contains,
  /// and the Mark's own time, whatever the Engine cited.
  func validatedFlags(for contexts: [MarkContext]) -> [FlaggedMark] {
    let known = Set(segments.map(\.id))
    var flagged = Set<Int>()
    return flags.compactMap { flag in
      let summary = flag.summary.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !summary.isEmpty, let context = contexts.first(where: { $0.index == flag.markIndex }),
        flagged.insert(flag.markIndex).inserted
      else { return nil }
      let segmentIDs = context.segmentIDs.filter(known.contains)
      guard !segmentIDs.isEmpty else { return nil }
      return FlaggedMark(
        summary: summary,
        evidence: Evidence(segmentIDs: segmentIDs, timestampMilliseconds: context.milliseconds))
    }
    .sorted { $0.markMilliseconds < $1.markMilliseconds }
  }
}
