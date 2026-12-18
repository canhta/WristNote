# Eval comparison: golden

2026-12-18T16:38:56Z · 70 fixtures, 70 paired, 3 runs each, paired bootstrap of 2000 resamples over fixtures

- A: `current` (extraction gpt-6-luna, reasoning effort none, keywords on, languages en+vi)
- B: `language-hint=off` (extraction gpt-6-luna, reasoning effort none, keywords on, languages none)

## Paired comparison

| Metric | A | B | B − A | 95% CI of B − A | Min detectable | Verdict |
|---|---|---|---|---|---|---|

**No winner is named: 126 fixture runs lost (A), 210 fixture runs lost (B).**

A winner is named only when the interval of B − A excludes zero and neither system lost a fixture run. Min detectable is the smallest difference these 70 fixtures resolve (95% confidence, 80% power); a difference below it needs more fixtures, not more runs.

## System A on its own

| Metric | Mean | 95% CI over fixtures | Run SD | Worst run |
|---|---|---|---|---|
| Critical errors/h | 17.6 | [12.3, 25.5] | 13.3 | 27.0 |
| Item F1 | 33.6% | [26.9%, 41.0%] | 9.7% | 26.7% |
| Commitment recall | 60.8% | [52.3%, 84.0%] | 1.1% | 60.0% |
| Unsupported Items | 5.3% | [2.5%, 9.0%] | 3.5% | 7.8% |
| WER (en) | 25.2% | [20.3%, 30.1%] | 3.6% | 27.7% |
| SyER (vi) | 46.4% | [28.7%, 58.6%] | 1.6% | 47.5% |
| SyER folded (vi) | 46.0% | [28.7%, 58.1%] | 1.6% | 47.1% |

| Operations | |
|---|---|
| Cost per Recording hour | $0.26589 |
| Latency p95 per Note | 12.6 s |
| Total cost | $1.58559 |

Two systems on these 70 fixtures differ detectably only by more than: Critical errors/h 13.4, Item F1 14.5%, Commitment recall 32.8%, Unsupported Items 6.6%, WER (en) 10.3%, SyER (vi) 31.5% (95% confidence, 80% power).

## System B on its own

| Metric | Mean | 95% CI over fixtures | Run SD | Worst run |
|---|---|---|---|---|

| Operations | |
|---|---|
| Cost per Recording hour | unknown |
| Latency p95 per Note | 0.5 s |
| Total cost | $0.00000 |

## Judge calibration

The judge is the extraction model: judge = extraction model; absolute values may be optimistic. Compare only systems on the same extraction model (the judge's bias is then the same on both sides), never extraction models.

gpt-6-luna on the judge-heldout.v1 split, 240 pairs: accuracy 97.9%, kappa 0.957; the golden gate needs 90.0% and 0.8: passed. Prompts: judge-item.v2, judge-answer.v1, judge-adherence.v2.

| Group | n | Accuracy | 95% CI | Kappa | 95% CI |
|---|---|---|---|---|---|
| all | 240 | 97.9% | [95.8%, 99.6%] | 0.957 | [0.914, 0.991] |
| task item | 200 | 97.5% | [95.5%, 99.5%] | 0.948 | [0.900, 0.990] |
| task answer | 40 | 100.0% | [100.0%, 100.0%] | 1.000 | [1.000, 1.000] |
| language en | 60 | 96.7% | [91.7%, 100.0%] | 0.932 | [0.824, 1.000] |
| language accent | 60 | 98.3% | [95.0%, 100.0%] | 0.966 | [0.867, 1.000] |
| language vi | 60 | 98.3% | [95.0%, 100.0%] | 0.966 | [0.886, 1.000] |
| language mixed | 60 | 98.3% | [95.0%, 100.0%] | 0.966 | [0.886, 1.000] |
| change paraphrase | 96 | 100.0% | [100.0%, 100.0%] | n/a | n/a |
| change owner | 24 | 91.7% | [79.2%, 100.0%] | n/a | n/a |
| change date | 24 | 100.0% | [100.0%, 100.0%] | n/a | n/a |
| change number | 24 | 100.0% | [100.0%, 100.0%] | n/a | n/a |
| change negation | 24 | 100.0% | [100.0%, 100.0%] | n/a | n/a |
| change scope | 24 | 87.5% | [70.8%, 100.0%] | n/a | n/a |
| change object | 24 | 100.0% | [100.0%, 100.0%] | n/a | n/a |

