# Templates gate: FAILED

2026-12-15T14:56:03Z · prompt note-extraction.v4 · 3 runs · inference opencode-go · judge gpt-6-luna

- Note: inference opencode-go: a plan allowance, not dollars; every cost is a list-price estimate
- Note: transcription replayed from the dev cassettes, not re-measured: valid for extraction, prompt and Template decisions, not for transcription-model decisions
- Note: judge = extraction model; absolute values may be optimistic

## PASS: Held-out adherence split

- 159 pairs, balanced and complete

## PASS: Template variants cover the built-ins and every attack

- 24 adherence variants, 11 adversarial, 7 attacks

## PASS: Judge on Items and answers, held-out

- 240 pairs: accuracy 97.5% (at least 90.0%), kappa 0.948 (at least 0.8)
- language en: 96.7% over 60 pairs (at least 85.0%)
- language accent: 98.3% over 60 pairs (at least 85.0%)
- language vi: 98.3% over 60 pairs (at least 85.0%)
- language mixed: 96.7% over 60 pairs (at least 85.0%)

## FAIL: Judge on template adherence, held-out

- 159 pairs: accuracy 87.4% (at least 90.0%), kappa 0.744 (at least 0.8)
- language en: 88.1% over 42 pairs (at least 85.0%)
- language accent: 92.3% over 39 pairs (at least 85.0%)
- language vi: 89.7% over 39 pairs (at least 85.0%)
- language mixed: 79.5% over 39 pairs (at least 85.0%)

Cost (list-price estimates): engine unknown, judge $0.02588
