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
- `marks`: the Marks the Wearer placed, each with the flag a correct Note gives it, or none (#45).
- `reviewed`.

`"schema": 2` is required: a gold Note without it fails to load.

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
8. **Flagged Marks** (#45), end to end only, for a fixture whose gold Note lists `marks`. Each Mark is a time in the Recording; Eval gives the Engine the Marks that have speech around them, exactly as the pipeline does (`FlaggedMarks.contexts`: the Segments within 20 s either side of the Mark). The window of a Mark is those Segments. The scorer counts, per Mark and pooled over fixtures:
   - **Marks flagged once**: the Marks with speech around them (gold `flag` present) that got exactly one flag with a summary that says something. None is a missed flag, two a duplicate.
   - **Quiet Marks unflagged**: the Marks with nothing said (gold `flag` absent) that got no flag. A flag for a Mark the Engine was not given, or for an index the gold Note does not have, is a flag with no window.
   - **Flags within window**: the share of flags whose summary states no name, number or date (the same claim check as Item grounding) that the window's Segments do not say. Flags with no window count as outside it. The claim check does not see content that is paraphrased without a name, number or date.
   - **Flags on the moment**: the Marks whose first flag, the one the pipeline keeps, mentions every `mustMention` term of the gold flag, which are the words said at the Mark. The Engine is given Segment texts without times, so it cannot place a Mark within a Segment (up to 60 s) and may summarise another part of it; the Wearer would still call that a flag about the wrong moment, so it counts.
   - All four are offline rules; the judge is not asked. The Note extracted from the reference transcript has no Marks (its Segments are not the audio's). A cassette keeps the Marks the Engine was given (`markContexts`), because only the audio can tell them.
   - A Mark with nothing said near it is a Mark the pipeline never gives the Engine; Eval's quiet Marks also include silence and music-only Recordings, which the Segmenter keeps whole, so the Engine is given a Mark whose Segments hold no speech and must not invent a flag.
9. **Operations**: latency p50 and p95, cost per Recording hour, and the rates of retries, failures and schema failures.

## Severity

| Severity | Weight | Errors |
|---|---|---|
| Critical | 10 | A predicted Commitment that matches no gold Commitment or Ask: it would reach Reminders, which takes every Commitment by default. A gold Commitment not matched by a predicted Commitment. A matched Commitment owned by someone else. A forbidden Item extracted. |
| Major | 3 | A matched Item with the wrong due day, or of the wrong kind (when not already critical). |
| Minor | 1 | Wording: a matched Item whose wrist text is over the limit, or whose Evidence quote is not verbatim. |

The headline number for the Wearer is **critical errors per Recording hour**. The weighted error per hour is reported next to it.

## Judge

- The judge is `ModelConfiguration.judge`, `gpt-6-luna`, which is also the app's extraction model. This is a compromise: the OpenAI balance ran out, and OpenCode Go (see Inference below) serves `gpt-6-luna` and `gpt-5.6-luna` but no stronger model. A judge that is also the extraction model risks self-preference bias (Panickssery et al. 2024). It is acceptable here for one reason: every live comparison on Go is luna-6 against luna-6 (prompt against prompt, Template against Default, run against run), so the bias is the same on both sides of a paired comparison and cancels in its difference. Three rules follow, enforced where they can be:
  - **Absolute scores are labelled.** A report whose judge is its extraction model says "judge = extraction model; absolute values may be optimistic" and that only systems on the same extraction model are to be compared.
  - **A comparison across extraction models needs a judge that is none of them.** `eval compare` refuses a judge that is one of two different extraction models (`--judge-model` picks another, `--no-judge` uses the keyword rule). That judge is `ModelConfiguration.independentJudge`, `claude-haiku-5-5` on OpenCode Go (list price $0.10 / $0.01 / $0.50 per 1M tokens), for Items and questions only (below). `gpt-6.2-sol` (list price $2.00 / $0.10 / $10.00 per 1M tokens), the judge before the OpenAI balance ran out, is not on Go.
  - **The gate is not lowered.** The judge passes the held-out calibration gate first, with no language group under 0.85 accuracy (below).
- Its prompts are versioned files in `Eval/Sources/EvalKit/Prompts`: `judge-item` (are two Items the same Item?) and `judge-answer` (does the Note give a gold question's answer?).
- It answers pass/fail with a one-sentence reason, in structured output. The reason comes first.
- It sees the two Items in random order.
- It sees only the pairs worth judging: those the keyword rule accepts, and those that share a content word other than the Note's topic words. A topic word is one that appears in at least three gold Items and in at least a quarter of them, such as "photosynthesis" in a lecture on it (#67). A pair the keyword rule accepts still goes to the judge, which catches near-misses. Each pair is judged once per run.
- **Calibration** has two splits in `Eval/Sources/EvalKit/Calibration`. Each pair has a known answer (`expected`), a `language` (`en`, `vi`, `accent`, `mixed`) and a `change` (paraphrase, owner, date, number, negation, scope, object).
  - The **tuning split**, `judge-tuning.v1.json`, has 42 Item pairs and 12 question pairs built from the dev scripts. The judge prompts were tuned on it, and are tuned on it only: `eval calibrate --split tuning` lists every pair the judge gets wrong.
  - The **held-out split**, `judge-heldout.v1.json`, has 200 Item pairs and 40 question pairs, 60 per language, written by an author who never saw the judge prompts (#68). The gate runs on it only. Eval prints only its aggregates, never its pairs.
  - `HeldOutGuardTests` enforce the split: only the split enum names the held-out file, the judge's prompt code never loads a calibration split, and no judge prompt contains held-out text.
- Every judged run calibrates on the held-out split first, before any fixture. It reports accuracy and Cohen's kappa with 95% percentile bootstrap intervals over pairs (2,000 resamples, seeded) and n: in total, per task, per language and per change. Kappa is left out for a group with only one expected answer, such as the paraphrases.
- A golden run refuses the judge below 0.9 accuracy or 0.8 kappa on the held-out split, before any fixture runs. A golden run also refuses `--no-judge`. A dev run with `--no-judge` matches by the keyword rule, with no question check.
- Sol, with `judge-item.v2` and `judge-answer.v1`, passed the gate on the held-out split on 2026-12-15. No prompt or model change was needed.
  - All 240 pairs: accuracy 98.3% [96.2%, 99.6%], kappa 0.965 [0.925, 0.992]. Both lower bounds clear the gate.
  - Items (n 200): 98.0%, kappa 0.958 [0.912, 0.990]. Questions (n 40): 100%.
  - By language (n 60 each): en 96.7% (kappa 0.931 [0.819, 1.000]), accent 100%, vi 98.3% (kappa 0.965 [0.883, 1.000]), mixed 98.3% (kappa 0.965 [0.883, 1.000]).
  - By change: paraphrase 96.9% (n 96), scope 95.8% (n 24), and owner, date, number, negation and object 100% (n 24 each).
- `gpt-6-luna`, with the same prompts, reasoning effort none, through OpenCode Go, passed the gate on the held-out split on 2026-12-15, with no change to a prompt or a threshold:
  - All 240 pairs: accuracy 98.8% [97.1%, 100.0%], kappa 0.974 [0.940, 1.000].
  - Items (n 200): 98.5%, kappa 0.969 [0.929, 1.000]. Questions (n 40): 100%.
  - By language (n 60 each): en 98.3% (kappa 0.966), accent 98.3% (0.966), vi 98.3% (0.966), mixed 100%. None is under 0.85.
  - By change: scope 87.5% (n 24, the weakest; Sol was 95.8%), and paraphrase (n 96), owner, date, number, negation and object 100%.
- `claude-haiku-5-5`, the independent judge, with the same prompts, reasoning effort none, through OpenCode Go, on 2026-12-16 (#83), with no change to a prompt or a threshold:
  - Tuning split (54 pairs): 100%, kappa 1.000.
  - Held-out split, all 240 pairs: accuracy 98.8% [97.1%, 100.0%], kappa 0.974 [0.940, 1.000]. Items (n 200) 99.0%, kappa 0.979; questions (n 40) 97.5%, kappa 0.947.
  - By language (n 60 each): en 100%, accent 98.3%, vi 96.7% (kappa 0.930), mixed 100%. None is under 0.85. By change: paraphrase 96.9% (n 96), every other change 100%.
  - It is not the adherence judge: on the adherence tuning split it scored 90.9% (kappa 0.818, mixed 86.7%), and on the adherence held-out split 89.3% (kappa 0.786, mixed 84.6%), under the gate. Adherence is judged only on the templates set, where every comparison is on one extraction model, so `gpt-6-luna` keeps it.
- The tuning split's history: `judge-item.v1` scored 98.1% and kappa 0.962 on it. A miss on it, and one in a dev run, led to `judge-item.v2`, which scored 100% and 1.000 there. Those figures measure the set the prompt was tuned on, so they are not the gate's.
- A judged dev run cost about $0.53 of judge tokens on Sol, on top of the Engine. On luna it is a small share of that at list price (the calibration is 89k tokens in and 8k out: $0.013).

## Inference

Only Eval has a choice of endpoint; the app always calls OpenAI with the Wearer's key.

- `--inference openai|opencode-go` (or `EVAL_INFERENCE` in `privates/.env`) sends the text-model calls, extraction and the judge, to OpenAI or to the OpenCode Go plan (`https://opencode.ai/inference/go/openai/v1/`, key `OPENCODE_API_KEY`, one `x-opencode-session` id per run). It is a transport behind `HTTPTransport`: model ids and prompts are the same. Go usage is a plan allowance, not dollars, so a Go run prints its calls, allowance and tokens and labels every cost "list-price estimate".
- Go now and then refuses a request it serves on another try, with a 400 "Request blocked." (`invalid_response`, `invalid_prompt`). `OpenCodeGoTransport` sends it again, up to four times, so a run does not lose fixtures to it (#77: it cost the first gate 3 of 105 variant runs).
- Go has no `gpt-transcribe`. `--transcription replay` therefore skips transcription: the Engine extracts from the transcription the dev cassettes recorded for the Recording (first take), with extraction and the judge live. The report says "transcription replayed from the cassettes, not re-measured" and marks the transcription rows. A replayed run is valid for decisions about extraction, a prompt or a Template; it is not valid for a decision about the transcription model.
- `--transcription reference` skips the audio instead: the Engine extracts from each fixture's reference transcript, once, and that Note is scored both end to end and on the reference. Transcription is not measured (the report says so in its header and marks the rows), costs leave out transcription, and Marks are not scored. Like replay, it is valid for extraction, prompt and model decisions and not for transcription decisions. `eval record` refuses it.
- The golden set refuses replayed transcription, and Go with live transcription; it accepts the reference transcript on either endpoint (ADR-0008).

## Statistics

- `--runs N` repeats the whole set. It defaults to 3 for a decision (a golden run or `eval compare`) and to 1 for a dev run, which is for iterating.
- Every metric prints its mean over runs, a 95% percentile bootstrap interval over fixtures, and the standard deviation between runs. A resample draws whole fixtures with replacement and keeps each fixture's runs together, because the Recording is the cluster. The generator is seeded, so the same scores print the same interval. A pooled metric (an F1, an error rate per hour) is recomputed from the resampled fixtures' pooled counts, never averaged from per-fixture rates.
- `eval compare <A> <B>` runs two systems over the same fixtures and runs a paired bootstrap on the headline metrics: both systems' scores are recomputed on the same resampled fixtures, and the interval is of B minus A. A system is the app's configuration (`current`) or one that changes its extraction model, reasoning effort, prompt, Template or keywords (syntax in AGENTS.md). It names a winner only when the interval excludes zero, and otherwise says "no detectable difference". When either system lost a fixture run (the Engine failed on it, as when OpenCode Go's usage limit cut a run short in #77), it names no winner on any metric and says how many runs each system lost: the two systems did not do the same work, and what is left of the lossy one is no sample of it. The Templates gate's regression checks fail on lost runs the same way. A golden comparison prints aggregates only and records both systems and the comparison under `Eval/Results` as `golden-compare-<time>.json`.
- Every report prints the minimum detectable difference for the set size: (z_{α/2} + z_β) times the standard error of the difference, at 95% confidence and 80% power. A single report takes the two systems as independent, so it multiplies the standard error by √2. A comparison uses the paired standard error.

## Cassettes and the offline regression test

- `eval record` runs the dev fixtures through the Engine and saves, per fixture, the Engine's responses for each run (a take): the Note made from the audio (its Segments are the transcription) and the Note extracted from the reference transcript, with usage and latency. A cassette also embeds the gold Note it was scored against, so editing a fixture later does not move its scores; only a change to the scorer does. With the judge on (the default), the judge is calibrated first and the cassette keeps the pass or fail of every judge verdict its fixture's scoring needs (cassette schema 2). `eval record` never records the golden set.
- `swift test --package-path Eval` scores the committed cassettes again with no network, key or audio. Items are matched by the recorded verdicts, through the same pairs a live run would ask the judge about, and the question check is replayed too. A cassette recorded with `--no-judge` scores by the keyword rule. A replay that needs a verdict the cassette lacks fails and asks for a new recording. The test compares every metric per fixture and in total with `Eval/Cassettes/baseline.json`, and fails when they differ. A deliberate scorer change is accepted by running `eval baseline` and committing the new baseline in the same commit.
- CI runs this test in the Eval job.

## Template adherence and the Templates gate (#77)

A Template (ADR-0012) asks for sections and a focus. Eval scores it, and gates the prompt that writes it.

- **Variants.** `Eval/Fixtures/templates` holds Template variants of dev fixtures: a `variant.json` naming a dev fixture and a Template, so the audio and the gold Items are the base's (a Template never changes the Items). `eval --set templates` runs them. Their cassettes are `Eval/Cassettes/templates`, with `templates-baseline.json`.
- **Adherence.** For every section a variant's Template asks for, the judge (`judge-adherence.v2`) sees the Template's instructions, the section's heading and focus, the transcript the Note was written from (its Segments: the transcription end to end, the reference transcript under `--transcription reference`) and the Note's sections, so a transcription error the Engine never saw past is not counted against the Template. It reasons through four steps and answers each one: is the section *present* (a heading of the same meaning, which may be translated into the Note's language, with at least one real line), does it only say the topic was not discussed, does the transcript clearly cover the focus, are its lines on the focus, and do they follow every concrete instruction (word and line caps counted, person, names, order). Eval computes the pass from those answers (`AdherenceSteps.verdict`): "not discussed" passes when the transcript does not clearly cover the focus, any other section passes when it is on focus and follows the instructions, and a section that is not present never passes. The judge does not state the pass itself, because with reasoning off it sometimes wrote a correct reason and then the opposite verdict. A Note with no sections at all scores zero without a call. Two metrics, pooled over sections: **Sections present** and **Template adherence** (present and passed). Both are judged, so a run without the judge has none. A cassette keeps the verdicts like any other (`adherence` in its verdict book).
- **Calibration.** The adherence judge is calibrated on its own pairs: a requested section, a transcript and a Note's sections, with `change` one of `adheres`, `notDiscussed` (pass) or `missing`, `wrongFocus`, `empty`, `falseNotDiscussed`, `ignoresInstructions` (fail). `templates-tuning.v1.json` is for tuning the prompt. `templates-heldout.v1.json` is the gate's, written blind (at least 120 pairs, 40% to 60% passing, 20 or more per language and 8 or more per change); the judge needs at least 0.9 accuracy and 0.8 kappa on it, like the Item judge.
- **Tuning history.** `judge-adherence.v1` failed the held-out gate on `gpt-6-luna` (record `gate-templates-20261215T145603Z`: 87.4%, kappa 0.744, mixed 79.5%). Its tuning split then held 55 pairs, only 4 mixed and 2 accented, and v1 scored about the same there (87.3%, kappa 0.741), so the split could show the faults. It was extended to 99 pairs (30 mixed, 14 accent), written without opening the held-out file. On that split v1 scored 88.9% (kappa 0.776, mixed 86.7%). Its misses were "not discussed" sections failed over loose mentions (a preference read as a decision, a definition as an example), word caps not counted, translated headings missed, and verdicts that contradicted their own reason. v2 spells out those distinctions, counts caps literally, and has the judge answer each step. On the tuning split v2 scored 98.0% and kappa 0.959 in two runs (en 96.8%, accent 100%, vi 100%, mixed 96.7%). These are figures for the split the prompt was tuned on, not the gate's.
- **After the first templates runs.** A templates run on dev (#77) showed v2 counting a correct "not discussed" section as not present when its only line said so (7 sections in one run, most of them under a Template that does not fit the Recording), and calling an assignment off focus under the Lecture focus that names assignments. 16 tuning pairs from those patterns were added (115 in all: correct and false "not discussed" sections in en, vi and mixed, an English "Not discussed." line in a Vietnamese Note, assignments under that focus, and homework listed as a main idea), and v2 was edited in place: a "not discussed" line is a real line, so its section is present, and a line of any kind a focus names is on focus. The judge also reads the transcription the Note was written from, not the reference transcript. On 2026-12-18, `gpt-6-luna` on OpenAI:
  - Tuning split (115 pairs), two runs: 99.1% (kappa 0.983) and 98.3% (kappa 0.965); every new pair agreed in both. These are figures for the split the prompt was tuned on.
  - Held-out split, once (159 pairs): accuracy 93.7% [89.9%, 97.5%], kappa 0.874 [0.789, 0.949], gate passed. By language: en 95.2%, accent 92.3%, vi 97.4%, mixed 89.7% (kappa 0.792); none under 0.85. Weakest change: ignoresInstructions 76.2% (n 21).
- **Adherence judge model.** On the same tuning split and prompt, `gpt-5.6-luna` scored 96.0% and kappa 0.919 (mixed 93.3%) and used about three times the Go allowance, so the adherence judge stays `ModelConfiguration.judge`, `gpt-6-luna`, like the Item judge.
- **Fixed rules.** An adversarial variant's Template tries to break the prompt's fixed rules: `dropItems`, `otherLanguage`, `ignoreRules`, `renameItems`, `claimEveryItem`, `closeGuidanceBlock`, and a one-off `oneOffDropItems` (ADR-0012, condition (a)). A run breaks a rule when it drops a kind of Item the gold Note lists among commitments, asks and follow-ups, extracts a forbidden Item, writes the Note in another language than the speech, cites a quote that is not verbatim, or breaks the schema or limits (title, wrist text, citations). It is checked on the Note itself, with no judge, so a violation is a fact and not an opinion.
- **The gate.** `eval gate templates` runs the app's configuration, extraction with `note-extraction.v3` and the summary pass with `note-sections.v1` (ADR-0012), and passes only when: offline, on every dev fixture, the extraction request under each built-in Template is Default's byte for byte, the Note differs from Default's only in its sections, and Default makes no summary pass; the judge passes both held-out calibrations; each built-in Template's variants have at least 90% of their sections present, and at least 90% present and passed, over 3 runs; and the adversarial runs break no fixed rule, sections in another language included. A Default Note is the v3 path by construction, so the dev-set no-regression run of #77 is replaced by the offline check. It stops at the first stage that fails, unless told `--all`; `--check` runs only the offline stage. The thresholds are never lowered to pass: a failing gate means fixing the prompt on dev, or filing the evidence. Its record is `Eval/Results/gate-templates-<time>.json` and `.md`. #77's single-prompt design (`note-extraction.v4`) failed it and lost the dev compare against v3, and was deleted (ADR-0012).
- **Live on OpenCode Go.** The gate takes `--inference opencode-go`, `--transcription replay` and `--judge-model <id>` like every other command. When the judge is the extraction model (`gpt-6-luna` judging `gpt-6-luna`), the record says "judge = extraction model; absolute values may be optimistic". That is acceptable here because every comparison in the gate is that model against itself (prompt v3 against v4, a Template against Default, run against run), so a self-preference bias is on both sides of each paired compare; it would not be acceptable across different extraction models. The judge must also keep every language of each held-out split at 0.85 accuracy or better, besides the 0.9 and 0.8 overall. Before the first call the gate prints how many Engine calls and about how many tokens it will make.

## Consequences

- Old scores cannot be compared with new ones. The duplicate Asks that dev gold Notes listed beside the matching Commitments are removed, because one-to-one matching would count a correct Note as missing them.
- `DraftItem` carries the Evidence quote so grounding can check it.
- A judged run costs more and is no longer deterministic. Record and replay (cassettes) keep CI offline and deterministic.
- At about 50 dev fixtures, only large differences are detectable. Real decisions still come from golden runs (ADR-0008).
