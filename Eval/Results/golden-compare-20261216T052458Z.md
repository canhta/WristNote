# Eval comparison: golden

2026-12-16T05:24:58Z · 26 fixtures, 26 paired, 3 runs each, paired bootstrap of 2000 resamples over fixtures

- A: `current` (extraction gpt-6-luna, reasoning effort none, keywords on)
- B: `extraction-model=gpt-5.6-luna,reasoning-effort=none` (extraction gpt-5.6-luna, reasoning effort none, keywords on)

## Paired comparison

| Metric | A | B | B − A | 95% CI of B − A | Min detectable | Verdict |
|---|---|---|---|---|---|---|
| Critical errors/h | 13.5 | 15.8 | +2.3 | [-3.7, +7.6] | 7.8 | no detectable difference |
| Item F1 | 30.8% | 32.9% | +2.1% | [-4.2%, +9.3%] | 9.6% | no detectable difference |
| Commitment recall | 66.7% | 80.0% | +13.3% | [-2.2%, +29.0%] | 22.8% | no detectable difference |
| Unsupported Items | 5.1% | 9.6% | +4.6% | [+2.4%, +6.7%] | 3.0% | **A better** |
| WER (en) | 0.0% | 0.0% | +0.0% | [+0.0%, +0.0%] | 0.0% | no detectable difference |
| SyER (vi) | 0.0% | 0.0% | +0.0% | [+0.0%, +0.0%] | 0.0% | no detectable difference |

A winner is named only when the interval of B − A excludes zero. Min detectable is the smallest difference these 26 fixtures resolve (95% confidence, 80% power); a difference below it needs more fixtures, not more runs.

## System A on its own

| Metric | Mean | 95% CI over fixtures | Run SD | Worst run |
|---|---|---|---|---|
| Critical errors/h | 13.5 | [8.7, 22.1] | 1.4 | 14.8 |
| Item F1 | 30.8% | [22.4%, 39.9%] | 2.6% | 28.2% |
| Commitment recall | 66.7% | [50.9%, 82.1%] | 5.8% | 60.0% |
| Unsupported Items | 5.1% | [3.1%, 7.2%] | 1.1% | 6.2% |
| WER (en) | 0.0% | [0.0%, 0.0%] | 0.0% | 0.0% |
| SyER (vi) | 0.0% | [0.0%, 0.0%] | 0.0% | 0.0% |
| SyER folded (vi) | 0.0% | [0.0%, 0.0%] | 0.0% | 0.0% |

| Operations | |
|---|---|
| Cost per Recording hour | $0.00504 |
| Latency p95 per Note | 10.0 s |
| Total cost | $0.03772 |

Two systems on these 26 fixtures differ detectably only by more than: Critical errors/h 14.1, Item F1 17.6%, Commitment recall 32.4%, Unsupported Items 4.1%, WER (en) 0.0%, SyER (vi) 0.0% (95% confidence, 80% power).

## System B on its own

| Metric | Mean | 95% CI over fixtures | Run SD | Worst run |
|---|---|---|---|---|
| Critical errors/h | 15.8 | [10.0, 25.0] | 1.6 | 17.2 |
| Item F1 | 32.9% | [24.2%, 44.0%] | 3.4% | 29.1% |
| Commitment recall | 80.0% | [60.0%, 95.7%] | 5.0% | 75.0% |
| Unsupported Items | 9.6% | [6.7%, 12.6%] | 2.2% | 11.4% |
| WER (en) | 0.0% | [0.0%, 0.0%] | 0.0% | 0.0% |
| SyER (vi) | 0.0% | [0.0%, 0.0%] | 0.0% | 0.0% |
| SyER folded (vi) | 0.0% | [0.0%, 0.0%] | 0.0% | 0.0% |

| Operations | |
|---|---|
| Cost per Recording hour | $0.01119 |
| Latency p95 per Note | 11.4 s |
| Total cost | $0.08374 |

Two systems on these 26 fixtures differ detectably only by more than: Critical errors/h 15.7, Item F1 20.1%, Commitment recall 36.6%, Unsupported Items 5.9%, WER (en) 0.0%, SyER (vi) 0.0% (95% confidence, 80% power).

## Judge calibration

claude-haiku-5-5 on the judge-heldout.v1 split, 240 pairs: accuracy 98.8%, kappa 0.974; the golden gate needs 90.0% and 0.8: passed. Prompts: judge-item.v2, judge-answer.v1, judge-adherence.v2.

| Group | n | Accuracy | 95% CI | Kappa | 95% CI |
|---|---|---|---|---|---|
| all | 240 | 98.8% | [97.1%, 100.0%] | 0.974 | [0.940, 1.000] |
| task item | 200 | 99.0% | [97.5%, 100.0%] | 0.979 | [0.947, 1.000] |
| task answer | 40 | 97.5% | [92.5%, 100.0%] | 0.947 | [0.818, 1.000] |
| language en | 60 | 100.0% | [100.0%, 100.0%] | 1.000 | [1.000, 1.000] |
| language accent | 60 | 98.3% | [95.0%, 100.0%] | 0.965 | [0.883, 1.000] |
| language vi | 60 | 96.7% | [91.7%, 100.0%] | 0.930 | [0.816, 1.000] |
| language mixed | 60 | 100.0% | [100.0%, 100.0%] | 1.000 | [1.000, 1.000] |
| change paraphrase | 96 | 96.9% | [92.7%, 100.0%] | n/a | n/a |
| change owner | 24 | 100.0% | [100.0%, 100.0%] | n/a | n/a |
| change date | 24 | 100.0% | [100.0%, 100.0%] | n/a | n/a |
| change number | 24 | 100.0% | [100.0%, 100.0%] | n/a | n/a |
| change negation | 24 | 100.0% | [100.0%, 100.0%] | n/a | n/a |
| change scope | 24 | 100.0% | [100.0%, 100.0%] | n/a | n/a |
| change object | 24 | 100.0% | [100.0%, 100.0%] | n/a | n/a |

