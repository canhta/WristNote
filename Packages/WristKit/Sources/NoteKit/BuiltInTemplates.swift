import Foundation

extension Template {
  /// The built-in Templates in `language`, Default first. They are code, not
  /// stored data: an app update changes them for every later Note, and the
  /// Notes already written keep their snapshot.
  public static func builtIns(in language: TemplateLanguage) -> [Template] {
    BuiltIn.all.map { $0.template(in: language) }
  }

  /// Default in `language`: no instructions and no sections, so the Note is
  /// written the way it always has been.
  public static func `default`(in language: TemplateLanguage) -> Template {
    BuiltIn.standard.template(in: language)
  }

  /// The built-in Template with `id` in `language`; nil for any other ID.
  public static func builtIn(_ id: TemplateID, in language: TemplateLanguage) -> Template? {
    BuiltIn.all.first { $0.id == id }?.template(in: language)
  }
}

/// One built-in Template. Its words are in `BuiltInTemplates.xcstrings`,
/// written natively in each language and read in the language asked for, not
/// the interface's: a Template is sent to the Engine to write a Note.
private struct BuiltIn {
  let id: TemplateID
  let sectionCount: Int
  var hasInstructions = true

  func template(in language: TemplateLanguage) -> Template {
    let locale = Locale(identifier: language.rawValue)
    func text(_ part: String) -> String {
      localized(key: "template.\(id.rawValue).\(part)", table: "BuiltInTemplates", in: locale)
    }
    return Template(
      id: id, name: text("name"), summary: text("summary"),
      instructions: hasInstructions ? text("instructions") : "",
      sections: (0..<sectionCount).map {
        TemplateSection(
          heading: text("section.\($0 + 1).heading"), focus: text("section.\($0 + 1).focus"))
      })
  }

  static let standard = BuiltIn(id: .default, sectionCount: 0, hasInstructions: false)

  static let all: [BuiltIn] = [
    standard,
    BuiltIn(id: .oneOnOne, sectionCount: 4),
    BuiltIn(id: .standUp, sectionCount: 3),
    BuiltIn(id: .customerCall, sectionCount: 4),
    BuiltIn(id: .interview, sectionCount: 4),
    BuiltIn(id: .lecture, sectionCount: 3),
    BuiltIn(id: .brainstorm, sectionCount: 3),
  ]
}
