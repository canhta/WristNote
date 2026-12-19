# OpenAI spend: where Eval's money goes and how to cut it

Checked 2026-12-19 against primary sources (OpenAI docs, Apple docs, peer-reviewed papers) and this repo's own Eval records. No API call was made for this note. Figures marked **estimate** are worked out here from the records; **UNVERIFIED** means no primary source was found.

## Sources

- [C1] Flex processing: https://developers.openai.com/api/docs/guides/flex-processing
- [C2] Pricing (Standard, Flex and Batch tables; audio): https://developers.openai.com/api/docs/pricing
- [C3] Prompt caching: https://developers.openai.com/api/docs/guides/prompt-caching
- [C4] Deployment checklist, "Optimize prompt caching": https://developers.openai.com/api/docs/guides/deployment-checklist
- [C5] GPT-6 Luna model page: https://developers.openai.com/api/docs/models/gpt-6-luna
- [C6] Batch API: https://developers.openai.com/api/docs/guides/batch
- [C7] Reasoning guide (reasoning tokens billed as output; `max_output_tokens`): https://developers.openai.com/api/docs/guides/reasoning
- [C8] Latency optimization, "Generate fewer tokens": https://developers.openai.com/api/docs/guides/latency-optimization
- [C9] Structured outputs: https://developers.openai.com/api/docs/guides/structured-outputs
- [C10] Speech to text (streaming a completed recording): https://developers.openai.com/api/docs/guides/speech-to-text
- [C11] gpt-live-transcribe model page: https://developers.openai.com/api/docs/models/gpt-live-transcribe
- [P1] Zheng et al., "Judging LLM-as-a-Judge with MT-Bench and Chatbot Arena", NeurIPS 2023: https://arxiv.org/abs/2306.05685
- [P2] Thakur et al., "Judging the Judges: Evaluating Alignment and Vulnerabilities in LLMs-as-Judges", GEM² workshop at ACL 2025, pp. 404–430: https://arxiv.org/abs/2406.12624
- [P3] Bavaresco et al., "LLMs instead of Human Judges? A Large Scale Empirical Study across 20 NLP Evaluation Tasks", ACL 2025: https://arxiv.org/abs/2406.18403
- [P4] Zhu, Wang, Wang, "JudgeLM: Fine-tuned Large Language Models are Scalable Judges", ICLR 2025: https://arxiv.org/abs/2310.17631
- [P5] Jung, Brahman, Choi, "Trust or Escalate: LLM Judges with Provable Guarantees for Human Agreement", ICLR 2025 (oral): https://proceedings.iclr.cc/paper_files/paper/2025/hash/08dabd5345b37fffcbe335bd578b15a0-Abstract-Conference.html
- [P6] Chen, Zaharia, Zou, "FrugalGPT", TMLR 2024: https://mlanthology.org/tmlr/2024/chen2024tmlr-frugalgpt
- [P7] Tam et al., "Let Me Speak Freely? A Study on the Impact of Format Restrictions on Performance of LLMs", EMNLP 2024 Industry Track: https://aclanthology.org/2024.emnlp-industry.91/
- [P8] Miller 2024, "Adding Error Bars to Evals" (arXiv; already the basis of ADR-0009, cited as [E5] in eval-methodology.md): https://arxiv.org/abs/2411.00640
- [P9] Johari, Koomen, Pekelis, Walsh, "Always Valid Inference: Continuous Monitoring of A/B Tests", Operations Research 70(3), 2022, doi:10.1287/opre.2021.2135
- [P10] Deng, Xu, Kohavi, Walker, "Improving the Sensitivity of Online Controlled Experiments by Utilizing Pre-Experiment Data" (CUPED), WSDM 2013, doi:10.1145/2433396.2433413
- [P11] Angelopoulos et al., "Prediction-Powered Inference", Science 382:669–674, 2023, doi:10.1126/science.adi6000
- [A1] Apple facts already cited in `docs/research/apple-only-path.md` (SpeechTranscriber platforms and locales, Foundation Models context window, languages, rate limits)
- [R1] Eval records in `Eval/Results/`: `golden-20261218T155956Z` (live), `golden-20261218T141953Z` (reference transcript), `baseline-dev-20261215`, `dev-compare-20261218T161721Z`, `apple-engine-dev-20261219`

## Facts already established (not re-checked)

