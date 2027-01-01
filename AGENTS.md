# WristNote

Watch-first personal AI note taker. All Swift, iOS 27 + watchOS 27, no backend, no accounts. The spec is GitHub issue #1; tickets are its sub-issues.

Before naming anything, read `GLOSSARY.md`. Before changing architecture, read `docs/adr/`. Before relying on a platform, model or price fact, check `docs/research/` (cited) or the official docs via context7. Facts from memory are guesses.

## Layout

```
project.yml              XcodeGen spec; the .xcodeproj is generated
Apps/iOS  Apps/Watch  Apps/Widgets   thin targets: screens and wiring
Apps/Shared              recording intents shared by the Watch app and the Widgets
Apps/Icon                AppIcon.icon (Icon Composer)
Packages/WristKit        all logic, one module per seam:
  NoteKit                domain: Note, Recording, Item, Series, Rule, Template, Profile
  CaptureKit             the record screen's session (Watch and iPhone), Recorder, Chunk rotation
  TransferKit            Watch→iPhone Chunk transfer and reassembly, the Watch's link, its Notes and question, the iPhone's outbox to the Watch
  EngineKit              Engine and its stages, OpenAIEngine, AppleEngine, EngineSelection, EngineSetup
  DestinationKit         Destination protocol + Reminders, Webhook, Share, Shortcuts
  PipelineKit            iPhone pipeline: Chunks → Engine → stored Note → Destinations
  SpeakerKit             tells the voices in a Recording apart on the iPhone (ADR-0014)
  DesignKit              design tokens and shared views (DESIGN.md)
Eval/                    macOS CLI scoring Engines against fixtures
  Fixtures/dev           synthetic fixtures; prompts are tuned here
  Fixtures/templates     Template variants of dev fixtures
  Fixtures/golden        held-out real recordings, committed and public; decisions only (ADR-0008)
  Cassettes/             recorded dev responses for the offline regression test
  Results/               records of golden and gate runs, and kept baselines, cited by decisions
privates/.env            OPENAI_API_KEY for Eval and live tests, release signing inputs; gitignored
```

## Commands

You need Xcode 27 and XcodeGen (`brew install xcodegen`).

