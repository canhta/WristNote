# Eval scores each pipeline stage against a v2 gold Note, with a calibrated judge and paired statistics

The old Eval matched Items by keyword, measured recall on Commitments only, and gave one number per run. That number could not say which stage failed, or whether a difference between two models was real. Eval now scores each stage separately, matches Items one to one, checks grounding, weighs errors by what they cost the Wearer, uses a calibrated judge, and reports confidence intervals. Sources: docs/research/eval-methodology.md. ADR-0008 (dev and golden sets) still applies.

## Gold Note (schema 2)

Each fixture's `gold.json` is the single home of its answers. Its fields are listed below, and `Eval/Fixtures/GOLD.md` documents them.

- Context the Engine gets: `recordedAt`, `timeZone`, `mode`, `vocabulary`, `eventTitle`.
- Taxonomy: `language`, `condition`.
- `expectedLanguage`: the language the Note should be written in.
- `transcript`: the reference transcript, as lines with a language each.
- `items`: each with kind, text, `mustMention`, owner and due day.
- `forbidden`: Items that must not be extracted, each with a reason.
- `entities`: names, numbers, dates and amounts.
- `questions`: QAG questions with their answers.
- `reviewed`.

`"schema": 2` is required: a gold Note without it fails to load. `eval draft-gold` fills every field for the human to review.

## Metrics, by stage

1. **Transcription**, against `transcript`:
   - English: WER.
   - Vietnamese: syllable error rate, both diacritic-sensitive and folded.
   - Text is normalised to NFC, lower case, without punctuation.
   - Mixed speech: errors are counted per language, using each reference line's language through the alignment.
   - Key-entity recall over `entities`.
2. **Extraction**, run twice:
   - on the reference transcript, which scores the prompt and model alone;
   - on the Engine's own transcript, which scores end to end.
   - The gap between them is what transcription costs.
3. **Items.**
   - Gold and predicted Items are matched **one to one** by maximum-weight assignment (Hungarian). A pair can match when the judge says the two are the same Item. The `mustMention` keyword rule is the cheap pre-filter, and the offline fallback when the judge is off. Agreeing kind and owner break ties.
   - Precision, recall and F1 per kind. A matched pair counts as a true positive only for its kind when both kinds agree.
4. **Attribution.**
   - Owner accuracy covers matched Commitments, Asks and Follow-ups. The gold owner is who has to act. A predicted `unknown` counts as an abstention, never as wrong (ADR-0003).
   - Due-date accuracy compares the predicted spoken date, resolved against `recordedAt` in `timeZone` exactly as the pipeline resolves it, with the gold day. No gold day means no date was said, or none can be resolved.
5. **Grounding.**
   - Each Item's Evidence quote must appear verbatim, after normalising, in the transcript it was drawn from.
   - Every name, number and date in an Item must appear in that transcript.
   - The unsupported-Item rate is the hallucination measure. It replaces "matches no gold Item".
6. **Note-level hard checks**:
   - a title of at most 60 characters;
   - wrist text of at most 8 words;
   - output language equal to `expectedLanguage`;
   - a valid schema.
7. **Summary faithfulness**, QAG style: the Note answers each gold question, and the judge checks each answer against the gold answer.
8. **Operations**: latency p50 and p95, cost per Recording hour, and the rates of retries, failures and schema failures.

## Severity

| Severity | Weight | Errors |
|---|---|---|
| Critical | 10 | A predicted Commitment that matches no gold Commitment or Ask: it would reach Reminders, which takes every Commitment by default. A gold Commitment not matched by a predicted Commitment. A matched Commitment owned by someone else. A forbidden Item extracted. |
| Major | 3 | A matched Item with the wrong due day, or of the wrong kind (when not already critical). |
| Minor | 1 | Wording: a matched Item whose wrist text is over the limit, or whose Evidence quote is not verbatim. |

The headline number for the Wearer is **critical errors per Recording hour**. The weighted error per hour is reported next to it.

## Judge

