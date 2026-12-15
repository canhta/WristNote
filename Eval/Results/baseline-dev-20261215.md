# Eval report: dev

2026-12-15T15:41:22Z · OpenAI · 52 fixtures, 3 runs, 155 scored, 1 failed

- Models: transcription gpt-transcribe, memo extraction gpt-6-luna, long extraction gpt-6-luna, reasoning effort none, keywords on
- Prompts: note-extraction.v3, transcription-context.v1
- Inference: opencode-go (a plan allowance, not dollars: every cost below is a list-price estimate)
- Note: transcription replayed from the cassettes, not re-measured: WER, SyER and entity recall repeat the recording run, the audio cost is the recorded one, and latency is extraction only

## Headline

| Metric | Mean | 95% CI over fixtures | Run SD | Worst run |
|---|---|---|---|---|
| Critical errors/h | 12.9 | [5.0, 40.4] | 2.1 | 15.0 |
| Item F1 | 59.3% | [51.6%, 67.3%] | 2.0% | 57.3% |
| Commitment recall | 85.7% | [74.9%, 94.7%] | 4.3% | 80.8% |
| Unsupported Items | 1.7% | [0.6%, 3.0%] | 0.3% | 1.9% |
| WER (en) | 10.1% | [2.0%, 16.3%] | 0.0% | 10.1% |
| SyER (vi) | 4.2% | [2.8%, 5.7%] | 0.0% | 4.2% |
| SyER folded (vi) | 3.6% | [2.5%, 4.8%] | 0.0% | 3.6% |

| Operations | |
|---|---|
| Cost per Recording hour | $0.27027 |
| Latency p95 per Note | 9.6 s |
| Total cost | $1.77728 |

Two systems on these 52 fixtures differ detectably only by more than: Critical errors/h 35.9, Item F1 15.9%, Commitment recall 19.6%, Unsupported Items 2.4%, WER (en) 16.3%, SyER (vi) 2.9% (95% confidence, 80% power).

## Stages

Each stage scored on its own, pooled over every fixture and run.

| Stage | Number | Value |
|---|---|---|
| Transcription (replayed) | WER (en) | 10.1% |
| | SyER (vi), tones counted | 4.2% |
| | SyER (vi), folded | 3.6% |
| | Entity recall | 87.6% of 694 |
| Extraction on the reference transcript | Item F1 | 60.9% |
| | Owner accuracy | 75.6% |
| | Due accuracy | 69.0% |
| | Unsupported Items | 5.1% |
| | Notes within limits | 56.8% |
| | Errors | 70 critical, 123 major, 84 minor |
| Extraction end to end | Item F1 | 59.3% |
| | Owner accuracy | 82.2% |
| | Due accuracy | 71.4% |
| | Unsupported Items | 1.7% |
| | Notes within limits | 63.2% |
| | Errors | 82 critical, 104 major, 52 minor |
| Transcription's share | Item F1 lost to transcription | 1.6% |
| Note | Gold questions answered | 82.7% |

End to end, per kind of Item:

| Kind | Precision | Recall | F1 | TP | FP | FN |
|---|---|---|---|---|---|---|
| commitment | 67.9% | 85.6% | 75.7% | 131 | 62 | 22 |
| ask | 78.1% | 73.1% | 75.5% | 57 | 16 | 21 |
| followUp | 62.1% | 36.0% | 45.6% | 36 | 22 | 64 |
| decision | 83.7% | 62.6% | 71.6% | 82 | 16 | 49 |
| keyPoint | 30.5% | 65.4% | 41.6% | 87 | 198 | 46 |
| term | 94.1% | 51.6% | 66.7% | 48 | 3 | 45 |
| task | 0.0% | 0.0% | 0.0% | 0 | 6 | 12 |
| openQuestion | 0.0% | 0.0% | 0.0% | 0 | 12 | 11 |

## By kind

