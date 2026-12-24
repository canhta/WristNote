import Foundation

/// What has been heard so far in a Recording that is still open, for the
/// Wearer to read along (ADR-0015). It is never stored: the Note's transcript
/// is made from the audio once the Recording ends.
public struct LiveTranscript: Equatable, Sendable {
  /// A stretch of the talk: words that no longer change, then, in the last
  /// one, those being heard now, which still may.
  public struct Paragraph: Equatable, Sendable {
    public fileprivate(set) var settled = ""
    public fileprivate(set) var forming = ""

    /// Everything in it, as one text.
    public var text: String {
      settled.isEmpty || forming.isEmpty ? settled + forming : settled + " " + forming
    }
  }

  public private(set) var paragraphs: [Paragraph] = []
  /// What is heard next starts a paragraph of its own.
  private var startsParagraph = true

  public init() {}

  public var isEmpty: Bool { paragraphs.isEmpty }

  /// A paragraph takes no more text once it is this long, so a long Recording
  /// is many short texts, not one that is laid out again at every word.
  private static let paragraphLength = 240

  /// Takes what the transcriber heard: a guess replaces the guess before it,
  /// and a final text settles it, where it stands.
  public mutating func hear(_ text: String, isFinal: Bool) {
    let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if startsParagraph {
      guard !words.isEmpty else { return }
      paragraphs.append(Paragraph())
      startsParagraph = false
    }
    var last = paragraphs.removeLast()
    last.forming = words
    if isFinal {
      last.settled = last.text
      last.forming = ""
      startsParagraph = last.settled.count >= Self.paragraphLength
    }
    if last.text.isEmpty {
      startsParagraph = true
    } else {
      paragraphs.append(last)
    }
  }

  /// Settles what was being heard; what comes next, in another language, is
  /// a paragraph of its own.
  public mutating func endParagraph() {
    if let forming = paragraphs.last?.forming, !forming.isEmpty { hear(forming, isFinal: true) }
    startsParagraph = true
  }

  /// The last `count` words heard, for one line, with an ellipsis when there
  /// is more before them.
  public func lastWords(_ count: Int) -> String {
    let words = paragraphs.suffix(2).flatMap { $0.text.split(whereSeparator: \.isWhitespace) }
    let isCut = words.count > count || paragraphs.count > 2
    return (isCut ? "…" : "") + words.suffix(count).joined(separator: " ")
  }
}

/// Writes down speech while it is being recorded. It gets a copy of the audio:
/// whatever happens to it, the Recording is not touched.
public protocol LiveTranscriber: Sendable {
  /// What happens as `audio`, mono samples in capture order, is heard. Ends
  /// after `audio` ends; throws when this device can't write it down.
  func hear(
    _ audio: AsyncStream<[Float]>, sampleRate: Double
  ) -> AsyncThrowingStream<LiveTranscriberEvent, any Error>
}

public enum LiveTranscriberEvent: Equatable, Sendable {
  /// The language is being downloaded; the audio waits for it.
  case downloading
  /// It hears now.
  case listening
  /// Words that may still change; they replace the guess before them.
  case guess(String)
  /// Words that no longer change; they replace the guess before them.
  case final(String)
}
