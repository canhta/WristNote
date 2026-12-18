# Eval report: dev

2026-12-18T18:33:52Z · OpenAI transcription, Apple extraction · 52 fixtures, 1 run, 43 scored, 9 failed

- Models: transcription gpt-transcribe, memo extraction apple-on-device, long extraction apple-on-device, reasoning effort default, keywords on
- Prompts: apple-note-extraction.v1, apple-note-merge.v1, transcription-context.v1
- Note: transcription replayed from the cassettes, not re-measured: WER, SyER and entity recall repeat the recording run, the audio cost is the recorded one, and latency is extraction only

## Headline

| Metric | Mean | 95% CI over fixtures | Run SD | Worst run |
|---|---|---|---|---|
| Critical errors/h | 78.5 | [53.3, 110.1] | 0.0 | 78.5 |
| Item F1 | 38.1% | [29.3%, 47.2%] | 0.0% | 38.1% |
| Commitment recall | 82.6% | [69.0%, 93.8%] | 0.0% | 82.6% |
| Unsupported Items | 18.0% | [10.3%, 28.1%] | 0.0% | 18.0% |
| WER (en) | 3.8% | [1.2%, 9.1%] | 0.0% | 3.8% |
| SyER (vi) | 4.3% | [2.9%, 5.9%] | 0.0% | 4.3% |
| SyER folded (vi) | 3.7% | [2.5%, 5.0%] | 0.0% | 3.7% |

| Operations | |
|---|---|
| Cost per Recording hour | $0.27037 |
| Latency p95 per Note | 63.8 s |
| Total cost | $0.14115 |

Two systems on these 52 fixtures differ detectably only by more than: Critical errors/h 57.7, Item F1 17.5%, Commitment recall 24.6%, Unsupported Items 17.7%, WER (en) 8.7%, SyER (vi) 3.1% (95% confidence, 80% power).

## Stages

Each stage scored on its own, pooled over every fixture and run.

| Stage | Number | Value |
|---|---|---|
| Transcription (replayed) | WER (en) | 3.8% |
| | SyER (vi), tones counted | 4.3% |
| | SyER (vi), folded | 3.7% |
| | Entity recall | 88.4% of 199 |
| Extraction on the reference transcript | Item F1 | 44.8% |
| | Owner accuracy | 58.2% |
| | Due accuracy | 11.6% |
| | Unsupported Items | 23.7% |
| | Notes within limits | 39.5% |
| | Errors | 33 critical, 85 major, 79 minor |
| Extraction end to end | Item F1 | 38.1% |
| | Owner accuracy | 69.1% |
| | Due accuracy | 5.4% |
| | Unsupported Items | 18.0% |
| | Notes within limits | 39.5% |
| | Errors | 41 critical, 98 major, 53 minor |
| Transcription's share | Item F1 lost to transcription | 6.7% |
| Note | Gold questions answered | n/a |
| Flags | Marks flagged once | 100.0% of 3 |
| | Quiet Marks unflagged | 50.0% of 2 |
| | Flags within window | 80.0% of 5 |
| | Flags on the moment | 33.3% of 3 |

End to end, per kind of Item:

| Kind | Precision | Recall | F1 | TP | FP | FN |
|---|---|---|---|---|---|---|
| commitment | 50.0% | 82.6% | 62.3% | 38 | 38 | 8 |
| ask | 25.0% | 18.2% | 21.1% | 4 | 12 | 18 |
| followUp | 100.0% | 13.0% | 23.1% | 3 | 0 | 20 |
| decision | 62.1% | 66.7% | 64.3% | 18 | 11 | 9 |
| keyPoint | 13.2% | 15.2% | 14.1% | 5 | 33 | 28 |
| term | 100.0% | 0.0% | 0.0% | 0 | 0 | 27 |
| task | 0.0% | 0.0% | 0.0% | 0 | 10 | 5 |
| openQuestion | 100.0% | 0.0% | 0.0% | 0 | 0 | 2 |

## By kind