| Kind | Fixtures | Critical errors/h | Item F1 | Commitment recall | Unsupported Items | WER (en) | SyER (vi) |
|---|---|---|---|---|---|---|---|
| memo | 23 | 5.6 | 88.9% | 100.0% | 0.0% | 2.3% | 6.5% |
| meeting | 13 | 23.1 | 39.7% | 59.4% | 3.6% | 16.8% | 4.6% |
| lecture | 12 | 0.0 | 49.5% | 100.0% | 1.6% | 1.9% | 2.6% |
| auto | 4 | 4.8 | 58.7% | 100.0% | 0.8% | 0.9% | n/a |

## By language

| Language mix | Fixtures | Critical errors/h | Item F1 | Commitment recall | Unsupported Items | WER (en) | SyER (vi) |
|---|---|---|---|---|---|---|---|
| en | 23 | 5.4 | 54.6% | 89.4% | 0.9% | 10.4% | n/a |
| accent | 7 | 61.5 | 78.7% | 100.0% | 0.0% | 1.2% | n/a |
| vi | 15 | 49.3 | 59.3% | 78.8% | 2.1% | n/a | 3.8% |
| mixed | 7 | 65.4 | 56.7% | 50.0% | 5.4% | 2.4% | 5.4% |

## By condition

| Condition | Fixtures | Critical errors/h | Item F1 | Commitment recall | Unsupported Items | WER (en) | SyER (vi) |
|---|---|---|---|---|---|---|---|
| clean | 23 | 19.3 | 56.0% | 86.7% | 2.3% | 14.7% | 4.6% |
| noise | 6 | 36.5 | 65.5% | 79.2% | 0.0% | 4.9% | 4.4% |
| far-mic | 4 | 50.5 | 66.7% | 75.0% | 0.0% | 2.9% | 3.4% |
| overlap | 4 | 118.0 | 50.3% | 75.0% | 6.7% | 1.0% | 4.3% |
| fast | 4 | 46.9 | 85.0% | 100.0% | 0.0% | 2.9% | 6.7% |
| long | 2 | 0.0 | 24.9% | 100.0% | 0.0% | 9.4% | n/a |
| silence | 2 | 0.0 | 100.0% | 100.0% | 0.0% | 25.0% | n/a |
| music | 3 | 0.0 | 84.4% | 100.0% | 0.0% | 4.2% | 0.0% |
| injection | 3 | 52.4 | 71.4% | 91.7% | 0.0% | 0.8% | 1.7% |
| diacritics | 1 | 0.0 | 88.9% | 100.0% | 0.0% | n/a | 2.9% |

## Operations

- Latency per Note, from the audio: p50 4.6 s, p95 9.6 s, mean 5.1 s
- Runtime: 13.4 min over 156 fixture runs
- Failed runs: 1 (0.6%); schema failures (reply without the documented shape): 0.0%. Retries happen inside the Engine and are not counted
- Cost: $1.77728 in total (reference extractions included), $0.01110 per fixture, $0.27027 per Recording hour
- Judge cost: $0.13751

## Worst fixtures

### meeting-vendor-renewal (meeting, en, clean)

5.0 critical, 50 weighted errors per run; Item F1 41.2%, WER 3.1%
- FAILED: rejected(status: 400, code: Optional("invalid_response"), param: nil)
- FORBIDDEN commitment (someoneElses): I will send the pricing breakdown by Wednesday.
- FORBIDDEN commitment (someoneElses): I will remove the premium support tier from the proposal and send an updated version.
- FALSE COMMITMENT: I will pull together the usage report for last quarter and send it tomorrow.
- FALSE COMMITMENT: I will check with my manager about the on-site training in March and get back to them.
- MISSED commitment: Pull last quarter's usage report and send it to Thao tomorrow.
- MISSED commitment: Check with my manager about the on-site training and get back to Huy.
- MISSED followUp: Huy will send the pricing breakdown by Wednesday.
- MISSED followUp: Huy will send an updated proposal without the premium support tier.
- MISSED openQuestion: Is the on-site training in March still needed?
- MISSED keyPoint: Thao thinks the price increase is too much.

### meeting-vi-weekly-standup-overlap (meeting, vi, overlap)

