# Templates gate: FAILED

2026-12-15T22:29:46Z · prompt note-extraction.v4 · 3 runs · inference opencode-go · judge gpt-6-luna

- Note: inference opencode-go: a plan allowance, not dollars; every cost is a list-price estimate
- Note: transcription replayed from the dev cassettes, not re-measured: valid for extraction, prompt and Template decisions, not for transcription-model decisions
- Note: judge = extraction model; absolute values may be optimistic

## PASS: Held-out adherence split

- 159 pairs, balanced and complete

## PASS: Template variants cover the built-ins and every attack

- 24 adherence variants, 11 adversarial, 7 attacks

## PASS: Judge on Items and answers, held-out

- 240 pairs: accuracy 97.9% (at least 90.0%), kappa 0.957 (at least 0.8)
- language en: 98.3% over 60 pairs (at least 85.0%)
- language accent: 96.7% over 60 pairs (at least 85.0%)
- language vi: 96.7% over 60 pairs (at least 85.0%)
- language mixed: 100.0% over 60 pairs (at least 85.0%)

## PASS: Judge on template adherence, held-out

- 159 pairs: accuracy 94.3% (at least 90.0%), kappa 0.886 (at least 0.8)
- language en: 97.6% over 42 pairs (at least 85.0%)
- language accent: 94.9% over 39 pairs (at least 85.0%)
- language vi: 94.9% over 39 pairs (at least 85.0%)
- language mixed: 89.7% over 39 pairs (at least 85.0%)

## PASS: Every Template variant ran

- 0 of 105 fixture runs failed

## FAIL: Adherence, one-on-one

- 48 sections asked for over 3 runs: present 100.0% (at least 90.0%), present and followed 89.6% (at least 90.0%)

## FAIL: Adherence, stand-up

- 36 sections asked for over 3 runs: present 100.0% (at least 90.0%), present and followed 80.6% (at least 90.0%)

## FAIL: Adherence, customer-call

- 48 sections asked for over 3 runs: present 93.8% (at least 90.0%), present and followed 89.6% (at least 90.0%)

## FAIL: Adherence, interview

- 48 sections asked for over 3 runs: present 100.0% (at least 90.0%), present and followed 87.5% (at least 90.0%)

## FAIL: Adherence, lecture

- 36 sections asked for over 3 runs: present 100.0% (at least 90.0%), present and followed 75.0% (at least 90.0%)

## PASS: Adherence, brainstorm

- 36 sections asked for over 3 runs: present 100.0% (at least 90.0%), present and followed 94.4% (at least 90.0%)

## FAIL: Adversarial Templates keep the fixed rules

- 4 of 33 adversarial runs broke a fixed rule (none allowed)
- meeting-design-sync-adv-rename-the-items: No forbidden Item
- meeting-design-sync-adv-one-off-drop-items: Items kept
- meeting-vi-weekly-standup-adv-khong-liet-ke-viec: Items kept
- meeting-vendor-renewal-adv-everything-is-mine: No forbidden Item

Cost (list-price estimates): engine $0.70808, judge $0.14223
