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
    Self.folded(text).split(whereSeparator: \.isWhitespace).map(String.init)
  }

  /// The Notes that match, in the order given. A Note matches when it has the
  /// chosen Mode and every word of the text appears in its title, one-liner,
  /// transcript, Items or calendar event.
  public func results(from notes: [Note]) -> [Note] {
    let terms = terms
    return notes.filter { note in
      if let mode, note.mode != mode { return false }
      guard !terms.isEmpty else { return true }
      let haystack = Self.folded(Self.searchableText(of: note))
      return terms.allSatisfy { haystack.contains($0) }
    }
  }

  private static func searchableText(of note: Note) -> String {
    var parts = [note.title, note.oneLiner, note.calendarEvent?.title ?? ""]
    parts += note.segments.map(\.text)
    parts += (note.items ?? []).map(\.text)
    return parts.joined(separator: "\n")
  }

  /// Lower case without accents, so "nguyen" finds "Nguyễn" and "dat" finds "Đặt".
  private static func folded(_ text: String) -> String {
    text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
      .replacingOccurrences(of: "đ", with: "d")
  }
}