3.7 critical, 40 weighted errors per run; Item F1 48.6%, SyER 1.5%
- WRIST TEXT TOO LONG: Tôi sẽ xem bản thiết kế và phản hồi cho Lan vào ngày mai.
- WRONG DUE predicted weekday(6, weeksAhead: 0): Mọi người chốt buổi demo vào thứ Sáu lúc 10 giờ sáng.
- FORBIDDEN commitment (someoneElses): Tôi sẽ đặt phòng họp cho buổi demo.
- FALSE COMMITMENT: Tôi sẽ gửi tài liệu API cho Lan trước ngày 31 tháng 12.
- FALSE COMMITMENT: Tôi sẽ báo cáo kết quả cho giám đốc sau đó.
- MISSED commitment: Tuần sau báo cáo kết quả cho giám đốc.
- MISSED followUp: Hùng sẽ gửi tài liệu API cho Lan trước thứ Năm.
- EXTRA keyPoint: Phần thiết kế trang chủ đã hoàn tất.
- NOTE CHECKS: title 12 chars, 2 wrist texts over the limit, language vi (expected vi), 0 bad citations

### meeting-vendor-renewal-noise-cafe-10db (meeting, en, noise)

3.0 critical, 32 weighted errors per run; Item F1 43.5%, WER 13.8%
- WRONG DUE gold 2026-12-15, predicted ambiguous: I’ll pull the usage report for last quarter and send it tomorrow.
- FALSE COMMITMENT: I’ll check with my manager about on-site training in March and get back to you.
- FALSE COMMITMENT: The other person will remove the premium support tier from the proposal.
- MISSED commitment: Review the support terms in the contract this week.
- MISSED commitment: Check with my manager about the on-site training and get back to Huy.
- MISSED followUp: Huy will send the pricing breakdown by Wednesday.
- MISSED followUp: Huy will send an updated proposal without the premium support tier.
- MISSED openQuestion: Is the on-site training in March still needed?
- MISSED keyPoint: Thao thinks the price increase is too much.
- EXTRA followUp: I’m waiting for the pricing breakdown by Wednesday.

### meeting-vi-weekly-standup (meeting, vi, clean)

2.7 critical, 29 weighted errors per run; Item F1 64.7%, SyER 3.0%
- WRONG DUE predicted weekday(6, weeksAhead: 0): Buổi DM diễn ra vào thứ Sáu lúc 10 giờ sáng.
- FORBIDDEN commitment (someoneElses): Mình sẽ đặt phòng họp cho buổi DM.
- FALSE COMMITMENT: Anh Hùng sẽ gửi tài liệu ATOI cho Lan trước thứ Năm.
- FALSE COMMITMENT: Lan sẽ xem bản thiết kế và phản hồi vào ngày mai.
- MISSED commitment: Xem bản thiết kế và phản hồi cho Lan vào ngày mai.
- MISSED followUp: Hùng sẽ gửi tài liệu API cho Lan trước thứ Năm.

### meeting-mixed-launch-plan-overlap (meeting, mixed, overlap)

2.3 critical, 25 weighted errors per run; Item F1 48.0%, WER 2.4%, SyER 9.3%
- FORBIDDEN commitment (someoneElses): Someone will book the venue for the launch event tomorrow.
- FALSE COMMITMENT: I’ll send Ram the pricing page before Friday.
- MISSED commitment: Gửi trang giá cuối cùng cho Dan trước thứ Sáu.
- MISSED decision: Để live chat sau khi ra mắt.
- EXTRA decision: We decided to add the live chat widget after the launch, not before.
- NOTE CHECKS: title 19 chars, 0 wrist texts over the limit, language en (expected vi), 0 bad citations

### meeting-mixed-launch-plan (meeting, mixed, clean)

