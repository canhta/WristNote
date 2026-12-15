# OpenAI audio models: verification of spec claims

Checked 2026-12-14 against primary sources only. OpenAI's API docs now live at
`developers.openai.com/api/docs/...`. The old `platform.openai.com/docs/...` URLs
return 301 redirects there.

Legend: **CONFIRMED**, **PARTLY CONFIRMED** (correct, but with a caveat that matters),
**FALSE**, **UNVERIFIED** (no primary source found).

## Sources

- [S1] Deprecations: https://developers.openai.com/api/docs/deprecations
- [S2] Pricing: https://developers.openai.com/api/docs/pricing
- [S3] Speech-to-text guide: https://developers.openai.com/api/docs/guides/speech-to-text
- [S4] gpt-transcribe model page: https://developers.openai.com/api/docs/models/gpt-transcribe
- [S5] Transcriptions API reference: https://developers.openai.com/api/reference/resources/audio/subresources/transcriptions/methods/create
- [S6] Audio understanding guide: https://developers.openai.com/api/docs/guides/audio-understanding
- [S7] GPT-6.3 Astra model page: https://developers.openai.com/api/docs/models/gpt-6.3-astra
- [S8] GPT-6.2 Sol model page: https://developers.openai.com/api/docs/models/gpt-6.2-sol
- [S9] gpt-5.4-mini model page: https://developers.openai.com/api/docs/models/gpt-5.4-mini
- [S10] GPT-6.1 Terra model page: https://developers.openai.com/api/docs/models/gpt-6.1-terra
- [S11] Structured outputs guide: https://developers.openai.com/api/docs/guides/structured-outputs
- [S12] Data controls ("Your data"): https://developers.openai.com/api/docs/guides/your-data
- [S13] openai-python transcription params: https://github.com/openai/openai-python/blob/main/src/openai/types/audio/transcription_create_params.py
- [S14] openai-python AudioModel: https://github.com/openai/openai-python/blob/main/src/openai/types/audio_model.py
- [S15] Whisper README and per-language WER chart: https://github.com/openai/whisper#available-models-and-languages
- [S16] Whisper tokenizer language list: https://github.com/openai/whisper/blob/main/whisper/tokenizer.py
- [S17] gpt-live-transcribe model page: https://developers.openai.com/api/docs/models/gpt-live-transcribe
- [S18] GPT-6 Luna model page: https://developers.openai.com/api/docs/models/gpt-6-luna
- [S19] GPT-5.6 Luna model page: https://developers.openai.com/api/docs/models/gpt-5.6-luna
- [S20] Using GPT-5.6 (reasoning effort guidance): https://developers.openai.com/api/docs/guides/latest-model/gpt-5.6
- [S21] GPT-5.6 announcement (price update of 2026-07-30): https://openai.com/index/gpt-5-6/
- [S22] Models overview: https://developers.openai.com/api/docs/models

## Claim 1: legacy transcription models and translations shut down on 2027-02-26. CONFIRMED

[S1] lists every item below with notice date 2026-08-26 and shutdown date 2027-02-26:

| Item | Replacement [S1] |
|---|---|
| `whisper-1` | `gpt-live-transcribe` or `gpt-transcribe` |
| `gpt-4o-transcribe` | `gpt-live-transcribe` or `gpt-transcribe` |
| `gpt-4o-mini-transcribe` (incl. `-2025-12-15`) | `gpt-live-transcribe` or `gpt-transcribe` |
| `gpt-4o-transcribe-diarize` | `gpt-live-transcribe` or `gpt-transcribe` |
| `/v1/audio/translations` | `/v1/realtime/translations` |

[S3] and the SDK [S14] give the same date ("Announced shutdown date: 2027-02-26").
Caveat: snapshot `gpt-4o-mini-transcribe-2025-03-20` shuts down earlier, on
**2027-01-20** [S1].

