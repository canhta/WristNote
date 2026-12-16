# Eval comparison: golden

2026-12-16T01:15:25Z · 26 fixtures, 26 paired, 3 runs each, paired bootstrap of 2000 resamples over fixtures

- A: `extraction-model=gpt-6-luna` (extraction gpt-6-luna, reasoning effort default, keywords on)
- B: `extraction-model=gpt-5.6-luna` (extraction gpt-5.6-luna, reasoning effort default, keywords on)

## Paired comparison

| Metric | A | B | B − A | 95% CI of B − A | Min detectable | Verdict |
|---|---|---|---|---|---|---|
| Critical errors/h | 14.0 | 16.6 | +2.5 | [-0.9, +6.9] | 5.5 | no detectable difference |
| Item F1 | 23.5% | 23.6% | +0.1% | [-4.3%, +4.2%] | 6.3% | no detectable difference |
| Commitment recall | 58.3% | 51.7% | -6.7% | [-30.6%, +16.7%] | 33.3% | no detectable difference |
| Unsupported Items | 6.2% | 6.7% | +0.5% | [-1.6%, +3.3%] | 3.4% | no detectable difference |
| WER (en) | 0.0% | 0.0% | +0.0% | [+0.0%, +0.0%] | 0.0% | no detectable difference |
| SyER (vi) | 0.0% | 0.0% | +0.0% | [+0.0%, +0.0%] | 0.0% | no detectable difference |

A winner is named only when the interval of B − A excludes zero. Min detectable is the smallest difference these 26 fixtures resolve (95% confidence, 80% power); a difference below it needs more fixtures, not more runs.

## System A on its own

| Metric | Mean | 95% CI over fixtures | Run SD | Worst run |
|---|---|---|---|---|
| Critical errors/h | 14.0 | [8.6, 22.9] | 0.7 | 14.8 |
| Item F1 | 23.5% | [16.0%, 32.7%] | 1.6% | 22.5% |
| Commitment recall | 58.3% | [38.1%, 77.8%] | 5.8% | 55.0% |
| Unsupported Items | 6.2% | [2.8%, 9.3%] | 1.4% | 7.6% |
| WER (en) | 0.0% | [0.0%, 0.0%] | 0.0% | 0.0% |
| SyER (vi) | 0.0% | [0.0%, 0.0%] | 0.0% | 0.0% |
| SyER folded (vi) | 0.0% | [0.0%, 0.0%] | 0.0% | 0.0% |

| Operations | |
|---|---|
| Cost per Recording hour | $0.00981 |
| Latency p95 per Note | 24.2 s |
| Total cost | $0.07343 |

Two systems on these 26 fixtures differ detectably only by more than: Critical errors/h 15.1, Item F1 16.8%, Commitment recall 40.3%, Unsupported Items 6.6%, WER (en) 0.0%, SyER (vi) 0.0% (95% confidence, 80% power).

## System B on its own

| Metric | Mean | 95% CI over fixtures | Run SD | Worst run |
|---|---|---|---|---|
| Critical errors/h | 16.6 | [10.6, 26.6] | 0.6 | 17.2 |
| Item F1 | 23.6% | [15.8%, 32.9%] | 2.9% | 20.7% |
| Commitment recall | 51.7% | [28.9%, 74.7%] | 7.6% | 45.0% |
| Unsupported Items | 6.7% | [4.2%, 9.0%] | 1.8% | 8.7% |
| WER (en) | 0.0% | [0.0%, 0.0%] | 0.0% | 0.0% |
| SyER (vi) | 0.0% | [0.0%, 0.0%] | 0.0% | 0.0% |
| SyER folded (vi) | 0.0% | [0.0%, 0.0%] | 0.0% | 0.0% |

| Operations | |
|---|---|
| Cost per Recording hour | $0.01804 |
| Latency p95 per Note | 27.0 s |
| Total cost | $0.13500 |

Two systems on these 26 fixtures differ detectably only by more than: Critical errors/h 17.0, Item F1 17.2%, Commitment recall 48.1%, Unsupported Items 5.0%, WER (en) 0.0%, SyER (vi) 0.0% (95% confidence, 80% power).

## Judge calibration

claude-haiku-5-5 on the judge-heldout.v1 split, 240 pairs: accuracy 99.6%, kappa 0.991; the golden gate needs 90.0% and 0.8: passed. Prompts: judge-item.v2, judge-answer.v1, judge-adherence.v2.

| Group | n | Accuracy | 95% CI | Kappa | 95% CI |
|---|---|---|---|---|---|
| all | 240 | 99.6% | [98.8%, 100.0%] | 0.991 | [0.973, 1.000] |
| task item | 200 | 100.0% | [100.0%, 100.0%] | 1.000 | [1.000, 1.000] |
| task answer | 40 | 97.5% | [92.5%, 100.0%] | 0.947 | [0.818, 1.000] |
| language en | 60 | 100.0% | [100.0%, 100.0%] | 1.000 | [1.000, 1.000] |
| language accent | 60 | 100.0% | [100.0%, 100.0%] | 1.000 | [1.000, 1.000] |
| language vi | 60 | 98.3% | [95.0%, 100.0%] | 0.965 | [0.883, 1.000] |
| language mixed | 60 | 100.0% | [100.0%, 100.0%] | 1.000 | [1.000, 1.000] |
| change paraphrase | 96 | 99.0% | [96.9%, 100.0%] | n/a | n/a |
| change owner | 24 | 100.0% | [100.0%, 100.0%] | n/a | n/a |
| change date | 24 | 100.0% | [100.0%, 100.0%] | n/a | n/a |
| change number | 24 | 100.0% | [100.0%, 100.0%] | n/a | n/a |
| change negation | 24 | 100.0% | [100.0%, 100.0%] | n/a | n/a |
| change scope | 24 | 100.0% | [100.0%, 100.0%] | n/a | n/a |
| change object | 24 | 100.0% | [100.0%, 100.0%] | n/a | n/a |

