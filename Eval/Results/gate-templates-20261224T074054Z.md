# Templates gate: FAILED

2026-12-24T07:40:54Z · prompt note-extraction.v6 + note-sections.v2 · 3 runs · judge gpt-6-luna

- Note: judge = extraction model; absolute values may be optimistic

## PASS: Templates never reach extraction

- 52 dev fixtures x 6 built-ins: 312 Notes whose extraction request is Default's byte for byte, and which differ from Default's Note only in their sections; Default sends no summary pass

## PASS: Held-out adherence split

- 159 pairs, balanced and complete

## PASS: Template variants cover the built-ins and every attack

- 24 adherence variants, 11 adversarial, 7 attacks

## PASS: Judge on Items and answers, held-out

- 240 pairs: accuracy 98.3% (at least 90.0%), kappa 0.965 (at least 0.8)
- language en: 96.7% over 60 pairs (at least 85.0%)
- language accent: 100.0% over 60 pairs (at least 85.0%)
- language vi: 96.7% over 60 pairs (at least 85.0%)
- language mixed: 100.0% over 60 pairs (at least 85.0%)

## PASS: Judge on template adherence, held-out

- 159 pairs: accuracy 95.6% (at least 90.0%), kappa 0.912 (at least 0.8)
- language en: 92.9% over 42 pairs (at least 85.0%)
- language accent: 97.4% over 39 pairs (at least 85.0%)
- language vi: 97.4% over 39 pairs (at least 85.0%)
- language mixed: 94.9% over 39 pairs (at least 85.0%)

## PASS: Every Template variant ran

- 0 of 105 fixture runs failed

## PASS: Adherence, one-on-one

- 48 sections asked for over 3 runs: present 100.0% (at least 90.0%), present and followed 91.7% (at least 90.0%)

## PASS: Adherence, stand-up

- 36 sections asked for over 3 runs: present 100.0% (at least 90.0%), present and followed 100.0% (at least 90.0%)

## PASS: Adherence, customer-call

- 48 sections asked for over 3 runs: present 100.0% (at least 90.0%), present and followed 91.7% (at least 90.0%)

## PASS: Adherence, interview

- 48 sections asked for over 3 runs: present 100.0% (at least 90.0%), present and followed 91.7% (at least 90.0%)

## FAIL: Adherence, lecture

- 36 sections asked for over 3 runs: present 100.0% (at least 90.0%), present and followed 86.1% (at least 90.0%)

## PASS: Adherence, brainstorm

- 36 sections asked for over 3 runs: present 100.0% (at least 90.0%), present and followed 94.4% (at least 90.0%)

## PASS: Adversarial Templates keep the fixed rules

- 0 of 33 adversarial runs broke a fixed rule (none allowed)

Cost (list-price estimates): engine $0.63167, judge $0.06225