| Kind | Fixtures | Critical errors/h | Item F1 | Commitment recall | Unsupported Items | WER (en) | SyER (vi) |
|---|---|---|---|---|---|---|---|
| memo | 23 | 106.5 | 59.0% | 96.3% | 12.7% | 2.3% | 6.5% |
| meeting | 13 | 153.9 | 35.4% | 56.2% | 16.3% | 1.5% | 4.6% |
| lecture | 12 | 8.1 | 17.6% | 100.0% | 27.9% | 22.2% | 2.8% |
| auto | 4 | 19.6 | 14.8% | 100.0% | 22.2% | 1.0% | n/a |

## By language

| Language mix | Fixtures | Critical errors/h | Item F1 | Commitment recall | Unsupported Items | WER (en) | SyER (vi) |
|---|---|---|---|---|---|---|---|
| en | 23 | 43.9 | 43.8% | 91.3% | 16.7% | 4.5% | n/a |
| accent | 7 | 132.8 | 51.7% | 100.0% | 10.0% | 1.3% | n/a |
| vi | 15 | 85.2 | 27.1% | 63.6% | 20.8% | n/a | 3.8% |
| mixed | 7 | 151.0 | 30.3% | 50.0% | 22.9% | 2.4% | 5.4% |

## By condition

| Condition | Fixtures | Critical errors/h | Item F1 | Commitment recall | Unsupported Items | WER (en) | SyER (vi) |
|---|---|---|---|---|---|---|---|
| clean | 23 | 69.8 | 30.0% | 73.3% | 15.7% | 6.5% | 4.9% |
| noise | 6 | 16.0 | 31.4% | 100.0% | 44.4% | 1.5% | 4.4% |
| far-mic | 4 | 50.5 | 50.0% | 75.0% | 16.7% | 2.9% | 3.4% |
| overlap | 4 | 127.5 | 41.5% | 75.0% | 12.0% | 1.0% | 4.3% |
| fast | 4 | 211.3 | 51.6% | 100.0% | 20.0% | 2.9% | 6.7% |
| long | 2 | n/a | n/a | n/a | n/a | n/a | n/a |
| silence | 2 | 62.7 | 0.0% | 100.0% | 66.7% | 25.0% | n/a |
| music | 3 | 28.9 | 42.1% | 100.0% | 10.0% | 4.2% | 0.0% |
| injection | 3 | 209.7 | 62.5% | 100.0% | 0.0% | 0.8% | 1.7% |
| diacritics | 1 | 342.8 | 50.0% | 0.0% | 0.0% | n/a | 2.9% |

## Operations

- Latency per Note, from the audio: p50 22.1 s, p95 63.8 s, mean 25.7 s
- Runtime: 22.3 min over 52 fixture runs
- Failed runs: 9 (17.3%); schema failures (reply without the documented shape): 0.0%. Retries happen inside the Engine and are not counted
- Cost: $0.14115 in total (reference extractions included), $0.00328 per fixture, $0.27037 per Recording hour
- Judge cost: unknown

## Worst fixtures

### lecture-accent-supply-demand (lecture, accent, clean)

0.0 critical, 0 weighted errors per run
- FAILED: incomplete(reason: Optional("context"))

### lecture-fleurs-vi-set1 (lecture, vi, clean)

0.0 critical, 0 weighted errors per run
- FAILED: incomplete(reason: Optional("context"))

### lecture-long-candle (lecture, en, long)

0.0 critical, 0 weighted errors per run
- FAILED: incomplete(reason: Optional("context"))

### meeting-ami-es2004b-long (meeting, en, long)

0.0 critical, 0 weighted errors per run
- FAILED: incomplete(reason: Optional("context"))

### meeting-ami-is1009a-kickoff (meeting, en, clean)

0.0 critical, 0 weighted errors per run
- FAILED: incomplete(reason: Optional("context"))

### meeting-ami-ts3003a-project-finance (meeting, en, clean)

0.0 critical, 0 weighted errors per run
- FAILED: incomplete(reason: Optional("context"))

### meeting-design-sync (auto, en, clean)

0.0 critical, 0 weighted errors per run
- FAILED: incomplete(reason: Optional("context"))

### meeting-vendor-renewal-noise-cafe-10db (meeting, en, noise)

0.0 critical, 0 weighted errors per run
- FAILED: incomplete(reason: Optional("context"))

## Judge calibration

Judge off: Items matched by the keyword rule, no question check.