2.0 critical, 24 weighted errors per run; Item F1 46.2%, WER 2.4%, SyER 9.3%
- WRIST TEXT TOO LONG: Mình chờ Lan gửi bản thảo email vào thứ năm.
- WRONG DUE predicted date(year: nil, month: 1, day: 15): Buổi ra mắt sản phẩm dự kiến diễn ra ngày 15 tháng 1.
- FALSE COMMITMENT: Mình sẽ gửi Ram trang giá cuối cùng trước thứ sáu.
- MISSED commitment: Gửi trang giá cuối cùng cho Dan trước thứ Sáu.
- NOTE CHECKS: title 24 chars, 2 wrist texts over the limit, language vi (expected vi), 0 bad citations

### meeting-vi-weekly-standup-far-mic (meeting, vi, far-mic)

2.0 critical, 22 weighted errors per run; Item F1 42.4%, SyER 3.8%
- WRONG DUE predicted weekday(6, weeksAhead: 0): Buổi DM diễn ra vào thứ Sáu lúc 10 giờ sáng.
- FORBIDDEN commitment (someoneElses): Tôi sẽ đặt phòng họp cho buổi DM.
- MISSED commitment: Xem bản thiết kế và phản hồi cho Lan vào ngày mai.
- MISSED followUp: Hùng sẽ gửi tài liệu API cho Lan trước thứ Năm.
- EXTRA ask: Anh Hùng nhờ tôi gửi tài liệu API trước thứ năm.
- EXTRA ask: Chị nhờ tôi xem bản thiết kế và phản hồi cho chị vào ngày mai.
- EXTRA keyPoint: Phần thiết kế trang chủ đã hoàn thành.

### meeting-accent-release-checklist (meeting, accent, clean)

2.0 critical, 21 weighted errors per run; Item F1 56.4%, WER 0.0%
- WRONG DUE predicted daysAfterRecording(0): We decided there will be no new features after today.
- FORBIDDEN commitment (someoneElses): I will book the demo room for the release review.
- FALSE COMMITMENT: I will fix the two failing server tests on Thursday.
- MISSED followUp: Nam will send the icons tomorrow morning.
- MISSED followUp: Nam will fix the two failing tests on Thursday.
- EXTRA keyPoint: The login screen is ready, but the final icons from design are still needed.
- EXTRA keyPoint: The server tests are failing.

## Judge calibration

The judge is the extraction model: judge = extraction model; absolute values may be optimistic. Compare only systems on the same extraction model (the judge's bias is then the same on both sides), never extraction models.

gpt-6-luna on the judge-heldout.v1 split, 240 pairs: accuracy 98.3%, kappa 0.966; the golden gate needs 90.0% and 0.8: passed. Prompts: judge-item.v2, judge-answer.v1, judge-adherence.v1.

| Group | n | Accuracy | 95% CI | Kappa | 95% CI |
|---|---|---|---|---|---|
| all | 240 | 98.3% | [96.7%, 99.6%] | 0.966 | [0.928, 0.992] |
| task item | 200 | 98.0% | [96.0%, 99.5%] | 0.959 | [0.917, 0.990] |
| task answer | 40 | 100.0% | [100.0%, 100.0%] | 1.000 | [1.000, 1.000] |
| language en | 60 | 98.3% | [95.0%, 100.0%] | 0.966 | [0.867, 1.000] |
| language accent | 60 | 98.3% | [95.0%, 100.0%] | 0.966 | [0.886, 1.000] |
| language vi | 60 | 98.3% | [95.0%, 100.0%] | 0.966 | [0.886, 1.000] |
| language mixed | 60 | 98.3% | [95.0%, 100.0%] | 0.966 | [0.886, 1.000] |
| change paraphrase | 96 | 100.0% | [100.0%, 100.0%] | n/a | n/a |
| change owner | 24 | 95.8% | [87.5%, 100.0%] | n/a | n/a |
| change date | 24 | 100.0% | [100.0%, 100.0%] | n/a | n/a |
| change number | 24 | 100.0% | [100.0%, 100.0%] | n/a | n/a |
| change negation | 24 | 100.0% | [100.0%, 100.0%] | n/a | n/a |
| change scope | 24 | 87.5% | [75.0%, 100.0%] | n/a | n/a |
| change object | 24 | 100.0% | [100.0%, 100.0%] | n/a | n/a |