- The judge is `ModelConfiguration.judge`, `gpt-6.2-sol`. It is none of the extraction candidates, so it cannot favour its own output, and it is not the gold drafter.
- Its prompts are versioned files in `Eval/Sources/EvalKit/Prompts`: `judge-item` (are two Items the same Item?) and `judge-answer` (does the Note give a gold question's answer?).
- It answers pass/fail with a one-sentence reason, in structured output. The reason comes first.
- It sees the two Items in random order.
- It sees only the pairs worth judging: those the keyword rule accepts, and those that share a content word. A pair the keyword rule accepts still goes to the judge, which catches near-misses. Each pair is judged once per run.
- **Calibration**: `Eval/Sources/EvalKit/Calibration/judge-calibration.v1.json`, 54 pairs whose answer is known by construction, built from the dev scripts. 42 are Item pairs and 12 are question pairs, in English and Vietnamese. They are true paraphrases, plus near-misses that change the owner, the date, the negation or the object.
- Every judged run calibrates first, and reports accuracy, Cohen's kappa and agreement per change.
- A golden run refuses the judge below 0.9 accuracy or 0.8 kappa, before any fixture runs. A golden run also refuses `--no-judge`. A dev run with `--no-judge` matches by the keyword rule, with no question check.
- Sol passed the gate on 2026-12-15:
  - With `judge-item.v1`: 98.1% accuracy, kappa 0.962. It refused one paraphrase ("is dropped" against "decided to drop").
  - The dev run showed the same miss, plus "by" against "on" the same day. `judge-item.v2` states both rules.
  - With v2: 100%, kappa 1.000.
  - A judged dev run costs about $0.47 of judge tokens on top of the Engine.

## Statistics

- `--runs N` repeats the whole set. It defaults to 3 for a decision (a golden run or `eval compare`) and to 1 for a dev run, which is for iterating.
- Every metric prints its mean over runs, a 95% percentile bootstrap interval over fixtures, and the standard deviation between runs. A resample draws whole fixtures with replacement and keeps each fixture's runs together, because the Recording is the cluster. The generator is seeded, so the same scores print the same interval. A pooled metric (an F1, an error rate per hour) is recomputed from the resampled fixtures' pooled counts, never averaged from per-fixture rates.
- `eval compare <A> <B>` runs two systems over the same fixtures and runs a paired bootstrap on the headline metrics: both systems' scores are recomputed on the same resampled fixtures, and the interval is of B minus A. A system is a `current` configuration or `extraction-model=<id>,reasoning-effort=<level>,keywords=on|off`. It names a winner only when the interval excludes zero, and otherwise says "no detectable difference". A golden comparison prints aggregates only and records both systems and the comparison under `Eval/Results` as `golden-compare-<time>.json`.
- Every report prints the minimum detectable difference for the set size: (z_{α/2} + z_β) times the standard error of the difference, at 95% confidence and 80% power. A single report takes the two systems as independent, so it multiplies the standard error by √2. A comparison uses the paired standard error.

## Cassettes and the offline regression test

- `eval record` runs the dev fixtures through the Engine and saves, per fixture, the Engine's responses for each run (a take): the Note made from the audio (its Segments are the transcription) and the Note extracted from the reference transcript, with usage and latency. A cassette also embeds the gold Note it was scored against, so editing a fixture later does not move its scores; only a change to the scorer does. With the judge on (the default), the judge is calibrated first and the cassette keeps the pass or fail of every judge verdict its fixture's scoring needs (cassette schema 2). `eval record` never records the golden set.
- `swift test --package-path Eval` scores the committed cassettes again with no network, key or audio. Items are matched by the recorded verdicts, through the same pairs a live run would ask the judge about, and the question check is replayed too. A cassette recorded with `--no-judge` scores by the keyword rule. A replay that needs a verdict the cassette lacks fails and asks for a new recording. The test compares every metric per fixture and in total with `Eval/Cassettes/baseline.json`, and fails when they differ. A deliberate scorer change is accepted by running `eval baseline` and committing the new baseline in the same commit.
- CI runs this test in the Eval job.

## Consequences

- Old scores cannot be compared with new ones. The duplicate Asks that dev gold Notes listed beside the matching Commitments are removed, because one-to-one matching would count a correct Note as missing them.
- `DraftItem` carries the Evidence quote so grounding can check it.
- A judged run costs more and is no longer deterministic. Record and replay (cassettes) keep CI offline and deterministic.
- At about 40 dev fixtures, only large differences are detectable. Real decisions still come from golden runs (ADR-0008).
