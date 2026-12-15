import Foundation

/// The sets of fixtures, one folder each under the fixtures root. `dev` is
/// seen while building and tuning prompts, by any run and any worker.
/// `templates` holds Template variants of dev fixtures (the same audio and
/// gold Items under a Template, `variant.json`), so it is tuned on like dev.
/// `golden` is held out: it is only for comparing Engines, models or prompt
/// versions to make a decision (ADR-0008).
public enum FixtureSet: String, CaseIterable, Sendable {
  case dev
  case golden
  case templates

  /// Whether the set may be read and tuned on: every set but `golden`.
  public var isTunable: Bool { self != .golden }
}