## Claim 2: `gpt-transcribe`. CONFIRMED; billing granularity UNVERIFIED

- Exists. It is the "recommended model for transcribing recorded speech in its original
  language" [S3]. Endpoints: `/v1/audio/transcriptions` and Realtime transcription
  sessions. It is not available in Responses, Chat Completions or Translation [S4].
- 25 MB limit: CONFIRMED. "Files can be up to 25 MB" [S3]. Formats: flac, mp3, mp4,
  mpeg, mpga, m4a, ogg, wav, webm [S3]. The model page itself states no size [S4].
- `prompt`, `keywords`, `languages`: CONFIRMED [S3][S5][S13].
  - `keywords`: "Words or phrases to guide transcription ... Supported by `gpt-transcribe`" [S13].
  - `languages`: "Possible languages of the input audio, in ISO-639-1 format" [S13], with
    the example `languages: ["en", "fr"]` [S3]. For `gpt-transcribe`, `languages`
    **replaces** `language`, so don't send both [S3].
  - Constraints: keep each keyword on one line, with no `<`, `>`, CR or LF. Otherwise
    "The API rejects the entire request". It also does so when `prompt` exceeds the
    length limit [S3].
- Keywords are hints: CONFIRMED. "Keywords are hints, not required output ... evaluate
  whether they improve accuracy without causing unspoken terms to appear" [S3].
- Price $0.0045/min: CONFIRMED [S2][S4]. No token or cached-input price is listed [S2].
- **Billing granularity: UNVERIFIED.** [S4] says only "per minute of transcription audio
  duration". The API response for duration-billed models has a usage object
  `{type: "duration", seconds: ...}` [S5], so duration is measured in seconds. No primary
  source says whether charges are prorated per second or rounded up per request or per
  minute. "Bills per second" appears only for GPT-Live voice sessions, not for
  transcription [S2]. Check against real usage or billing data before relying on it.

## Claim 3: GPT-6.3 Astra for audio understanding in Responses. CONFIRMED, with nuances

- Only model: CONFIRMED. "Only GPT-6.3 Astra currently supports audio understanding in
  the Responses API" [S6]. Its modalities include audio input with text output only [S7].
- 20 minutes: CONFIRMED. "Each recording can be up to 20 minutes long" [S6]. Other
  limits: uploaded file ≤ 100 MiB, inline data URL ≤ 50 MiB, ≤ 64 MiB of decoded audio
  per request [S6].
- 1,200 tokens/min: CONFIRMED **for billing only**. "OpenAI bills 20 input tokens per
  second, or 1,200 per minute. This count already includes the 2× audio multiplier"
  [S2][S6]. The audio uses only about **600 tokens of context** per minute [S2][S6].
- Prices: CONFIRMED at Standard, short-context rates. Audio input is $8.00/1M and cached
  audio input is $0.40/1M [S2]. Output is text at the model's $40/1M rate [S7].
  Caveat: above 272K input tokens, long-context rates of $16 input and $60 output apply
  [S2][S7]. Batch is half price [S7].

## Claim 4: text models and prices. CONFIRMED (Terra is a family, not one model)

| Model ID | Input | Cached | Output (per 1M, Standard, short ctx) | Source |
|---|---|---|---|---|
| `gpt-5.4-mini` | $0.75 | $0.075 | $4.50 | [S2][S9] |
| `gpt-6.2-sol` | $2.00 | $0.10 | $10.00 | [S2][S8] |
| `gpt-6.1-terra` | $1.00 | $0.05 | $5.00 | [S2][S10] |
| `gpt-5.6-terra` | $2.00 | $0.20 | $12.00 | [S2] |
| `gpt-6.3-astra` (text input) | $8.00 | $0.40 | $40.00 | [S2][S7] |

- "Terra" exists as a model family (`gpt-6.1-terra`, `gpt-5.6-terra`,
  `gpt-6.1-terra-healthcare`) [S2]. No model has the bare ID `terra`. The spec should
  name the exact ID.
