<!-- Read CONTRIBUTING.md before opening a pull request. -->

## What changed

<!-- One or two sentences. Use the words in GLOSSARY.md. -->

Closes #

## How I verified it

<!-- Paste the commands you ran and their results. Say what you tested on a device and what you could not test. -->

- [ ] `swift test --package-path Packages/WristKit`
- [ ] `swift build --package-path Eval` and `swift test --package-path Eval` (if EngineKit or Eval changed)
- [ ] `swift format lint --strict --recursive Apps Packages Eval` prints nothing
- [ ] Both apps build (`xcodebuild`, see CONTRIBUTING.md)

## Checklist

- [ ] The old code is deleted where this replaces a design (no `V2`, shims or flags)
- [ ] No Note content, transcript, audio or key in logs, tests or fixtures
- [ ] An ADR is added or replaced if this changes an architecture decision
