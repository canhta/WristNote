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
