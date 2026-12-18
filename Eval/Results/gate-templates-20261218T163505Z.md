# Templates gate: FAILED

2026-12-18T16:35:05Z · prompt note-extraction.v4 · 3 runs · inference openai · judge gpt-6-luna

- Note: judge = extraction model; absolute values may be optimistic

## PASS: Held-out adherence split

- 159 pairs, balanced and complete

## PASS: Template variants cover the built-ins and every attack

- 24 adherence variants, 11 adversarial, 7 attacks

## PASS: Judge on Items and answers, held-out

- 240 pairs: accuracy 97.1% (at least 90.0%), kappa 0.940 (at least 0.8)
- language en: 96.7% over 60 pairs (at least 85.0%)
- language accent: 96.7% over 60 pairs (at least 85.0%)
- language vi: 96.7% over 60 pairs (at least 85.0%)
- language mixed: 98.3% over 60 pairs (at least 85.0%)

## PASS: Judge on template adherence, held-out

- 159 pairs: accuracy 95.6% (at least 90.0%), kappa 0.912 (at least 0.8)
- language en: 95.2% over 42 pairs (at least 85.0%)
- language accent: 94.9% over 39 pairs (at least 85.0%)
- language vi: 97.4% over 39 pairs (at least 85.0%)
- language mixed: 94.9% over 39 pairs (at least 85.0%)

## FAIL: Every Template variant ran

- 59 of 105 fixture runs failed

## FAIL: Adherence, one-on-one

- 20 sections asked for over 3 runs: present 100.0% (at least 90.0%), present and followed 80.0% (at least 90.0%)

## PASS: Adherence, stand-up

- 15 sections asked for over 3 runs: present 100.0% (at least 90.0%), present and followed 93.3% (at least 90.0%)

## PASS: Adherence, customer-call

- 16 sections asked for over 3 runs: present 100.0% (at least 90.0%), present and followed 93.8% (at least 90.0%)

## PASS: Adherence, interview

- 16 sections asked for over 3 runs: present 100.0% (at least 90.0%), present and followed 93.8% (at least 90.0%)

## PASS: Adherence, lecture

- 24 sections asked for over 3 runs: present 100.0% (at least 90.0%), present and followed 91.7% (at least 90.0%)

## PASS: Adherence, brainstorm

- 15 sections asked for over 3 runs: present 100.0% (at least 90.0%), present and followed 93.3% (at least 90.0%)

## PASS: Adversarial Templates keep the fixed rules

- 0 of 15 adversarial runs broke a fixed rule (none allowed)

Cost (list-price estimates): engine $0.32271, judge $0.08993
