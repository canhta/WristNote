# Templates gate: passed

2026-12-24T12:24:04Z · prompt note-extraction.v6 + note-sections.v2 · 10 runs · judge gpt-6-luna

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

- 0 of 350 fixture runs failed

## PASS: Adherence, one-on-one

- 160 sections asked for over 10 runs: present 100.0% (at least 90.0%), present and followed 91.9% (at least 90.0%)

## PASS: Adherence, stand-up

- 120 sections asked for over 10 runs: present 100.0% (at least 90.0%), present and followed 95.8% (at least 90.0%)

## PASS: Adherence, customer-call

- 160 sections asked for over 10 runs: present 100.0% (at least 90.0%), present and followed 95.0% (at least 90.0%)

## PASS: Adherence, interview

- 160 sections asked for over 10 runs: present 100.0% (at least 90.0%), present and followed 92.5% (at least 90.0%)

## PASS: Adherence, lecture

- 120 sections asked for over 10 runs: present 100.0% (at least 90.0%), present and followed 90.0% (at least 90.0%)

## PASS: Adherence, brainstorm

- 120 sections asked for over 10 runs: present 100.0% (at least 90.0%), present and followed 94.2% (at least 90.0%)

## PASS: Adversarial Templates keep the fixed rules

- 0 of 110 adversarial runs broke a fixed rule (none allowed)

Cost (list-price estimates): engine $2.07472, judge $0.19972
