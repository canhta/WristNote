import Foundation

/// Names a Template: a built-in one by a fixed word, a Wearer's own by a
/// `custom.` prefix and a UUID.
public struct TemplateID: RawRepresentable, Hashable, Codable, Sendable {
  public let rawValue: String

  public init(rawValue: String) {
    self.rawValue = rawValue
  }

  public init(_ rawValue: String) {
    self.init(rawValue: rawValue)
  }

  /// A new ID for a Template the Wearer writes.
  public static func custom() -> TemplateID {
    TemplateID("custom.\(UUID().uuidString)")
  }

  /// Whether this ID names a built-in Template rather than a Wearer's own.
  public var isBuiltIn: Bool { !rawValue.hasPrefix("custom.") }
}

/// One section a Template asks the summary for: a heading and, optionally,
/// one line on what to put in it.
public struct TemplateSection: Codable, Hashable, Sendable {
  /// The most characters of a heading.
  public static let headingLimit = 60
  /// The most characters of a section's focus line.
  public static let focusLimit = 120

  public var heading: String
  public var focus: String

  public init(heading: String, focus: String = "") {
    self.heading = heading
    self.focus = focus
  }
}

/// A named set of instructions for how a Note is written: which sections the
/// summary has, what to focus on and how long it is. Built in, or written by
/// the Wearer. A Template shapes the summary and its sections; it never
/// changes the Items (ADR-0012).
public struct Template: Codable, Hashable, Sendable, Identifiable {
  /// The most characters of a Template's instructions.
  public static let instructionLimit = 1_000
  /// The most characters of a Template's name.
  public static let nameLimit = 40
  /// The most sections a Template asks for.
  public static let sectionLimit = 8

  public var id: TemplateID
  public var name: String
  /// One line on what the Template is for, shown where the Wearer picks one.
  public var summary: String
  /// How the Note should be written, in plain words.
  public var instructions: String
  /// The sections the summary should have, in order; empty leaves the
  /// summary as it is today.
  public var sections: [TemplateSection]
  /// Which to-do kinds Add to Reminders selects, and sends automatically, for
  /// a Note written with this Template. It never changes an Item (ADR-0013).
  public var toDoKinds: Set<ItemKind>

  public init(
    id: TemplateID = .custom(), name: String, summary: String = "", instructions: String,
    sections: [TemplateSection] = [], toDoKinds: Set<ItemKind> = ItemKind.defaultToDoKinds
  ) {
    self.id = id
    self.name = name
    self.summary = summary
    self.instructions = instructions
    self.sections = sections
    self.toDoKinds = toDoKinds
  }

  public var isBuiltIn: Bool { id.isBuiltIn }

  /// The Wearer's own copy of this Template, under a new ID and `name`, to
  /// edit without touching the original.
  public func duplicate(named name: String) -> Template {
    Template(
      id: .custom(), name: name, summary: summary, instructions: instructions,
      sections: sections, toDoKinds: toDoKinds
    ).limited()
  }

  /// This Template cut to the limits: trimmed name, instructions of at most
  /// `instructionLimit` characters, at most `sectionLimit` sections with a
  /// heading, each heading and focus cut to its limit. The editor stores
  /// Templates through it, and the pipeline sends only limited Templates to
  /// an Engine.
  public func limited() -> Template {
    func cut(_ text: String, _ limit: Int) -> String {
      String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(limit))
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    return Template(
      id: id,
      name: cut(name, Self.nameLimit),
      summary: cut(summary, Self.instructionLimit),
      instructions: cut(instructions, Self.instructionLimit),
      sections:
        sections
        .map {
          TemplateSection(
            heading: cut($0.heading, TemplateSection.headingLimit),
            focus: cut($0.focus, TemplateSection.focusLimit))
        }
        .filter { !$0.heading.isEmpty }
        .prefix(Self.sectionLimit)
        .map { $0 },
      toDoKinds: toDoKinds.intersection(ItemKind.toDoKinds)
    )
  }

  /// Whether this is the Default Template: no instructions and no sections,
  /// so the Note is written exactly as it is without Templates.
  public var isDefault: Bool { id == .default }

  /// Whether the Template asks for anything once cut to the limits:
  /// instructions or sections. One that does not, Default above all, adds no
  /// summary pass to the Note (ADR-0012).
  public var asksForSections: Bool {
    let limited = limited()
    return !limited.instructions.isEmpty || !limited.sections.isEmpty
  }
}

