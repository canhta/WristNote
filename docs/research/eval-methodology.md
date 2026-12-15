# Eval methodology: what the sources say

Checked 2026-12-15 against primary sources (papers, official docs and corpus pages). It backs ADR-0009 and the Strong Eval epic (#53). A claim marked **UNVERIFIED** has no primary source yet.

## Sources

- [E1] OpenAI, Evaluation best practices: https://developers.openai.com/api/docs/guides/evaluation-best-practices
- [E2] Zheng et al. 2023, "Judging LLM-as-a-Judge with MT-Bench and Chatbot Arena", NeurIPS 2023: https://arxiv.org/abs/2306.05685
- [E3] Wang et al. 2023, "Large Language Models are not Fair Evaluators", ACL 2024: https://arxiv.org/abs/2305.17926
- [E4] Panickssery, Bowman, Feng 2024, "LLM Evaluators Recognize and Favor Their Own Generations", NeurIPS 2024: https://arxiv.org/abs/2404.13076
- [E5] Miller 2024, "Adding Error Bars to Evals: A Statistical Approach to Language Model Evaluations": https://arxiv.org/abs/2411.00640
- [E6] Koehn 2004, "Statistical Significance Tests for Machine Translation Evaluation", EMNLP 2004: https://aclanthology.org/W04-3250/
- [E7] Bisani and Ney 2004, "Bootstrap Estimates for Confidence Intervals in ASR Performance Evaluation", ICASSP 2004, doi:10.1109/ICASSP.2004.1326009
- [E8] Purver, Ehlen, Niekrasz 2006, "Detecting Action Items in Multi-party Meetings: Annotation and Initial Experiments", MLMI 2006: https://sri.com/publication/speech-natural-language-pubs/detecting-action-items-in-multi-party-meetings-annotation-and-initial-experiments
- [E9] Purver et al. 2007, "Detecting and Summarizing Action Items in Multi-Party Dialogue", SIGdial 2007: https://aclanthology.org/2007.sigdial-1.4
- [E10] Zhong et al. 2021, "QMSum: A New Benchmark for Query-based Multi-domain Meeting Summarization", NAACL 2021: https://arxiv.org/abs/2104.05938
- [E11] Wang, Cho, Lewis 2020, "Asking and Answering Questions to Evaluate the Factual Consistency of Summaries" (QAGS), ACL 2020: https://arxiv.org/abs/2004.04228
- [E12] Nguyen et al. 2024, "PhoWhisper: Automatic Speech Recognition for Vietnamese": https://arxiv.org/abs/2406.02555
- [E13] VLSP 2021 ASR task, reported in VNU J. Comp. Sci. & Comm. Eng. (scored by syllable error rate because Vietnamese spaces separate syllables): https://jcsce.vnu.edu.vn/index.php/jcsce/article/view/356/133
- [E14] Conneau et al. 2022, "FLEURS: Few-shot Learning Evaluation of Universal Representations of Speech", SLT 2022: https://arxiv.org/abs/2205.12446
- [E15] AMI corpus download and licence: https://groups.inf.ed.ac.uk/ami/download , https://groups.inf.ed.ac.uk/ami/corpus/license.shtml , annotations: https://groups.inf.ed.ac.uk/ami/corpus/annotation.shtml
- [E16] Mozilla Common Voice FAQ and Data Collective listing (Vietnamese, CC0-1.0): https://commonvoice.mozilla.org/en/faq , https://datacollective.mozillafoundation.org/datasets
- [E17] FLEURS dataset card and licence answer: https://huggingface.co/datasets/google/fleurs , https://huggingface.co/datasets/google/fleurs/discussions/2
- [E18] VIVOS on Zenodo: https://zenodo.org/records/7068130
- [E19] Cohen 1960, "A Coefficient of Agreement for Nominal Scales", Educational and Psychological Measurement 20(1)
- [E20] Unicode Standard Annex #15, Unicode Normalization Forms: https://unicode.org/reports/tr15/
- [E21] OpenAI model and price facts: docs/research/openai-audio-models.md ([S7] Astra, [S8] Sol)

## 1. How OpenAI says to build an eval [E1]

- Process: "Define eval objective", "Collect dataset", "Define eval metrics", "Run and compare evals", "Continuously evaluate". Also "Evaluate early and often".
- Data: include "typical cases, edge cases, and adversarial cases". Synthetic, human-curated and production data are all listed sources.
- Anti-patterns it names: "Overly generic metrics", "Biased design" (a dataset unlike real traffic), "Vibe-based evals", and "Ignoring human feedback" (automated metrics never calibrated against human labels).
- Continuous evaluation: "run evals on every change ... and grow the eval set over time".

For WristNote: score each stage with its own metric, not one generic number. Pair synthetic dev fixtures with real speech. Add adversarial cases (prompt injection, hypotheticals). Calibrate the judge against labels. Re-score in CI on every change, using record and replay.

## 2. LLM as judge: biases and calibration

- **Agreement.** A strong judge agrees with human preferences at over 80%, about the rate humans agree with each other [E2].
- **Biases** [E2]:
  - position bias
  - verbosity bias
  - self-enhancement bias
  - limited reasoning on maths and logic
- **Position bias can flip results.** Swapping the order of two answers changed the verdict often enough that one model "beat" another on 66 of 80 queries [E3]. Fixes [E3]:
  - reason before the verdict (Multiple Evidence Calibration)
  - average both orders (Balanced Position Calibration)
  - check against humans
- **Self-preference.** GPT-4 and others score their own outputs higher than other models' or humans'. The bias grows with how well a model recognises its own text, and the authors argue the link is causal [E4]. A judge must not be one of the candidates it judges.
- **OpenAI's advice** [E1]:
  - "Use pairwise comparison or pass/fail for more reliability".
  - "Control for response lengths".
  - "Add reasoning and chain-of-thought as reasoning before scoring".
  - "Use human feedback to calibrate automated scoring".
  - Scale up only once the judge "consistently agrees with human annotations".
  - "Use the most capable model to grade if you can".
- **Cohen's kappa** measures agreement corrected for chance on nominal labels: κ = (p_o − p_e)/(1 − p_e) [E19]. Plain accuracy on a skewed label set looks better than the agreement really is, so we report both.

For WristNote:
- The judge answers one pass/fail question: is this predicted Item the same Item as this gold Item? It returns a short reason and no score scale.
- The two Items are shown in random order, because neither is "the answer" to a position-biased reader.
- The judge is not one of the extraction candidates.
- The judge is calibrated on pairs whose answer is known by construction.

## 3. Transcription metrics

- **WER** = (substitutions + deletions + insertions) / reference words, from a minimum edit-distance alignment. ASR results are reported this way, for example in PhoWhisper [E12] and FLEURS [E14].
- **Vietnamese** writing puts a space between syllables, not words. The VLSP 2021 ASR task therefore scored a syllable error rate (SyER) instead of WER [E13]. Whitespace tokens in Vietnamese are syllables, so a "WER" on Vietnamese text is in fact a syllable error rate. PhoWhisper reports Vietnamese WER computed on these tokens [E12].
- **Tones** are written as diacritics. A tone error changes the syllable (and the word), so the diacritic-sensitive SyER is the honest score. A **folded** SyER, with diacritics and case removed, isolates tone and diacritic errors from errors in the syllables themselves: the gap between the two is the tone and diacritic error. No VLSP or PhoWhisper source publishes a folded score; this split is our own design.
- **Normalisation.** Vietnamese text can be written precomposed or decomposed. Both sides must be put in the same Unicode normal form (NFC) before comparing [E20]. Case and punctuation are removed before alignment. `đ` is a letter of its own and folds to `d` only in the folded score; `TextMatching.folded` already does this.
- **Uncertainty.** Confidence intervals on WER are wide, and most improvements reported in the ASR literature are smaller than the standard error of the WER estimate [E7]. Resampling by speaker gives wider intervals than resampling by sentence [E7]. We resample by Recording, our natural cluster.
- **Entities.** Not every word matters equally to a note taker: a wrong name, number or date costs more than a wrong filler word. Key-entity recall checks those words alone. It is our own design, in the spirit of ending "Overly generic metrics" [E1].

## 4. Action items and meeting summaries

- **Action items** in multi-party meetings were annotated on the ICSI corpus. The scheme marks the role each utterance plays in assigning an action item: the task description, the owner, the timeframe and the agreement [E8].
  - Detection then works in two steps: find the subdialogues where action items are proposed and agreed, then extract phrases that summarise them [E9].
  - So the parts we score are the task, the owner, the due date and whether it was agreed. A hypothetical or unagreed proposal is not an action item. This is why gold Notes list forbidden Items.
- **AMI.** The abstractive summaries in AMI carry an "ACTIONS" section, next to "ABSTRACT", "DECISIONS" and "PROBLEMS/ISSUES" [E15]. These are the official annotations a real-meeting gold Note can be built from.
- **QMSum** [E10]: 1,808 query-summary pairs over 232 meetings. It frames meeting summarisation as answering queries about the meeting, which is close to how a Wearer reads a Note ("what did I agree to?").
- **QAGS** [E11]: generate questions, answer them from the source and from the summary, and compare the answers. It correlates with human factual-consistency judgements better than the metrics it was compared with. It is also interpretable: the failing questions show what is wrong. It held up across question-generation and question-answering quality and across the number of questions.
  - Our QAG check works the other way round. The questions and answers are written with the gold Note, the Note under test answers them, and the judge checks each answer. It measures whether the Note carries the facts the Wearer needs.

## 5. Statistics: confidence intervals and paired comparison

- Report the standard error or confidence interval with every eval score [E5].
- When questions come in related groups, use clustered standard errors. They can be "over 3X larger than naive standard errors" [E5]. For WristNote the cluster is the Recording: Items in one Recording share audio, a transcript and one Engine call.
- **Compare two systems on paired, per-question differences**: "We therefore recommend using the paired version of the standard error estimate wherever practicable" [E5].
- **Paired bootstrap resampling** [E6]: resample test items with replacement, recompute both systems' scores on the same resample, and count how often one wins. It is the standard significance test in MT, and SacreBLEU implements it. Bisani and Ney apply the bootstrap to ASR confidence intervals [E7].
- **Power and minimum detectable difference** [E5]:
  - δ = (z_{α/2} + z_β) · sqrt((ω² + σ²_A/K_A + σ²_B/K_B) / n)
  - n is the number of questions (for us, fixtures), K the samples per question (runs), ω² the variance between questions, and σ² the variance within a question.
  - Miller suggests about 1,000 questions to resolve a 3-point difference. A 40-fixture set will resolve only large differences, so the report prints the minimum detectable difference.
- **Repeated runs.** Resampling answers K times shrinks the variance within a question, by up to 2/3 [E5]. Never lower the sampling temperature just to make scores less variable [E5]. This backs `--runs N`, default 3 for decisions.

## 6. Real speech corpora and licences

Only CC0 or CC BY material may be committed. Attribution goes in `Eval/Fixtures/ATTRIBUTION.md`.

| Corpus | Content | Licence | Allowed | Source |
|---|---|---|---|---|
| AMI Meeting Corpus | ~100 h of real English meetings, transcripts, abstractive summaries with ACTIONS | CC BY 4.0 for "all of the signals and transcription, and some of the annotations". The manual annotations release (v1.6.2) is listed "license altered to CC BY 4.0". DOME and social-role annotations have no licence stated: not used | **Yes** (signals, transcripts, manual annotations), with attribution | [E15] |
| ICSI Meeting Corpus | Real English meetings; action-item annotations from [E8] | CC BY 4.0 per the AMI/ICSI site; the action-item annotations are a separate SRI release, licence **UNVERIFIED** | Audio and transcripts yes; action-item annotations no until verified | [E15] |
| Mozilla Common Voice, Vietnamese | Read sentences, crowd-sourced | CC0-1.0 (Data Collective listing for Scripted Speech 24.0 and 25.0, Vietnamese). Sentences are public domain [E16] | **Yes** | [E16] |
| FLEURS (vi_vn, en_us) | Read FLoRes sentences, ~12 h per language | CC BY 4.0 (dataset card; confirmed by a Google org member) | **Yes**, with attribution | [E14][E17] |
| VIVOS | 15 h of Vietnamese read speech | CC BY-NC-SA 4.0, "for academic purposes" (one SEACrowd mirror says CC BY-SA; the original says NC) | **No**: non-commercial | [E18] |

Read speech (Common Voice, FLEURS) tests Vietnamese transcription and the SyER. It carries no action items, so it scores transcription only. AMI is the real-meeting source for Item extraction.

## 7. Judge model

- OpenAI recommends the most capable model as judge [E1]. [E4] warns against a judge judging its own family's output.
- The extraction candidates are `gpt-5.4-mini`, `gpt-6-luna` and `gpt-5.6-luna`. `gpt-6.3-astra` drafts the gold Notes (`ModelConfiguration.goldDrafting`).
- `gpt-6.2-sol` is "Our go-to model for everyday work". It supports structured outputs on `v1/responses` and costs $2.00 / $0.10 / $10.00 per 1M input / cached / output tokens [E21 S8].
- Sol is a candidate for none of those roles and is a quarter of Astra's price. That keeps a dev run with the judge on under the ~$2 budget.
- The calibration gate decides whether it is good enough. If Sol fails the gate, the next choice is Astra, at about 4× the judge cost. That change would be recorded in ADR-0009.
- Result, 2026-12-15: Sol passed the gate on the held-out split (ADR-0009, #68): 240 pairs, accuracy 98.3% [96.2%, 99.6%], kappa 0.965 [0.925, 0.992], with `judge-item.v2`. Its 100% on the tuning split, which the prompt was tuned on, is not the gate's measure.

### Update, 2026-12-15: the judge while the OpenAI balance is empty

- The judge is now `gpt-6-luna`, which is also the app's extraction model: OpenCode Go serves it and not Sol. [E4] says a judge favours its own output, so this is only acceptable for a paired comparison of two systems on the same extraction model, where the favour is the same on both sides and cancels in the difference. Absolute scores may be optimistic and a comparison across extraction models needs a judge that is none of them (ADR-0009).
- It passed the held-out gate (accuracy 98.8%, kappa 0.974, no language group under 98.3%), recorded in ADR-0009.
