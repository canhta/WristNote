# WristNote

Watch-first personal AI note taker (watchOS 27 + iOS 27, all Swift, no backend in v1). Read `GLOSSARY.md` before naming anything, and `docs/adr/` before changing architecture. Product draft: `docs/PRD.md` (being replaced by a spec). Research with sources: `docs/research/`.

## Layout

```
project.yml              XcodeGen spec; *.xcodeproj is generated, never committed
Apps/iOS  Apps/Watch  Apps/Widgets   thin targets: screens and wiring only
Packages/WristKit        all logic, one module per seam:
  NoteKit                domain (Note, Recording, Item, Series, Rule), pure Swift
  CaptureKit             Watch recording engine, Chunk rotation
  TransferKit            Watch→iPhone Chunk transfer and reassembly
  EngineKit              Engine protocol + AppleEngine, OpenAIEngine
  DestinationKit         Destination protocol + Reminders, Share, Shortcuts
Eval/                    macOS CLI: fixtures/*.m4a + gold/*.json → recall, hallucination, cost
privates/.env            local secrets (OPENAI_API_KEY); gitignored, read only by Eval and tests
```

Logic goes in `WristKit` so it runs under `swift test` on the Mac with no simulator or device. App targets stay thin.

## Commands

- Generate project: `xcodegen generate`
- Unit tests: `swift test --package-path Packages/WristKit`
- Format: `swift format --in-place --recursive Apps Packages Eval`
- Build iOS: `xcodebuild -scheme WristNote -destination 'platform=iOS Simulator,name=WristNote iPhone' build`
- Build Watch: `xcodebuild -scheme 'WristNote Watch App' -destination 'platform=watchOS Simulator,name=WristNote Watch' build`

## Hard rules

- Never put an API key in code, in an app bundle or in git. The **Wearer**'s own key lives only in the iPhone Keychain; the developer key lives only in `privates/.env`. Never print the key.
- No `WKExtendedRuntimeSession` for recording; recording stays alive through the `audio` background mode.
- Never use `sendMessage` to return results to the Watch; use `transferUserInfo` plus a local notification.
- Never delete a **Chunk** on the Watch before the iPhone confirms receipt. Losing a **Recording** is the worst bug this product can have.
- No deprecated OpenAI models (`whisper-1`, `gpt-4o-*-transcribe*`). Model IDs and prices live in one config, never inline.
- No transcript, audio or **Note** content in logs; IDs, durations and usage only.
- SwiftData models stay CloudKit-compatible: no unique constraints, optional relationships with inverses (ADR-0005).
- New **Engines** and **Destinations** are adapters behind their protocols; never special-case one in capture, storage or **Rules** (ADR-0004).

## Device-only work

The simulator cannot run `transferFile`/`transferUserInfo`, wrist-down recording or Apple Intelligence reliably. Anything that needs a physical Watch or an Apple Intelligence iPhone gets the `ready-for-human` label; the agent writes the exact test steps and expected results, and the human runs them.

## Definition of done

Builds; logic has Swift Testing unit tests in `WristKit`; passes `/code-review`; Watch or WatchConnectivity code has run on a device; the PR ends with a short report: what changed, how it was verified, open issues. One branch and one PR per ticket. Hard-to-reverse decisions get an ADR (see `docs/agents/domain.md`).

## Agent skills

### Issue tracker

Issues and specs live in GitHub Issues on `canhta/WristNote`, managed with the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

Default five-role vocabulary: `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: `GLOSSARY.md` and `docs/adr/` at the repo root. See `docs/agents/domain.md`.
