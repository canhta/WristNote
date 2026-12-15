import Foundation
import NoteKit

/// The answer shape a question-answering model must return, as a strict JSON
/// schema for structured output, and its decoding into an `AnswerDraft`. The
/// instructions live in `Prompt.answer`.
enum AnswerSchema {
  /// The question and the transcript as the model reads them.
  static func userMessage(_ input: QuestionInput) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = input.timeZone
    let day = input.recordedAt.formatted(
      Date.VerbatimFormatStyle(
        format:
          "\(weekday: .wide), \(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits)",
        locale: Locale(identifier: "en_US_POSIX"),
        timeZone: input.timeZone,
        calendar: calendar
      ))
    let transcript = input.segments.map { "[\($0.id)] \($0.text)" }.joined(separator: "\n")
    return """
      Recording date: \(day) (time zone \(input.timeZone.identifier))

      Transcript Segments:
      \(transcript)

      Question: \(input.question)
      """
  }

  static var jsonSchema: [String: Any] {
    [
      "type": "object",
      "properties": [
        "inTranscript": ["type": "boolean"],
        "answer": ["type": "string"],
        "segmentIDs": ["type": "array", "items": ["type": "integer"]],
      ],
      "required": ["inTranscript", "answer", "segmentIDs"],
      "additionalProperties": false,
    ]
  }

  /// The model's reply under `jsonSchema`.
  struct Answer: Decodable {
    let inTranscript: Bool
    let answer: String
    let segmentIDs: [Int]

    var draft: AnswerDraft {
      AnswerDraft(text: answer, isInTranscript: inTranscript, segmentIDs: segmentIDs)
    }
  }
}
