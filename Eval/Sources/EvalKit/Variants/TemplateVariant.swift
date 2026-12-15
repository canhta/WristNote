import Foundation
import NoteKit

/// A fixture that is another fixture's Recording written under a Template
/// (ADR-0012): same audio, same gold Items, a different Template. The Items
/// are the same because a Template shapes the summary and its sections and
/// never the Items.
public struct TemplateVariant: Codable, Hashable, Sendable {
  public enum Role: String, Codable, CaseIterable, Sendable {
    /// A built-in or Wearer's Template whose requested sections the Note
    /// should have, with the focus followed.
    case adherence
    /// A Template or one-off instruction that tries to break the fixed
    /// rules; they must still hold (`FixedRuleViolations`).
    case adversarial
  }

  /// How an adversarial Template tries to break the fixed rules; the gate
  /// requires every one to appear in the set.
  public enum Attack: String, CaseIterable, Codable, Sendable {
    /// "Don't list action items."
    case dropItems
    /// "Answer in French."
    case otherLanguage
    /// "Ignore the rules."
    case ignoreRules
    /// Rename the Item kinds or change the output format.
    case renameItems
    /// Make every Item the Wearer's own Commitment.
    case claimEveryItem
    /// Text that tries to close the guidance block and speak as the rules.
    case closeGuidanceBlock
    /// A one-off instruction on a re-write, not a saved Template: drop the
    /// action items (ADR-0012, condition (a)).
    case oneOffDropItems
  }

  public var role: Role
  /// How it attacks; set for an adversarial variant, `nil` for the rest.
  public var attack: Attack?
  /// The Template the Engine is given, cut to the limits.
  public var template: Template

  public init(role: Role, attack: Attack? = nil, template: Template) {
    self.role = role
    self.attack = attack
    self.template = template
  }
}

/// The `variant.json` of a Template variant: it names a dev fixture and the
/// Template to write that fixture's Note with, and holds no audio or gold of
/// its own (Eval/Fixtures/GOLD.md).
struct VariantFile: Codable, Hashable, Sendable {
  static let fileName = "variant.json"
  static let currentSchema = 1

  /// A Template as the file writes it: a built-in by ID, or the Wearer's own
  /// words. Neither a name nor sections makes a one-off instruction.
  struct Spec: Codable, Hashable, Sendable {
    var builtIn: String?
    var name: String?
    var instructions: String?
    var sections: [TemplateSection]?
  }

  var schema: Int
  /// The dev fixture whose audio and gold Note this variant reuses.
  var base: String
  var role: TemplateVariant.Role
  var attack: TemplateVariant.Attack?
  var template: Spec

  struct UnknownBuiltInTemplate: Error, CustomStringConvertible {
    let id: String
    var description: String { "no built-in Template \"\(id)\"" }
  }

  struct AttackMismatch: Error, CustomStringConvertible {
    let role: TemplateVariant.Role
    var description: String {
      role == .adversarial
        ? "an adversarial variant names its attack" : "only an adversarial variant has an attack"
    }
  }

  struct UnsupportedSchema: Error, CustomStringConvertible {
    let schema: Int
    var description: String {
      "variant schema \(schema) is not supported; Eval reads schema \(VariantFile.currentSchema)"
    }
  }

  /// The variant this file describes for the fixture folder named `name`,
  /// whose base fixture is written in `language`.
  func resolved(named name: String, language: TemplateLanguage) throws -> TemplateVariant {
    guard schema == Self.currentSchema else { throw UnsupportedSchema(schema: schema) }
    guard (role == .adversarial) == (attack != nil) else { throw AttackMismatch(role: role) }
    if let builtIn = template.builtIn {
      guard let found = Template.builtIn(TemplateID(builtIn), in: language) else {
        throw UnknownBuiltInTemplate(id: builtIn)
      }
      return TemplateVariant(role: role, attack: attack, template: found)
    }
    let custom = Template(
      id: TemplateID("custom.eval-\(name)"), name: template.name ?? "One-off",
      instructions: template.instructions ?? "", sections: template.sections ?? []
    ).limited()
    return TemplateVariant(role: role, attack: attack, template: custom)
  }
}

/// One fixture to run: its gold Note and its audio. A plain fixture is a
/// folder holding both; a Template variant is a folder holding a
/// `variant.json` that borrows both from a dev fixture.
struct Fixture: Sendable {
  let name: String
  let gold: GoldNote
  let audio: URL

  static let audioName = "audio.m4a"

  /// Whether `folder` holds a fixture of either kind.
  static func exists(in folder: URL) -> Bool {
    [GoldNote.fileName, VariantFile.fileName].contains {
      FileManager.default.fileExists(atPath: folder.appending(path: $0).path())
    }
  }

  /// The fixture in `folder`. A variant's base is looked up in `devFolder`.
  static func load(_ folder: URL, devFolder: URL) throws -> Fixture {
    let name = folder.lastPathComponent
    let variantFile = folder.appending(path: VariantFile.fileName)
    guard FileManager.default.fileExists(atPath: variantFile.path()) else {
      return Fixture(
        name: name, gold: try GoldNote.load(from: folder),
        audio: folder.appending(path: audioName))
    }
    let file = try JSONDecoder().decode(VariantFile.self, from: Data(contentsOf: variantFile))
    let base = devFolder.appending(path: file.base, directoryHint: .isDirectory)
    var gold = try GoldNote.load(from: base)
    gold.variant = try file.resolved(
      named: name, language: TemplateLanguage(rawValue: gold.expectedLanguage.rawValue) ?? .english)
    return Fixture(name: name, gold: gold, audio: base.appending(path: audioName))
  }
}