- Flex (`service_tier: "flex"`) is priced at Batch rates, 50% of Standard; slower; a `429 Resource Unavailable` is not charged; it is for Responses and Chat Completions only [C1][C2]. The Flex table lists `gpt-6-luna` at $0.05 / $0.005 cached / $0.25 output per 1M [C2].
- Batch is also 50% with a 24 h window; `gpt-transcribe` is not on Batch [C6].
- `gpt-transcribe` is $0.0045 per audio minute; `gpt-6-luna` Standard is $0.10 in / $0.01 cached / $0.125 cache write / $0.50 out per 1M [C2][C5].

## 1. Where the money goes now

From the operations section of each record [R1] (list-price estimates):

| Run | Engine cost | Judge cost | Split (estimate) |
|---|---|---|---|
| Golden, live transcription, 70 fixtures × 3 runs | $2.93 | $0.29 | transcription ≈ $2.86 (89%), judge 9%, extraction ≈ $0.07 (2%) |
| Golden, reference transcript, 70 × 3 | $0.07 | $0.18 | judge 71%, extraction 29% |
| Dev baseline, replayed transcription, 52 × 3 | $1.78 (of which ≈ $1.73 is the *recorded* transcription, not paid again) | $0.14 | paid: judge ≈ 75%, extraction ≈ 25% |

So:
- **A live run is a transcription bill.** Transcription is about 89% of it, and Eval pays it once per run per system. The live golden record shows WER run SD 0.1% and SyER run SD 0.4% [R1]: `gpt-transcribe` returns nearly the same text each time, so runs 2 and 3 buy almost no information about transcription. `eval compare` builds each side's stages separately (`CompareCommand.swift`), so a compare that differs only in extraction transcribes the same audio 6 times.
- **A replay or reference run is a judge bill.** The judge costs 2–3× the extraction it scores.
- **Extraction tokens hardly matter.** Extraction costs about $0.005–0.007 per Recording hour against $0.27 for transcription [R1][extraction-model-decision.md].

## 2. A cheaper judge

- **There is no cheaper OpenAI judge.** The judge is already `gpt-6-luna` (`ModelConfiguration.judge`), the cheapest text model in OpenAI's Standard table [C2]. It passed the held-out gate at 98.8% accuracy, kappa 0.974 [R1], well above 0.9 / 0.8.
- **What the papers say about size.** A strong judge agrees with humans at over 80%, about the human-human rate [P1]. Across 20 tasks, agreement "varies substantially across models and datasets", and LLMs "should be carefully validated against human judgments" [P3]. Only the best and largest judges reached reasonable alignment on an exam-grading task, although smaller judges ranked systems reasonably well, and percent agreement alone hides disagreement [P2]. Fine-tuned 7B–33B judges agree with their GPT-4 teacher over 90% [P4], which is agreement with a model, not with people. The common thread: size is not the test, calibration on your own labelled pairs is. Our gate is that test.
- **Cascades.** Start with a cheap judge and escalate only the pairs it is unsure of. [P5] guarantees a chosen human-agreement level this way (Mistral-7B covering almost 80% of cases at over 80% guaranteed agreement, where GPT-4 alone rarely reached 80%). [P6] reports up to 98% cost cut at GPT-4 quality with LLM cascades. For us the free first stage is the keyword rule, which already drops pairs that share no content word (`JudgedScoring.swift`). Trusting it to *accept* pairs as well would need the threshold calibrated as [P5] does, because the judge exists to catch the near-misses keywords let through.
- **A free judge to try: Apple Foundation Models on the Mac.** The judge's job (two short Items, one yes/no) fits easily in the on-device 4,096-token window [A1], on-device use is unlimited [A1], and Vietnamese is an Apple Intelligence language [A1]. Apple's writing lost badly to OpenAI on dev (Item F1 29.6% vs 64.9%) [R1], but a same-or-not decision is a different, easier task. Only the held-out gate can say whether it reaches 0.9 / 0.8 with no language under 0.85: **UNVERIFIED**, free to measure.
- **Short outputs.** The judge writes a one-sentence reason before its verdict, following [P1] and OpenAI's advice to reason before scoring (eval-methodology.md §2). Output costs 5× input [C5], so dropping the reason would save roughly a third of judge spend (**estimate**: ≈ 400 input and ≈ 40 output tokens per call). Format restrictions measurably hurt LLM reasoning, more so the stricter they are [P7]. Not worth it: the gate would have to be re-passed, for about 3% of a live run.
- **Caching the judge prompt does not work.** Caching needs a prefix of at least 1,024 visible tokens on GPT-5.6 and later [C3]. `judge-item.v2` is 1.3 KB, about 350 tokens.
- **Caching the verdicts does.** Eval asks the judge again for every pair in every run and on both compare sides; nothing memoises a live verdict. With near-deterministic extraction (Item F1 run SD 1.0% on golden [R1]), many (gold, predicted) pairs repeat word for word across runs. A memo keyed on judge model, prompt version and both texts returns the same verdict the judge would most likely give. Measured after #105 (see "Measured saving" below): 75% of verdicts came from the cache on a repeated dev run.

