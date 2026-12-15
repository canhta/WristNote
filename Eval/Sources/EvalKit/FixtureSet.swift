import Foundation

/// The two sets of fixtures. `dev` lives in the repository and is seen while
/// building and tuning prompts, by any run and any worker. `golden` lives
/// outside the repository and is held out: it is only for comparing Engines,
/// models or prompt versions to make a decision (ADR-0008).
public enum FixtureSet: String, CaseIterable, Sendable {
  case dev
  case golden
}
