# Apple Engine against OpenAI on the dev set (#21, #98)

Dev set only. Golden was neither run nor read. One run per system, at commit 137b691, on a MacBook Pro (M1 Pro, macOS 27.2.1). Apple Intelligence was available with a context size of 4096 and Siri set to English (US).

## How it was measured

No judge model could be reached: the OpenAI balance was used up (`quotaExceeded`) and the OpenCode Go subscription had ended (403). So every system below is scored with the keyword rule (`--no-judge`) and has no question check. Keyword scores are not comparable with judged scores such as `baseline-dev-20261215`. They are comparable with each other.

| System | Transcription | Writing | Source |
|---|---|---|---|
| OpenAI (recorded) | gpt-transcribe | gpt-6-luna, prompt v3 | The dev cassettes (`Eval/Cassettes/dev`) scored again with the keyword rule: recorded responses, not a new run. |
| Apple | SpeechTranscriber, on the Mac | Foundation Models, on the Mac | `eval record --transcribe-with apple --extract-with apple --no-judge` into a scratch folder; report `apple-dev-20261218T175545Z` |
| Recorded gpt-transcribe + Apple writing | gpt-transcribe, recorded in the cassettes | Foundation Models, on the Mac | `eval record --extract-with apple --transcription replay --no-judge`; report `apple-writing-replay-dev-20261218T183352Z` |

Apple transcription with OpenAI writing was not run, because it needs a live OpenAI call.

The scores are aggregated with `eval baseline` over the 42 fixtures that all three systems scored. The paired intervals are a 95% bootstrap over those fixtures (10,000 resamples, mean of per-fixture differences).

## Aggregate over the 42 fixtures all three scored

| Metric | OpenAI (recorded) | Apple | gpt-transcribe + Apple writing |
|---|---|---|---|
| Item F1 | 64.9% | 29.6% | 37.6% |
| Item F1 on the reference transcript | 72.6% | 44.4% | 44.4% |
| Commitment recall | 90.9% | 59.1% | 81.8% |
| Unsupported Items | 2.1% | 23.6% | 18.5% |
| Critical errors/h | 42.7 | 97.0 | 75.6 |
| Owner accuracy | 74.4% | 63.5% | 68.2% |
| Due accuracy | 69.7% | 7.3% | 5.6% |
| Notes within limits | 52.4% | 40.5% | 40.5% |
| WER (en) | 3.9% | 15.2% | 3.9% |
| SyER (vi) | 4.3% | 32.6% | 4.3% |
| Entity recall | 88.3% | 56.1% | 88.3% |

## Where Apple loses: paired differences

| Difference | Mean | 95% interval | Fixtures |
|---|---|---|---|
| Item F1, Apple − OpenAI | −40.3 pt | [−50.0, −31.0] | 42 |
| Item F1, gpt-transcribe + Apple writing − OpenAI (writing alone) | −31.4 pt | [−41.5, −21.6] | 42 |
| Item F1, Apple − gpt-transcribe + Apple writing (transcription alone) | −8.8 pt | [−13.6, −4.4] | 42 |
| Item F1 on the reference transcript, Apple writing − OpenAI writing | −34.6 pt | [−44.3, −25.1] | 42 |
| WER (en), SpeechTranscriber − gpt-transcribe | +13.7 pt | [+4.2, +26.3] | 22 |
| SyER (vi), SpeechTranscriber − gpt-transcribe | +26.6 pt | [+17.0, +37.2] | 20 |
| Entity recall, SpeechTranscriber − gpt-transcribe | −26.9 pt | [−35.7, −18.3] | 42 |

All seven intervals exclude zero. Writing accounts for most of the loss: about 31 of the 40 points of Item F1. Transcription accounts for about 9 points, and costs most in Vietnamese, where SpeechTranscriber's syllable error rate is 33% against 4%.

## By language and kind (mean of per-fixture Item F1)

| Group | Fixtures | OpenAI | OpenAI on ref | Apple | Apple on ref | gpt-transcribe + Apple writing |
|---|---|---|---|---|---|---|
| en | 16 | 0.76 | 0.78 | 0.37 | 0.37 | 0.41 |
| accent | 6 | 0.82 | 0.76 | 0.43 | 0.46 | 0.52 |
| vi | 13 | 0.54 | 0.67 | 0.17 | 0.38 | 0.25 |
| mixed vi/en | 7 | 0.61 | 0.86 | 0.09 | 0.52 | 0.31 |
| memo | 21 | 0.91 | 0.95 | 0.40 | 0.54 | 0.49 |
| meeting | 9 | 0.50 | 0.63 | 0.19 | 0.43 | 0.37 |
| lecture | 9 | 0.29 | 0.46 | 0.12 | 0.16 | 0.13 |
| auto | 3 | 0.67 | 0.70 | 0.09 | 0.23 | 0.14 |

## Failures

Apple writing produced no Note for 7 of 52 fixtures in the Apple run and 9 of 52 in the replay run:

- `incomplete(context)` on the long lectures and meetings and on one memo (#101).
- A refusal on one or two meetings.

OpenAI's cassettes have no failures. The fixtures that failed are left out of the aggregates above, so the aggregates flatter Apple.

## Not measured, for a follow-up once OpenAI credit is back

- Judged scores, and the question check.
- Live gpt-transcribe rather than the recorded run.
- Apple transcription with OpenAI writing.