- `xcodegen generate` after any change to targets or `project.yml`, then `open WristNote.xcodeproj`
- `swift test --package-path Packages/WristKit` — the fast suite; green before every commit
- Tests that need a file or folder get one from `TestScratch.path(_:)` / `TestScratch.directory(_:)` (`Packages/WristKit/Tests/TestScratch`, a product Eval's tests use too), never from `FileManager.default.temporaryDirectory`: everything is removed when the test process ends, pass or fail. Production code that writes under the temp directory removes it when it is done.
- `xcodebuild -scheme WristNote -destination 'generic/platform=iOS Simulator' -derivedDataPath <dir> CODE_SIGNING_ALLOWED=NO build`, then `.github/scripts/check-strings.py <dir>` — the strings check; green after adding or removing a Wearer-facing string (the iPhone build also builds the Watch app and Widgets)
- `swift build --package-path Eval` and `swift test --package-path Eval` — Eval compiles and its offline tests pass; green before every commit that touches EngineKit or Eval. The live run stays manual: `swift run --package-path Eval eval --env <privates/.env> [--set dev|golden] [--runs <n>]`. Every run writes a JSON record and a Markdown report (headline, stages, breakdowns, operations, worst fixtures, judge calibration); a dev run's go to `Eval/Results/dev/`, which is not committed. Eval talks to OpenAI only. `--transcription replay` extracts from the transcriptions the dev cassettes recorded (the report says so, and its WER and SyER are not re-measured) and `--transcription reference` extracts from each fixture's reference transcript (transcription not measured; the report says so): both skip the transcription cost, for extraction, prompt and model work. Golden refuses `replay` and accepts `reference` for extraction, prompt and model decisions; a transcription decision needs a live golden run. `--judge-model <id>` picks the judge for one run among the configured models; a comparison across extraction models is refused when the judge is one of the compared models, so name another with `--judge-model` or use `--no-judge`. `--transcribe-with apple|openai` and `--extract-with apple|openai` put each stage where the app's setting can (ADR-0004; both default to OpenAI): Apple transcription runs SpeechTranscriber on the Mac, and each fixture is transcribed in its gold Note's expected language unless `--spoken-language en|vi` names one; Apple extraction needs Apple Intelligence ready on the Mac, whose Siri language must match the Mac's, and takes no OpenAI extraction setting. The judge still runs on OpenAI. `--set` defaults to `dev` (full per-fixture output, `--show-items` for transcripts and Items; `--filter kind=memo|meeting|lecture,lang=en|accent|vi|mixed,cond=<condition>` and `--sample <n>` pick fixtures by their place in the taxonomy, and are refused for golden). `--runs` defaults to 1 on dev and 3 on golden; every metric prints a 95% bootstrap interval and the run-to-run spread. Items match by the calibrated judge (`ModelConfiguration.judge`), which is calibrated on the held-out split and reported at the start of every run; judge prompts are tuned only with `eval calibrate --split tuning`, never on the held-out split, whose pairs stay unread; `--no-judge` falls back to the keyword rule on dev. `eval compare <A> <B>` (`current` or `transcription=apple|openai,extraction=apple|openai,extraction-model=<id>,reasoning-effort=<level>,keywords=on|off,language-hint=on|off`; `language-hint=off` sends OpenAI transcription no `languages[]`; a setting a system does not name stays the app's, so `extraction-model=<id>` alone keeps reasoning effort `none`, and each report prints the effective effort) runs two systems over the same fixtures (3 runs by default), judged the same way, and names a winner only when the paired bootstrap interval excludes zero and neither system lost a fixture run (it reports the runs each lost). `eval record` saves the Engine's raw responses and the judge's verdicts for the dev fixtures as cassettes in `Eval/Cassettes/dev` and rewrites `Eval/Cassettes/baseline.json`; `swift test --package-path Eval` scores the cassettes again offline, judged matching included, and fails when the scores move without the baseline. After a deliberate scorer change run `swift run --package-path Eval eval baseline` and commit `baseline.json` with it. Cassettes are never recorded for the golden set. `--set golden` prints scores per kind and in total only, refuses `--show-items` and `--no-judge`, refuses a judge below 0.9 accuracy or 0.8 kappa, writes `Eval/Results/golden-<time>.json` and `.md`, and exits non-zero while the golden set is empty or holds a gold Note with `"reviewed": false`. The golden set (#9, ADR-0008) is real speech others published under CC0 or CC BY, rebuilt by `Eval/Fixtures/fetch-real.py` (never downloaded from YouTube); its gold Notes are written by hand from the source's human transcript and reviewed by someone who did not write them (the checklist in `Eval/Fixtures/GOLD.md`)
- Templates in Eval (ADR-0012, #77): `Eval/Fixtures/templates` holds Template variants of dev fixtures (a `variant.json` naming a dev fixture and a Template; `Eval/Fixtures/GOLD.md`), run with `--set templates` (tuned on like dev; `--template <built-in id>` writes every fixture of another set with a built-in; compare systems take `template=<id>`). Extraction never sees a Template: its sections come from a separate summary pass (`note-sections.v2`, #102), which Eval runs after extraction as the app does, and Default makes none. Their cassettes live in `Eval/Cassettes/templates` with `templates-baseline.json` (`eval record --set templates`, `eval baseline --set templates`). The judge checks each requested section for template adherence (`judge-adherence`, tuned only with `eval calibrate --split tuning --task adherence`; its held-out split `templates-heldout.v1.json` was written blind and its pairs stay unread). `swift run --package-path Eval eval gate templates [--env <privates/.env>] [--transcription live|replay] [--judge-model <id>] [--runs 3] [--check] [--all]` is the gate Templates must keep passing to change Notes (passed in `Eval/Results/gate-templates-20261224T122404Z`; a change to `note-sections`, the summary pass or the built-ins runs it again): judge held-out agreement (and no language under 0.85), each built-in's adherence, zero fixed-rule violations under the adversarial Templates (their Items identical to what extraction wrote in the same run, their sections in the Note language), and, offline, that every extraction request under a built-in is Default's byte for byte; `--check` runs only the offline checks. Its record goes to `Eval/Results/gate-templates-<time>.json` and `.md`, which the commit that changes them cites. Thresholds are never lowered.
- Eval's OpenAI cost (#105, `docs/research/openai-cost.md`): text calls go on Flex, half of Standard (`--standard` sends Standard, for a run that measures latency: Flex latency is not the app's); a transcription is paid once per process and reused across runs and both sides of a compare, in memory only (`--fresh` pays each again, for a run that measures transcription's run-to-run spread); judge verdicts are kept for the process and, outside golden, in `~/Library/Caches/WristNoteEval/judge` (`--fresh` asks again). Every run prints and records what it paid next to Standard, its cached-token share, Flex retries and verdict hit rate.
- `swift format --in-place --recursive Apps Packages Eval`; `swift format lint --strict --recursive Apps Packages Eval` must print nothing
- `xcodebuild -scheme WristNote -destination 'platform=iOS Simulator,name=WristNote iPhone' build`
- `xcodebuild -scheme 'WristNote Watch App' -destination 'platform=watchOS Simulator,name=WristNote Watch' build`
- UI tests (#106), in the background with no Mac screen: `.github/scripts/ui-tests.sh device <udid> --env privates/.env` (signs with the App Store Connect key) or `.github/scripts/ui-tests.sh simulator [--env privates/.env]`; `--only <test>`, `--drive screen [--launch "<args>"]` (prints the accessibility tree, keeps a screenshot) or `--drive retry-failed`, and `watch <udid> --env …` for the Watch's Record test. The key goes to the device pasteboard on stdin and is pasted, never typed (XCTest records typed text), the script fails if the result bundle, its readout, the log or DerivedData hold it, and a saved key stays unless `--only testSavesTheOpenAIKey`. Without `--env` the key and Note tests skip. `-recordSpokenNote <UUID>` (a synthesized spoken Recording through the app's Engine) and `-refuseNotes` (every Note fails) are the DEBUG launch arguments behind them; each Note test pays OpenAI for a few seconds of speech
- The two simulators are a pair. If they are missing:
  `xcrun simctl pair "$(xcrun simctl create 'WristNote Watch' com.apple.CoreSimulator.SimDeviceType.Apple-Watch-SE-3-44mm)" "$(xcrun simctl create 'WristNote iPhone' com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro)"`
- Releases: push a `v*` tag (`v0.1.0`, or `v0.1.0-rc.1` for a pre-release). `.github/workflows/release.yml` refuses a commit whose CI is not green on `main`, uploads to TestFlight and creates the GitHub Release (ADR-0011); `.github/scripts/provision-signing.sh <privates/.env>` renews the signing secrets
- CI (`.github/workflows/ci.yml`, runner `xcode-27`) runs five parallel jobs on every branch push and fork PR: WristKit tests, Eval build and tests, format lint, iPhone build and Watch build (generic simulator destinations), each followed by the strings check. Each job writes a summary and annotates failures; runs on `main` are never cancelled. `.github/workflows/docs.yml` (ubuntu) runs lychee, typos (`_typos.toml`) and actionlint when Markdown or a workflow changes, and weekly. `.github/workflows/codeql.yml` analyses the workflows only: CodeQL cannot extract Swift built with Xcode 27 (#64)

## Strings

English is the development language and Vietnamese is complete (#51, ADR-0010). Every Wearer-facing string is in a String Catalog, one table per feature next to its code: `Localizable` per app target (`Apps/iOS`, `Apps/Watch`, `Apps/Widgets`), `Templates` (iOS, Watch), `Intents` (`Apps/Shared`, in both the Watch app and the Widgets), `InfoPlist` (permission strings; the English stays in `project.yml`), and one table per WristKit module that speaks to the Wearer (`WearerWords` and `BuiltInTemplates` in NoteKit, `Recording` in CaptureKit, `WatchNotes` in TransferKit, `EngineBlock` in EngineKit, `Destinations`, `Disclosure`, `Notifications`, `DesignKit`). The English is the key, except the long built-in Template and disclosure texts, which have symbolic keys. A new string: write the English where it is used, add the key with `en` and `vi` to its table, use the Glossary's words (GLOSSARY.md, "Wearer-facing words").

- SwiftUI literals (`Text("…")`, `Button("…")`, `.navigationTitle("…")`) read `Localizable`. A `String` that is not a literal is shown verbatim, so build what the Wearer reads with `String(localized:)`, `LocalizedStringKey`, `LocalizedStringResource` (models keep a `LocalizedStringResource` for a problem) or `Text(...)`; never `cond ? "a" : "b"` into a `Text`, a `Label` title or `.accessibilityLabel`. No sentence is joined from pieces: one key with `\(interpolations)`, a plural variation where a count appears.
- A module text in a language other than the interface's (a Note in the Note language, Templates, the disclosure) is read with an explicit `Locale`; WristKit functions take `in locale: Locale = .current` so tests pin English and Vietnamese.
- `StringCatalogTests` (NoteKitTests) parses every catalog: `en` and `vi` present and translated, the same placeholders, plural categories complete, every literal the code asks for in its table, no key nothing uses. It cannot see a literal passed through a parameter, and it is the only check that sees which table a `localized(…, table:)` call names.
- `.github/scripts/check-strings.py <DerivedData>` compares the compiler's extraction with the catalogs: it reads the `.stringsdata` files a build with `SWIFT_EMIT_LOC_STRINGS` (on) writes and fails on a key the code asks for that its catalogs do not hold, and on a catalog key nothing asks for. CI runs it after the iPhone and Watch builds. The compiler files a key under `Localizable` when the table is passed later (`Text(template:)`, `localized(…, table:)`), so such keys are matched against every table of their target or module; `BuiltInTemplates`, `Disclosure` and `InfoPlist` hold keys the code builds at run time and are exempt from the unused check.
- Dates, times, durations, numbers and money use FormatStyles, never a hand-made format. Search and Rules matching fold with `String.folded`.

## One version

This is a greenfield, pre-launch product with no users and no shipped data. Every behaviour has exactly one implementation, the current one.

- When a design changes, replace the old code and delete it in the same change. The repo only ever holds the current design.
- Change a model, a schema, a type or a function signature in place and update every caller in the same change.
- Data on simulators and test devices is disposable: reset it instead of migrating it.
- When an ADR is superseded, write the new ADR and delete the old one (git keeps history).

So: no compatibility shims, no deprecated paths, no `V2` or `Legacy` types, no feature flags that keep an old behaviour alive, no migration code. The one exception is the production CloudKit schema after App Store launch (ADR-0005), which is not yet in play.

## Hard rules

- **Secrets**: the developer key lives only in `privates/.env`, read at runtime by Eval and live tests. The Wearer's key lives only in the iPhone Keychain (this-device-only). Keys never appear in code, app bundles, git, logs, test output or chat.
- **Recording survives**: a Chunk is deleted on the Watch only after the iPhone acknowledges receipt. Losing a Recording is the worst bug this product can have; when in doubt, keep the audio.
- **Background audio**: recording stays alive through the `audio` background mode and an active audio session. `WKExtendedRuntimeSession` is off limits (App Review).
- **Watch delivery**: results reach the Watch through `transferUserInfo` plus a local notification. `sendMessage` is reserved for nothing in v1.
- **Models and prices** come from the single model configuration. OpenAI transcription uses `gpt-transcribe`; deprecated models (`whisper-1`, `gpt-4o-*-transcribe*`) are off limits.
- **Logs** carry IDs, durations and usage only. Transcript, audio and Note content stay out of logs.
- **SwiftData** models stay CloudKit-compatible: no unique constraints; relationships optional with inverses (ADR-0005).
- **Prompts are tuned on Eval dev only; golden is for decisions.** Never read a golden fixture, never edit a prompt, schema or Engine from a golden result, and run golden only for a decision between Engines, models or prompt versions (ADR-0008). Code and tests never name a golden fixture.
- **Seams**: a new Engine or Destination is a new adapter behind its protocol. Capture, storage and Rules stay unaware of which one is running (ADR-0004).

## How to work a ticket

1. Assign the ticket to `canhta` (`gh issue edit <N> --add-assignee canhta`) when you start it. Read the ticket, the spec sections it names, the glossary and the relevant ADRs. Restate its acceptance criteria as the checklist you will verify against.
2. Look up every API you will call (Apple frameworks via context7 or developer.apple.com; OpenAI via `docs/research/openai-audio-models.md` or its docs). Write against documented signatures only.
3. Build test-first through the ticket's seam (`/tdd`): the iPhone pipeline, the Engine contract via Eval, or Watch capture with a scripted audio source and in-memory transport. Tests assert observable outcomes: the stored Note, its status, what a Destination received.
4. Keep the change to the ticket's scope. Unrelated improvements become a new issue labelled `needs-triage`.
5. A change to a screen passes the `ux-reviewer` agent (`.claude/agents/ux-reviewer.md`) with PASS before it merges.
6. Finish only when every acceptance criterion is checked with evidence, `swift test` (WristKit and Eval) is green, both apps build, and `swift format` is clean.
7. Push straight to `main`, no PRs: merge `origin/main`, re-run step 6, `git push origin HEAD:main`, and confirm CI on `main` is green. The commit that finishes a ticket says `Closes #N`. Post the report as a comment on the ticket: what changed, how each criterion was verified (commands and results), what was not verified and why, open issues.

## Mistakes to catch in yourself

- **Done means verified.** Claim a criterion only after running the command that proves it, and quote the result. "Should work" is not done.
- **Fix the code, keep the test.** When a test fails, change the implementation. Edit a test only when the test itself is wrong, and say so in the ticket report.
- **Test at the seam.** Fakes stand in for Engines, Destinations, audio sources and transports. Internal types stay unmocked.
- **Finish what you start.** Each committed function is complete and reachable. Placeholders, `fatalError("TODO")`, stubbed returns and commented-out code stay out of commits; an unfinished part becomes a follow-up issue.
- **Build only what the ticket needs.** Add an abstraction when a second real caller exists, not before.
- **Safe Swift.** Strict concurrency stays on. Fix data races with actors, `Sendable` types or isolation, not `@unchecked Sendable` or `nonisolated(unsafe)`. Production code handles optionals and errors explicitly, with no force unwraps or `try!`.
- **Glossary words in code.** Types, functions, tests and issues use glossary terms: `Note` not `Memo`, `Wearer` not `User`, `Chunk` and `Segment` not `Part`.
- **Simulator limits.** The simulator cannot run `transferFile`, `transferUserInfo`, wrist-down recording or Apple Intelligence reliably. Never report those as verified from a simulator.

## Device-only work

Work that needs a physical Watch SE 3, the iPhone 14 Pro Max, or an Apple Intelligence iPhone (15 Pro or newer) gets the `ready-for-human` label. The agent writes the exact steps, expected results and what to report back; the human runs them and posts the results on the issue.

## Agent skills

### Issue tracker

GitHub Issues on `canhta/WristNote`, via the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

Default five roles: `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: `GLOSSARY.md` and `docs/adr/` at the root. See `docs/agents/domain.md`.
