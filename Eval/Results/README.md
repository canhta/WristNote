# Results

One JSON record and one Markdown report per run, `golden-<UTC time>.json` and `.md`, written by `eval --set golden`. This repository is public, so a golden record holds aggregates only:
- the date, Engine, models, prompt versions, whether keywords were on, and the number of runs;
- the number of fixtures per kind and language mix (`meeting/mixed: 3`);
- scores per kind of fixture and in total (mean, 95% interval, worst run and each run), the stages, the operations (latency, failures, cost) and the judge's calibration.

It holds no fixture name, transcript, Item or vocabulary, so it can be committed and cited by a decision (ADR-0008).

A dev run writes the same two files to `Eval/Results/dev/` (not committed), with more: breakdowns by language and condition, the worst fixtures with what went wrong, and a line per fixture. A report worth keeping, such as a baseline, is copied up here on purpose.

`eval gate templates` writes `gate-templates-<UTC time>.json` and `.md` here: each check of the Templates gate with its numbers (judge agreement, adherence per built-in, fixed-rule violations by name, paired comparisons against Default) and the cost. It holds no transcript, Note or Template text, so it can be committed. The commit that switches the app to the Template prompt cites it.

`baseline-dev-20261215.md` and `.json` are the baseline of the app's configuration on the dev set (#61): `gpt-6-luna` with prompt v3, 3 runs, on OpenCode Go with transcription replayed from the cassettes and `gpt-6-luna` as the judge, so its absolute values may be optimistic and it compares only systems on the same extraction model (ADR-0009). Transcription is not re-measured in it.

`eval compare --set golden` writes `golden-compare-<UTC time>.json` and `.md` here: both systems' aggregates and the paired comparison. The extraction model decision of #20 cites `golden-compare-20261216T052458Z`. It was run with `--transcription reference`, so transcription is not measured in it. The two golden-compare records before it are kept because every golden run is recorded; `docs/research/extraction-model-decision.md` says why neither is used.

The transcription measurement of #91 and the Commitment recall size check of #93 (2026-12-18, OpenAI, judge `gpt-6-luna`, 3 runs, 70 fixtures):
- `golden-20261218T155956Z`: the app as it is with live transcription (WER, SyER, entity recall, end-to-end Item F1). No run failed.
- `golden-20261218T141953Z`: the same with `--transcription reference`. The difference in Item F1 from the live run is what transcription loses. No run failed.
- `golden-compare-20261218T163546Z` (`current` vs `keywords=off`) and `golden-compare-20261218T163856Z` (`current` vs `language-hint=off`) are incomplete. The API key reached its spend limit during them (HTTP 429 `api_key_spend_limit_exceeded`), so B lost 87 of 210 fixture runs in the first, and A lost 126 and B all 210 in the second. Neither names a winner, and no decision cites them. They are kept because every golden run is recorded.

The speaker labels of #92 (2026-12-24, OpenAI, reference transcripts, 255 fixtures, 3 runs, no run failed), cited by ADR-0014: `golden-20261224T025008Z` is the app before them, `golden-20261224T035640Z` with them. They are two runs, not a paired compare, and no score differs by more than the run-to-run spread.

`apple-engine-dev-20261219.md` compares the Apple Engine with OpenAI on the dev set for #21 and #98: Apple end to end, recorded gpt-transcribe with Apple writing, and OpenAI from the cassettes, all scored by the keyword rule on the fixtures all three scored, because neither OpenAI nor a judge could be reached. `apple-dev-20261218T175545Z` and `apple-writing-replay-dev-20261218T183352Z` (`.md` and `.json`) are the two Apple runs it reads, copied up from `dev/`.
