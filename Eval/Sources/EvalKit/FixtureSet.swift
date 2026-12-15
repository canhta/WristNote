import Foundation

/// The two sets of fixtures, one folder each under the fixtures root. `dev`
/// is committed and seen while building and tuning prompts, by any run and any
/// worker. `golden` is git-ignored, never committed, and held out: it is only
/// for comparing Engines, models or prompt versions to make a decision
/// (ADR-0008).
public enum FixtureSet: String, CaseIterable, Sendable {
  case dev
  case golden
}
