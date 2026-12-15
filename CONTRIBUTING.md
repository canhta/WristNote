# Contributing

Bug reports, questions and pull requests are welcome. For anything larger than a fix, open an issue or a [Discussion](https://github.com/canhta/WristNote/discussions) first.

## Setup

You need Xcode 27 and XcodeGen (`brew install xcodegen`).

```sh
xcodegen generate   # again after any change to project.yml
open WristNote.xcodeproj
```

Create the paired simulators once:

```sh
xcrun simctl pair \
  "$(xcrun simctl create 'WristNote Watch' com.apple.CoreSimulator.SimDeviceType.Apple-Watch-SE-3-44mm)" \
  "$(xcrun simctl create 'WristNote iPhone' com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro)"
```

## Checks

These must pass before you send a change. CI runs them too.

```sh
swift test --package-path Packages/WristKit
swift test --package-path Eval
swift format lint --strict --recursive Apps Packages Eval
xcodebuild -scheme WristNote -destination 'platform=iOS Simulator,name=WristNote iPhone' build
xcodebuild -scheme 'WristNote Watch App' -destination 'platform=watchOS Simulator,name=WristNote Watch' build
```

## Rules

Read [AGENTS.md](AGENTS.md) (written for agents, it applies to everyone), [GLOSSARY.md](GLOSSARY.md) and the [ADRs](docs/adr/). In short:

- Use the glossary words: `Note`, `Wearer`, `Chunk`.
- Keep one version of everything. Replace old code instead of adding a `V2`, a shim or a flag.
- Write the test first. Fix the code, not the test.
- Never log transcripts, audio, Note content or keys.

## Sending a change

Fork, branch, and open a pull request that names the issue and says how you tested it. Commit subjects say what changed, e.g. `Count Question answers in the usage meter (#41)`. The maintainer pushes straight to `main` after the same checks.

Contributions are licensed under [Apache-2.0](LICENSE).