## 3. Statistics: the same decision for less

- **Runs per fixture.** [P8]: the variance of a fixture's score is ω² (between fixtures) + σ²/K (within a fixture, over K runs). From the live golden record, Item F1 has run SD 1.0% over 70 fixtures, so σ ≈ 8 points, against a 95% interval of ±6.3 points, so ω ≈ 26 points (**estimate**, assuming fixtures independent). Going from K = 3 to K = 1 then widens the interval by about 3%, for a third of the per-run cost. On dev screening, `--runs 1` is the better buy. On golden keep 3 (ADR-0009): once transcription is paid only once (item 1 below), the other two runs cost only extraction and judging, a few cents. A paired compare has smaller ω² for the difference, so within-fixture noise weighs more there; check the difference's spread in a record before cutting K on compares.
- **Paired design** is already in place and is the biggest variance cut available: the fixture effect cancels in the per-fixture difference ([P8], ADR-0009). CUPED [P10] is the same idea with a covariate; for us the natural covariate is the free keyword-rule score of the same Note.
- **Judge a subset, correct with the free score.** Prediction-powered inference [P11] gives valid confidence intervals from many cheap predictions (keyword-rule matches on every pair) plus a smaller set of expensive labels (judge verdicts on a random subset); the better the cheap predictions agree, the tighter the interval. The saving depends on keyword-judge agreement on our pairs, which is **UNVERIFIED**. It changes the golden statistics, so it needs an ADR-0009 change.
- **Early stopping.** Peeking at an ordinary bootstrap interval and stopping when it excludes zero inflates false wins; "always valid" sequential intervals stay valid whenever you stop [P9]. They would end a compare early when the gap is large. Worth it only if compares get much bigger: at 70 fixtures the saving is small, and every golden run must still be recorded (ADR-0008).
- **Stratified sampling.** `--sample` with `--filter` already picks dev fixtures by kind, language and condition. A small stratified dev sample at K = 1 is a fair screen before a full run; it decides nothing.

## 4. Free on-device stand-ins on the Mac

- **SpeechTranscriber** runs on macOS 26 and later, with locales downloaded on demand; Vietnamese and mixed EN/VI support is **UNVERIFIED** in Apple's docs [A1]. On dev it was much worse than `gpt-transcribe`: WER +13.7 points, SyER (vi) +26.6 points, entity recall −26.9 points, all intervals excluding zero [R1]. It cannot stand in for a transcription decision.
- **Foundation Models** on the Mac had a 4,096-token context in our run [R1]; Apple documents 4,096 per session on iOS 26 and a runtime `contextSize` from 27 [A1]. Apple writing scored about 35 points lower Item F1 than OpenAI writing on the same reference transcripts [R1], and it uses its own prompt (`apple-note-extraction.v1`). It is **not a pre-filter for OpenAI prompt or model changes**: a change that helps one model says little about the other.
- What *is* free already: the cassette regression test (`swift test --package-path Eval`) replays recorded responses and judge verdicts at no cost. Use it, and the Apple judge candidate above, before paying.

## 5. Fewer tokens per Note extraction

- Reasoning effort is already `none`; reasoning tokens are billed as output [C7].
- `max_output_tokens` caps reasoning and visible output; a low cap returns `incomplete`, possibly after billing input and reasoning [C7][C8]. As a guard against a runaway reply it costs nothing; as a saving it is nil at effort none.
- A new schema adds latency on its first request only [C9]. Whether the schema's tokens are billed as input is **UNVERIFIED**.
- Prompt length: `note-extraction.v3` is 5.1 KB and v4 10.6 KB, about 1,400 more input tokens, or $0.00014 per call at Luna's input price [C5]. Not a cost lever.
- **Prompt caching on Luna needs care.** On GPT-5.6 and later, the implicit breakpoint sits at the end of the latest message, a cache write costs 1.25× input, and a shared prefix followed by a changing suffix is not reused unless an explicit `prompt_cache_breakpoint` follows the stable part [C3][C4]. Our extraction request is instructions (≈ 1,250 tokens, over the 1,024 minimum) plus a transcript that changes per Recording. So each request may pay a 1.25× write on content that is never read again; OpenAI says to log `cached_tokens` and `cache_write_tokens` and compare [C4]. In Eval the same transcript repeats across runs (replay or reference), and a whole golden reference run took 16 minutes [R1], inside the 30-minute default lifetime [C3], so runs 2 and 3 may already be reading from cache. `ModelConfiguration.cost(of:)` prices a write as uncached input, which understates it by 25%. All of this moves at most a few per cent of extraction cost, which is itself about 2% of a live run.

