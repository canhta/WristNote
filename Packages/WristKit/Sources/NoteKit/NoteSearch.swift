import Foundation

/// What the Wearer typed in the search field and which Mode chip they chose.
public struct NoteSearch: Equatable, Sendable {
  public var text: String
  /// Nil keeps Notes of every Mode.
  public var mode: Mode?

  public init(text: String = "", mode: Mode? = nil) {
    self.text = text
    self.mode = mode
  }

  /// True when the text holds no word to look for.
  public var isEmpty: Bool { terms.isEmpty }

  private var terms: [String] {
    text.folded.split(whereSeparator: \.isWhitespace).map(String.init)
  }

  /// The Notes that match, in the order given. A Note matches when it has the
  /// chosen Mode and every word of the text appears in its title, one-liner,
  /// transcript, Items or calendar event.
  public func results(from notes: [Note]) -> [Note] {
    let terms = terms
    return notes.filter { note in
      if let mode, note.mode != mode { return false }
      guard !terms.isEmpty else { return true }
      let haystack = Self.searchableText(of: note).folded
      return terms.allSatisfy { haystack.contains($0) }
    }
  }

  private static func searchableText(of note: Note) -> String {
    var parts = [note.title, note.oneLiner, note.calendarEvent?.title ?? ""]
    parts += note.segments.map(\.text)
    parts += (note.items ?? []).map(\.text)
    return parts.joined(separator: "\n")
  }
}