extension TemplateID {
  /// The Template that writes a Note the way WristNote always has.
  public static let `default` = TemplateID("default")
  public static let oneOnOne = TemplateID("one-on-one")
  public static let standUp = TemplateID("stand-up")
  public static let customerCall = TemplateID("customer-call")
  public static let interview = TemplateID("interview")
  public static let lecture = TemplateID("lecture")
  public static let brainstorm = TemplateID("brainstorm")
  /// A one-off instruction for one re-write: not a stored Template, so a
  /// Note written with it keeps no Template ID.
  public static let oneOff = TemplateID("one-off")
}

/// The language a built-in Template is read in. Both are written natively,
/// not translated word for word.
public enum TemplateLanguage: String, CaseIterable, Codable, Hashable, Sendable {
  case english = "en"
  case vietnamese = "vi"

  /// The language for an interface in `locale`: Vietnamese for a Vietnamese
  /// interface, English otherwise.
  public init(locale: Locale) {
    self = locale.language.languageCode?.identifier == "vi" ? .vietnamese : .english
  }
}

/// The section a Note's summary has because its Template asked for it.
public struct NoteSection: Codable, Hashable, Sendable {
  public var heading: String
  /// What the section says, as plain lines.
  public var text: String

  public init(heading: String, text: String) {
    self.heading = heading
    self.text = text
  }

  /// The section's text as rows to show: one per line, a leading `- ` or
  /// `* ` list marker removed, blank lines dropped.
  public var lines: [String] {
    text.split(whereSeparator: \.isNewline).compactMap { line in
      var row = line.trimmingCharacters(in: .whitespaces)
      if row.hasPrefix("- ") || row.hasPrefix("* ") {
        row = String(row.dropFirst(2)).trimmingCharacters(in: .whitespaces)
      }
      return row.isEmpty ? nil : row
    }
  }

  /// Whether the section says only that the Recording never touched it: the
  /// one line the summary pass writes then, in either Note language
  /// (`note-sections`).
  public var isNotDiscussed: Bool {
    guard lines.count == 1, let line = lines.first else { return false }
    let said = line.trimmingCharacters(in: CharacterSet(charactersIn: ". ")).folded
    return Self.notDiscussed.contains(said)
  }

  private static let notDiscussed: Set<String> = [
    "Not discussed".folded, "Không được nhắc đến".folded,
  ]
}

/// What a Note keeps of the Template it was written with: the ID it came
/// from, if any, and a snapshot of what was sent, so editing or deleting the
/// Template never changes the Note.
public struct AppliedTemplate: Codable, Hashable, Sendable {
  /// The Template the snapshot was taken from; nil for a one-off instruction
  /// that was never saved as a Template.
  public var id: TemplateID?
  public var name: String
  public var instructions: String
  public var sections: [TemplateSection]
  /// The to-do kinds the Template selected for Reminders.
  public var toDoKinds: Set<ItemKind>
  /// Which precedence step chose it.
  public var source: TemplateSource

  public init(_ template: Template, source: TemplateSource) {
    self.id = source == .oneOff ? nil : template.id
    self.name = template.name
    self.instructions = template.instructions
    self.sections = template.sections
    self.toDoKinds = template.toDoKinds
    self.source = source
  }

  /// The snapshot as a Template again, to write the Note with it once more.
  public var template: Template {
    Template(
      id: id ?? .oneOff, name: name, instructions: instructions,
      sections: sections, toDoKinds: toDoKinds)
  }

  /// Whether the Template this Note was written with has changed since, so
  /// the Note no longer reads the way the Template does now. A deleted
  /// Template (`current` nil) and a one-off instruction are never outdated:
  /// there is nothing newer to write it with.
  public func isOutdated(comparedWith current: Template?) -> Bool {
    guard let current, id == current.id else { return false }
    return current.instructions != instructions || current.sections != sections
  }
}

/// Which step of the precedence chose a Note's Template (ADR-0012).
public enum TemplateSource: String, Codable, Hashable, Sendable {
  /// Chosen for this Note: on the next-event card or by re-writing it.
  case note
  /// A one-off instruction the Wearer gave when re-writing this Note.
  case oneOff
  /// The default of the Note's Series.
  case series
  /// A Rule whose condition matched.
  case rule
  /// The default the Wearer set for the Note's Mode.
  case mode
  /// Nothing else applied.
  case `default`
}
