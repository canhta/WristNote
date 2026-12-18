# Eval comparison: golden

2026-12-18T16:35:46Z · 70 fixtures, 70 paired, 3 runs each, paired bootstrap of 2000 resamples over fixtures

- A: `current` (extraction gpt-6-luna, reasoning effort none, keywords on, languages en+vi)
- B: `keywords=off` (extraction gpt-6-luna, reasoning effort none, keywords off, languages en+vi)

## Paired comparison

| Metric | A | B | B − A | 95% CI of B − A | Min detectable | Verdict |
|---|---|---|---|---|---|---|
| Critical errors/h | 28.8 | 27.8 | -1.0 | [-5.3, +2.4] | 5.6 | no winner: runs lost |
| Item F1 | 39.2% | 36.6% | -2.6% | [-5.6%, +0.3%] | 4.3% | no winner: runs lost |
| Commitment recall | 59.3% | 60.5% | +1.2% | [-5.6%, +7.3%] | 9.6% | no winner: runs lost |
| Unsupported Items | 3.2% | 2.3% | -0.9% | [-2.1%, +0.5%] | 1.8% | no winner: runs lost |
| WER (en) | 22.9% | 24.5% | +1.7% | [+0.7%, +3.0%] | 1.7% | no winner: runs lost |
| SyER (vi) | 45.0% | 45.0% | +0.0% | [-1.1%, +2.1%] | 2.4% | no winner: runs lost |

**No winner is named: 87 fixture runs lost (B).**

A winner is named only when the interval of B − A excludes zero and neither system lost a fixture run. Min detectable is the smallest difference these 70 fixtures resolve (95% confidence, 80% power); a difference below it needs more fixtures, not more runs.

## System A on its own

| Metric | Mean | 95% CI over fixtures | Run SD | Worst run |
|---|---|---|---|---|
| Critical errors/h | 28.8 | [20.2, 41.6] | 2.8 | 30.8 |
| Item F1 | 39.2% | [33.2%, 45.7%] | 1.5% | 38.1% |
| Commitment recall | 59.3% | [49.8%, 68.2%] | 3.5% | 55.6% |
| Unsupported Items | 3.2% | [1.6%, 4.7%] | 0.6% | 3.9% |
| WER (en) | 22.9% | [17.6%, 27.5%] | 0.4% | 23.3% |
| SyER (vi) | 45.0% | [29.6%, 59.5%] | 0.3% | 45.3% |
| SyER folded (vi) | 44.6% | [29.6%, 58.9%] | 0.2% | 44.9% |

| Operations | |
|---|---|
| Cost per Recording hour | $0.26069 |
| Latency p95 per Note | 14.2 s |
| Total cost | $2.93421 |

Two systems on these 70 fixtures differ detectably only by more than: Critical errors/h 22.1, Item F1 12.6%, Commitment recall 18.7%, Unsupported Items 3.1%, WER (en) 10.2%, SyER (vi) 30.9% (95% confidence, 80% power).

## System B on its own

| Metric | Mean | 95% CI over fixtures | Run SD | Worst run |
|---|---|---|---|---|
| Critical errors/h | 27.8 | [20.3, 39.6] | 2.4 | 29.5 |
| Item F1 | 36.6% | [30.0%, 43.3%] | 3.8% | 34.0% |
| Commitment recall | 60.5% | [50.7%, 70.1%] | 2.6% | 58.6% |
| Unsupported Items | 2.3% | [1.1%, 3.7%] | 1.7% | 3.5% |
| WER (en) | 24.5% | [18.6%, 29.6%] | 0.4% | 24.8% |
| SyER (vi) | 45.0% | [31.4%, 60.4%] | 0.3% | 45.3% |
| SyER folded (vi) | 44.6% | [31.2%, 59.6%] | 0.3% | 44.9% |

| Operations | |
|---|---|
| Cost per Recording hour | $0.26322 |
| Latency p95 per Note | 13.6 s |
| Total cost | $1.86031 |

Two systems on these 70 fixtures differ detectably only by more than: Critical errors/h 19.8, Item F1 13.7%, Commitment recall 19.7%, Unsupported Items 2.7%, WER (en) 10.8%, SyER (vi) 31.6% (95% confidence, 80% power).

## Judge calibration

The judge is the extraction model: judge = extraction model; absolute values may be optimistic. Compare only systems on the same extraction model (the judge's bias is then the same on both sides), never extraction models.

gpt-6-luna on the judge-heldout.v1 split, 240 pairs: accuracy 98.8%, kappa 0.974; the golden gate needs 90.0% and 0.8: passed. Prompts: judge-item.v2, judge-answer.v1, judge-adherence.v2.

| Group | n | Accuracy | 95% CI | Kappa | 95% CI |
|---|---|---|---|---|---|
| all | 240 | 98.8% | [97.1%, 100.0%] | 0.974 | [0.940, 1.000] |
| task item | 200 | 98.5% | [96.5%, 100.0%] | 0.969 | [0.930, 1.000] |
| task answer | 40 | 100.0% | [100.0%, 100.0%] | 1.000 | [1.000, 1.000] |
| language en | 60 | 98.3% | [95.0%, 100.0%] | 0.966 | [0.886, 1.000] |
| language accent | 60 | 100.0% | [100.0%, 100.0%] | 1.000 | [1.000, 1.000] |
| language vi | 60 | 98.3% | [95.0%, 100.0%] | 0.966 | [0.886, 1.000] |
| language mixed | 60 | 98.3% | [95.0%, 100.0%] | 0.966 | [0.886, 1.000] |
| change paraphrase | 96 | 100.0% | [100.0%, 100.0%] | n/a | n/a |
| change owner | 24 | 100.0% | [100.0%, 100.0%] | n/a | n/a |
| change date | 24 | 100.0% | [100.0%, 100.0%] | n/a | n/a |
| change number | 24 | 100.0% | [100.0%, 100.0%] | n/a | n/a |
| change negation | 24 | 100.0% | [100.0%, 100.0%] | n/a | n/a |
| change scope | 24 | 87.5% | [70.8%, 100.0%] | n/a | n/a |
| change object | 24 | 100.0% | [100.0%, 100.0%] | n/a | n/a |

