# Eval comparison: golden

2026-12-16T01:49:41Z · 26 fixtures, 26 paired, 3 runs each, paired bootstrap of 2000 resamples over fixtures

- A: `current` (extraction gpt-6-luna, reasoning effort none, keywords on)
- B: `extraction-model=gpt-5.6-luna,reasoning-effort=none` (extraction gpt-5.6-luna, reasoning effort none, keywords on)

## Paired comparison

| Metric | A | B | B − A | 95% CI of B − A | Min detectable | Verdict |
|---|---|---|---|---|---|---|
| Critical errors/h | 14.6 | 19.8 | +5.3 | [+0.6, +12.8] | 8.5 | **A better** |
| Item F1 | 32.0% | 30.0% | -2.0% | [-8.7%, +3.9%] | 9.1% | no detectable difference |
| Commitment recall | 66.7% | 60.0% | -6.7% | [-27.3%, +6.5%] | 23.5% | no detectable difference |
| Unsupported Items | 6.3% | 11.2% | +4.9% | [+1.9%, +9.0%] | 5.1% | **A better** |
| WER (en) | 0.0% | 0.0% | +0.0% | [+0.0%, +0.0%] | 0.0% | no detectable difference |
| SyER (vi) | 0.0% | 0.0% | +0.0% | [+0.0%, +0.0%] | 0.0% | no detectable difference |

A winner is named only when the interval of B − A excludes zero. Min detectable is the smallest difference these 26 fixtures resolve (95% confidence, 80% power); a difference below it needs more fixtures, not more runs.

## System A on its own

| Metric | Mean | 95% CI over fixtures | Run SD | Worst run |
|---|---|---|---|---|
| Critical errors/h | 14.6 | [9.7, 22.7] | 0.2 | 14.8 |
| Item F1 | 32.0% | [23.7%, 42.2%] | 1.2% | 30.8% |
| Commitment recall | 66.7% | [49.1%, 84.8%] | 2.9% | 65.0% |
| Unsupported Items | 6.3% | [4.1%, 8.2%] | 0.5% | 6.9% |
| WER (en) | 0.0% | [0.0%, 0.0%] | 0.0% | 0.0% |
| SyER (vi) | 0.0% | [0.0%, 0.0%] | 0.0% | 0.0% |
| SyER folded (vi) | 0.0% | [0.0%, 0.0%] | 0.0% | 0.0% |

| Operations | |
|---|---|
| Cost per Recording hour | $0.00494 |
| Latency p95 per Note | 10.3 s |
| Total cost | $0.03697 |

Two systems on these 26 fixtures differ detectably only by more than: Critical errors/h 13.6, Item F1 18.6%, Commitment recall 36.5%, Unsupported Items 4.2%, WER (en) 0.0%, SyER (vi) 0.0% (95% confidence, 80% power).

## System B on its own

| Metric | Mean | 95% CI over fixtures | Run SD | Worst run |
|---|---|---|---|---|
| Critical errors/h | 19.8 | [12.3, 32.4] | 0.9 | 20.4 |
| Item F1 | 30.0% | [22.1%, 40.3%] | 0.2% | 29.9% |
| Commitment recall | 60.0% | [41.7%, 75.0%] | 0.0% | 60.0% |
| Unsupported Items | 11.2% | [7.5%, 15.4%] | 1.2% | 12.1% |
| WER (en) | 0.0% | [0.0%, 0.0%] | 0.0% | 0.0% |
| SyER (vi) | 0.0% | [0.0%, 0.0%] | 0.0% | 0.0% |
| SyER folded (vi) | 0.0% | [0.0%, 0.0%] | 0.0% | 0.0% |

| Operations | |
|---|---|
| Cost per Recording hour | $0.01237 |
| Latency p95 per Note | 12.6 s |
| Total cost | $0.06170 |

Two systems on these 26 fixtures differ detectably only by more than: Critical errors/h 21.3, Item F1 17.9%, Commitment recall 34.0%, Unsupported Items 7.9%, WER (en) 0.0%, SyER (vi) 0.0% (95% confidence, 80% power).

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

