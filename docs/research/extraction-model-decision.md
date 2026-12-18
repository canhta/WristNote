# Extraction model decision on the golden set (#20)

Date: 2026-12-16. Records: `Eval/Results/golden-compare-20261216T052458Z.json` and `.md` (the decision), with the two earlier runs listed under "Runs" below.

## Question

Which extraction model should the app use, and does the cheapest one meet Commitment recall ≥ 90% and unsupported Items (hallucination) ≤ 3%? Only models the app can call (OpenAI) were compared: `gpt-6-luna` and `gpt-5.6-luna`. `gpt-5.4-mini` and `gpt-6.2-sol` were not run and wait for OpenAI credit (#91).

## Setup

- Golden set (ADR-0008): 26 fixtures with reviewed gold Notes. By kind: 14 memos, 11 meetings, 1 lecture. By language: 21 English, 2 Vietnamese, 3 mixed.
- `eval compare current extraction-model=gpt-5.6-luna,reasoning-effort=none --set golden --transcription reference --runs 3`, with an independent judge chosen by `--judge-model` (the record names it).
  - A, `current`: the app's configuration, `gpt-6-luna` with reasoning effort none and prompt `note-extraction.v3`.
  - B: the same with `gpt-5.6-luna`.
- Transcript: each fixture's reviewed human reference transcript (`--transcription reference`, ADR-0008). Transcription is not measured. WER and SyER read 0 by construction, and the costs leave out transcription.
- Judge: an independent model that is neither compared model (ADR-0009); it is no longer configured, and a comparison across extraction models now needs another judge. In this run, on the held-out split, it scored 99.6% accuracy and kappa 0.991, with no language under 98.3%.
- Dollar figures are list-price estimates from `ModelConfiguration`.

## Result

Paired bootstrap over fixtures (2,000 resamples), B − A:

| Metric | A gpt-6-luna | B gpt-5.6-luna | B − A [95% CI] | Verdict |
|---|---|---|---|---|
| Critical errors per Recording hour | 13.5 | 15.8 | +2.3 [−3.7, +7.6] | no detectable difference |
| Item F1 | 30.8% | 32.9% | +2.1% [−4.2%, +9.3%] | no detectable difference |
| Commitment recall | 66.7% | 80.0% | +13.3% [−2.2%, +29.0%] | no detectable difference |
| Unsupported Items (hallucination) | 5.1% | 9.6% | +4.6% [+2.4%, +6.7%] | **A better** |
| Extraction cost per Recording hour (list-price estimate) | $0.0050 | $0.0112 | | |

Transcription with `gpt-transcribe` ($0.0045 per audio minute, $0.27 per hour) is the same for both models and is not in the extraction cost.

By kind (means over 3 runs):

| Kind (fixtures) | Commitment recall A / B | Unsupported Items A / B | Item F1 A / B |
|---|---|---|---|
| Memo (14) | 66.7% / 80.0% | 3.6% / 7.4% | 45.0% / 48.3% |
| Meeting (11) | 100% / 100% | 5.7% / 9.9% | 18.8% / 23.4% |
| Lecture (1) | 100% / 100% | 7.3% / 17.9% | 55.8% / 44.7% |

## Decision

- **The extraction model stays `gpt-6-luna`, with reasoning effort none.** On golden it has fewer unsupported Items than `gpt-5.6-luna`, and the paired interval excludes zero. It is no worse on any other headline metric, and it costs less than half as much. `ModelConfiguration` is unchanged, because the winner is the current configuration.
- **Neither model meets the targets.** Commitment recall is 66.7% [50.9%, 82.1%] (target 90%) and unsupported Items 5.1% [3.1%, 7.2%] (target 3%). The evidence is filed as #92. Any fix is tuned on dev only, never from these numbers (ADR-0008).
- The memo and long (meeting and lecture) routes use the same model. Neither kind showed a reason to split them.

## Not answered here

#91 tracks what needs live transcription and OpenAI credit:

- keywords on vs off;
- whether `vi` is accepted, and its effect;
- the transcription model;
- `gpt-5.4-mini`.

## Runs

Every golden run is recorded (ADR-0008):

1. `golden-compare-20261216T011525Z`: `extraction-model=gpt-6-luna` vs `extraction-model=gpt-5.6-luna`, which ran both models at their *default* reasoning effort, not the app's none (#90). It measured a configuration the app does not use, so it decides nothing. No detectable difference.
2. `golden-compare-20261216T014941Z`: the right systems, but a 5-hour usage limit of the inference plan stopped 26 of B's 78 fixture runs. Not used, because the run was incomplete.
3. `golden-compare-20261216T052458Z`: the right systems, all 156 fixture runs scored and no call failed. This run is the decision.

Every rerun was for a procedural reason (a wrong system, an incomplete run), never for a score. Run 2 favoured A on the same metric (unsupported Items, +4.9% [+1.9%, +9.0%]).