- `gpt-6.2-sol` long-context rates (>272K input) are $4 input and $15 output [S2]. Its
  model page also lists cache writes at $2.50/1M [S8].
- `gpt-5.4-mini` has a 400K context window and a 272K maximum input [S9]. Related to the
  EU only: on 2026-11-18, OpenAI deprecated GPT-5.4 mini with EU data residency plus
  `service_tier: fast/priority`, with shutdown on 2027-01-11 [S1].
- None of these text models accepts audio input [S8][S9][S10].
- `gpt-6.3-astra` is OpenAI's top model, and it also takes text: "Input modalities: text,
  image, audio" [S7]. Its page calls it "Our flagship model for your hardest projects",
  and the models overview says "If you're not sure where to start, use GPT-6.3 Astra, our
  flagship model for complex reasoning and coding" [S22]. Sol is "Our go-to model for
  everyday work" [S8]. Astra lists `v1/responses` and structured outputs, accepts
  `reasoning.effort` `low` to `max` (not `none`), and has a 1,050,000-token context
  (922,000 max input) [S7]. Checked 2026-12-15. `ModelConfiguration.goldDrafting` uses
  it to draft gold Notes for #9 because it is none of the extraction candidates.

## Claim 5: Responses API structured output (JSON schema). CONFIRMED

- Each model page lists `v1/responses` as supported and "Structured outputs" as a
  supported feature: `gpt-5.4-mini` [S9], `gpt-6.2-sol` [S8], `gpt-6.1-terra` [S10]
  and `gpt-6.3-astra` [S7].
- Usage: `text: { format: { type: "json_schema", strict: true, schema: ... } }`. Apps
  must still handle refusals and incomplete responses, and some JSON Schema features
  are unsupported [S11].
- UNVERIFIED: whether structured output works when the input is audio. [S6] does not
  mention it. [S7] lists structured outputs as a model feature without restriction.

## Claim 4b: the Luna text models (checked 2026-12-15)

Luna is OpenAI's cheapest text tier. Two models carry the name, and both are on the API
[S18][S19]:

| Model ID | Input | Cached input | Output (per 1M, Standard) | Context | Max output | Source |
|---|---|---|---|---|---|---|
| `gpt-6-luna` | $0.10 | $0.01 | $0.50 | 1,050,000 (922,000 max input) | 128,000 | [S2][S18] |
| `gpt-5.6-luna` | $0.20 | $0.02 | $1.20 | 1,050,000 (922,000 max input) | 128,000 | [S2][S19] |

- Both pages list `v1/responses` as supported and "Structured outputs" as a supported
  feature, so `text.format` with `type: "json_schema"` and `strict: true` applies as in
  Claim 5 [S18][S19]. Neither accepts audio input: their input modalities are text and
  image [S18][S19].
- `reasoning.effort` takes `none`, `low`, `medium` (the default), `high`, `xhigh` and
  `max` on both [S18][S19]. [S20] says to start from the current setting and test it and
  one level lower; it names `none` as the latency baseline and `low` for latency-sensitive
  work. On the Responses API the parameter is `reasoning: { effort: "..." }` [S18].
- Prompts over 272K input tokens cost 2x input and 1.5x output for the whole request
  [S18][S19]. A Recording's transcript is far below that. `gpt-6-luna` cache writes
  are billed at $0.125/1M (1.25x input) [S18]; `ModelConfiguration.cost(of:)` prices
  uncached, cached and output tokens only, so a cache write is billed as uncached input.
- OpenAI cut `gpt-5.6-luna` by 80% on 2026-07-30 [S21]; the $0.20/$1.20 above are the
  current page values [S19]. `gpt-5.4-nano` has the same input price and
  $1.25 output, so Luna replaces it at the bottom of the range [S19].
