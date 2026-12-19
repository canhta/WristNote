import Foundation
import NoteKit
import SwiftUI

/// What a status, Mode or Item kind looks like: glyph, colour and word
/// together, never colour alone (DESIGN.md, Colour).
public enum Tone: Equatable, Sendable {
  /// The microphone is on.
  case live
  /// Waiting is not a problem: queued, sending, making the Note.
  case waiting
  /// Something needs the Wearer.
  case attention

  public var style: AnyShapeStyle {
    switch self {
    case .live: AnyShapeStyle(Palette.live)
    case .waiting: AnyShapeStyle(.secondary)
    case .attention: AnyShapeStyle(Palette.attention)
    }
  }
}

/// Where a Note stands while it is not ready: the glyph, word and tone of its
/// In progress row and status block.
public struct StatusIndicator: Equatable, Sendable {
  public let title: String
  public let systemImage: String
  public let tone: Tone

  /// Nil for a ready Note, which shows its content instead.
  public init?(status: NoteStatus, locale: Locale = .current) {
    switch status {
    case .ready: return nil
    case .recording:
      systemImage = "record.circle"
      tone = .live
    case .syncing:
      systemImage = "arrow.up.circle"
      tone = .waiting
    case .queued:
      systemImage = "clock"
      tone = .waiting
    case .processing:
      systemImage = "circle.dotted"
      tone = .waiting
    case .failed:
      systemImage = "exclamationmark.triangle.fill"
      tone = .attention
    }
    title = status.wearerLabel(in: locale)
  }
}

extension Mode {
  /// The Mode's glyph. A Mode not yet known looks like a Memo, the most
  /// common kind.
  public var systemImage: String {
    switch self {
    case .memo, .auto: "waveform"
    case .meeting: "person.2.fill"
    case .lecture: "book.fill"
    }
  }
}

extension ItemKind {
  /// What the Wearer acts on, in the order a Note shows it: what they owe
  /// first (DESIGN.md, Priorities).
  public static let actionable: [ItemKind] = [.commitment, .task, .ask, .followUp, .decision]
  /// The rest, shown after the Template's sections and the Flagged Marks.
  public static let reference: [ItemKind] = [.keyPoint, .term, .reviewQuestion, .openQuestion]

  public var systemImage: String {
    switch self {
    case .commitment: "checkmark.circle"
    case .ask: "arrow.down.left.circle"
    case .followUp: "arrow.up.right.circle"
    case .decision: "checkmark.seal"
    case .keyPoint: "smallcircle.filled.circle"
    case .term: "character.book.closed"
    case .reviewQuestion: "questionmark.circle"
    case .task: "checklist"
    case .openQuestion: "questionmark.bubble"
    }
  }

  /// The Item kind's colour. Kinds the Wearer acts on carry a colour; the
  /// rest are secondary.
  public var tint: AnyShapeStyle {
    switch self {
    case .commitment, .task: AnyShapeStyle(Palette.accent)
    case .ask: AnyShapeStyle(Palette.ask)
    case .followUp: AnyShapeStyle(Palette.followUp)
    case .decision: AnyShapeStyle(Palette.decision)
    case .keyPoint, .term, .reviewQuestion, .openQuestion: AnyShapeStyle(.secondary)
    }
  }
}