## 6. For the app later: live vs file transcription

| Option | Price | 600 audio min/month |
|---|---|---|
| `gpt-transcribe`, file (today) | $0.0045 / min [C2] | $2.70 |
| `gpt-live-transcribe` or `gpt-realtime-whisper`, live | $0.017 / min [C2][C11] | $10.20 |
| SpeechTranscriber on iPhone | free, but far less accurate on our dev set [R1] | $0 |

- Live transcription costs 3.8× file transcription. The Watch records and the iPhone transcribes after the fact, so nothing in the product needs it.
- `gpt-transcribe` can stream a completed recording (`stream=true`, `transcript.text.delta` events) [C10], which gives early text without the live price. That streaming bills at the file rate is implied by the single per-minute price [C2] but not stated: **UNVERIFIED**. The price of `gpt-transcribe` inside a Realtime transcription session is also **UNVERIFIED**.
- In the app, extraction is about 2% of a Note's cost, so Flex there would save about 1% and add delay for the Wearer. Not worth it.

## Ranked savings for this project

Percentages are of a live golden run (3 runs, $3.22 in [R1]) unless stated; all are **estimates**.

1. **Transcribe each fixture once per transcription setting and reuse it across runs and across both sides of a compare** (an in-memory memo during the run; never a golden cassette, ADR-0008). Saves about 60% of a live golden run and about 75% of a live golden compare whose sides share transcription settings. Quality cost: none measurable (WER run SD 0.1%). Effort: small, in Eval.
2. **Flex for Eval's judge and extraction calls.** Saves 50% of every replay or reference run (most dev and decision work), about 5% of a live run today and about 25% after item 1. Cost: slower runs, occasional uncharged 429s to retry, and latency figures that no longer describe the app, so report latency only from Standard runs. Effort: small (a `service_tier` on Eval's requests).
3. **Memoise judge verdicts within a run or compare.** Saves an unmeasured share of judge spend, plausibly a third to a half, which is up to about 35% of a replay run. Quality cost: none if keyed on judge model, prompt version and both texts. Effort: small; measure the hit rate first.
4. **`--runs 1` for dev screening, 3 for decisions.** Saves two thirds of a dev run's paid cost. Intervals widen about 3% (estimated from golden). Effort: none.
5. **Try Apple Foundation Models as the judge, through the held-out gate.** Saves up to 100% of judge spend (≈ 9% of a live run, ≈ 70% of a reference run) if it passes; nothing if it fails. Effort: medium (a Judge adapter in Eval). Quality is decided by the gate, so the risk is only the effort.
6. **Prompt-cache hygiene for Luna** (explicit breakpoint after the instructions or explicit-only mode; price cache writes in `cost(of:)`). Saves under 1% of a live run. Effort: small. Mainly fixes the cost estimate.
7. **Prediction-powered inference or sequential stopping.** Could cut judge calls or fixtures in a compare by a large but unmeasured share. Cost: an ADR-0009 change, and easy to get the statistics wrong. Effort: high. Revisit only if the golden set grows well past 70 fixtures.
8. **Shorter judge or extraction outputs** (no reason field, tight `max_output_tokens`, shorter prompts). Saves about 3% at most. Cost: risks judge accuracy [P7] and a new gate pass. Not recommended.

## Measured saving (#105, 2026-12-19)

Three dev runs, `--sample 4 --runs 1`, live transcription (35.2 audio minutes, $0.158 at $0.0045/min, the same in every run), one after another. Figures are each report's `OpenAI cost` line; "text" is that minus transcription.

| Run | Flags | Text calls | Verdict hits | Paid | Standard | Text paid |
|---|---|---|---|---|---|---|
| A | `--standard --fresh` | 344 | 0 of 336 | $0.184 | $0.184 | $0.026 |
| B | defaults | 93 (Flex) | 255 of 340 (75.0%) | $0.164 | $0.171 | $0.006 |
| C | defaults | 91 (Flex) | 257 of 340 (75.6%) | $0.164 | $0.169 | $0.005 |

- Text calls cost 79% less (A to C): the verdict cache removes about three quarters of judge calls, and Flex halves the rest. B already reads A's verdicts: `--fresh` skips reads but still writes.
- The run total falls only 11% because one run pays transcription once either way; reuse across runs and compare sides is where transcription is saved.
- Flex made a run slower (0.7 min Standard, 1.9–2.0 min Flex) with no 429 retries. Scores stayed within their intervals.