- UNVERIFIED: whether Luna meets recall >= 90% and hallucination <= 3% on Commitment
  extraction, and whether `none` reasoning is enough for it. Only the Eval answers that
  (#20).

## Claim 6: zero data retention (ZDR)

- Eligibility: there are no public criteria. "These controls are subject to prior
  approval by OpenAI and acceptance of additional requirements" [S12]. Approved
  customers choose between Modified Abuse Monitoring and ZDR per organization or project.
  To apply, customers "get in touch with our sales team ... inquire about eligibility"
  [S12].
- Per-endpoint rows in [S12]:

| Endpoint | Default abuse-monitoring retention | ZDR eligible |
|---|---|---|
| `/v1/audio/transcriptions` | None | Yes |
| `/v1/audio/translations` | None | Yes |
| `/v1/responses` | 30 days | Yes, with limitations: `store` is forced false; audio output state is kept 1 h |
| `/v1/realtime` | 30 days | Yes |

- So ZDR does apply to the transcription endpoint. By default, [S12] already lists no
  abuse-monitoring retention for it. Audio sent to GPT-6.3 Astra goes through
  `/v1/responses`, which has 30-day default retention unless the organization has
  ZDR. Files uploaded for audio understanding should be deleted after use [S6].

## Speaker diarization

- The only diarization model is `gpt-4o-transcribe-diarize`, which is **deprecated** and
  shuts down on 2027-02-26 [S1][S3]. It returns `response_format: diarized_json` with
  `speaker`, `start` and `end` [S3]. It accepts up to 4 known speakers through 2–10 s
  reference clips [S3][S13]. It does not support `prompt` [S3][S5]. Audio over 30 s
  needs `chunking_strategy` [S5]. It is not available in Realtime sessions [S3].
- `gpt-transcribe` [S4] and `gpt-live-transcribe` [S17] do not list diarization.
  **After 2027-02-26, no documented OpenAI transcription model offers speaker
  diarization.** Plan for in-house diarization or another provider, or test whether
  GPT-6.3 Astra can label speakers through prompting. That last option is UNVERIFIED;
  nothing documents it.

## Vietnamese and Vietnamese-English code-switching

- `gpt-transcribe`: accepts ISO 639-1 codes in `languages` [S3][S13], and `vi` is a
  valid ISO 639-1 code. However, "The API rejects unsupported ... language codes" [S3],
  and no published language list confirms `vi`. **UNVERIFIED that `vi` is accepted**,
  so test `languages: ["en","vi"]` directly.
- Code-switching: the gpt-transcribe model page says language hints improve
  "multilingual audio, and code-switching" [S4]. OpenAI publishes no Vietnamese-specific
  or Vietnamese-English accuracy figures: UNVERIFIED.
- Whisper (deprecated): Vietnamese is in the language list (`"vi": "vietnamese"`) [S16].
  On the FLEURS dataset, Whisper large-v3 has a Vietnamese WER of **8.6%** [S15 chart].
  "Whisper's performance varies widely depending on the language" [S15]. The open-source
  large-v3 is not identical to the `whisper-1` API model, so treat this as indicative
  only.

## Cost: 600 audio minutes per month (verified prices only)

| Option | Calculation | Monthly cost |
|---|---|---|
| **`gpt-transcribe`** (recommended, not deprecated) | 600 × $0.0045 | **$2.70** |
| GPT-6.3 Astra audio understanding (audio input only) | 600 × 1,200 = 720,000 tokens × $8/1M | $5.76 + output tokens at $40/1M |
| `gpt-4o-mini-transcribe` (until 2027-02-26) | 600 × $0.003 | $1.80 |
| `whisper-1`, `gpt-4o-transcribe`, `-diarize` (until 2027-02-26) | 600 × $0.006 | $3.60 |

These figures assume each recording is billed for its exact duration. If OpenAI rounds
each request up to a whole minute (UNVERIFIED, see Claim 2), the real cost of many short
clips will be higher.
