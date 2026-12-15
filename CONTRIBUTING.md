# Contributing

Bug reports, questions and pull requests are welcome. For anything larger than a fix, open an issue or a [Discussion](https://github.com/canhta/WristNote/discussions) first.

## Setup

You need Xcode 27 and XcodeGen (`brew install xcodegen`).

```sh
xcodegen generate   # again after any change to project.yml
open WristNote.xcodeproj
```

The paired simulators, the checks and every other command are under [Commands in AGENTS.md](AGENTS.md#commands). Before you send a change, these must pass (CI runs them too): the WristKit and Eval tests, `swift format lint`, and both app builds.

## Rules

Read [AGENTS.md](AGENTS.md) (written for agents, it applies to everyone), [GLOSSARY.md](GLOSSARY.md) and the [ADRs](docs/adr/). In short:

- Use the glossary words: `Note`, `Wearer`, `Chunk`.
- Keep one version of everything. Replace old code instead of adding a `V2`, a shim or a flag.
- Write the test first. Fix the code, not the test.
- Never log transcripts, audio, Note content or keys.

## Sending a change

Fork, branch, and open a pull request that names the issue and says how you tested it. Commit subjects say what changed, e.g. `Count Question answers in the usage meter (#41)`. The maintainer pushes straight to `main` after the same checks.

Contributions are licensed under [Apache-2.0](LICENSE).
