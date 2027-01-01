# Engines and Destinations sit behind seams, and an Engine is two stages

v1 has two **Engines** (Apple: on-device transcription and Foundation Models, with Private Cloud Compute for long transcripts once its entitlement is granted; OpenAI with the **Wearer**'s own key) and few **Destinations** (Reminders, share sheet, Shortcuts actions; the Watch is part of WristNote and is told about every **Note** directly, so it is not a **Destination**). Both lists are expected to grow: a paid server **Engine** if the Apple path falls short (ADR-0001), and Notion, Obsidian, Google Drive or email as **Destinations** later. Notion and Obsidian are explicitly out of v1.

## Decision

Making a **Note** is two stages, chosen separately:

- **Transcription**: **Segment** audio and context in, per-**Segment** text and usage out (`Transcriber`). Apple runs it on device (SpeechTranscriber, or DictationTranscriber where SpeechTranscriber has no locale); OpenAI with `gpt-transcribe`.
- **Writing**: a transcript and context in, a **Note** draft and usage out; and the answer to a **Question** from a **Note**'s transcript (`NoteWriter`). Apple writes with Foundation Models; OpenAI with the Responses API.

Each **Engine** is one adapter that offers either stage or both. The pipeline talks to one interface, `Engine` (audio and context in, **Note** draft out, with usage and where each stage ran); the only kind of `Engine` the app builds is a pair of stage plans, `StagedEngine`, made by `EngineSelection` from the **Wearer**'s setting. So "OpenAI transcription, Apple writing" is a setup like any other, for example for accented or mixed English and Vietnamese, which on-device transcription hears worse.

The setting, per stage, is **Automatic** (the default), **Apple** (called On-device for transcription) or **OpenAI**:

- **Automatic transcription** runs on OpenAI when the **Wearer** has saved a key, and on the iPhone only without one. Apple's transcriber hears one language per **Recording**, and a **Recording** heard in the wrong language comes back as fluent nonsense that "succeeds", so nothing falls back from it (#107: Vietnamese heard as English on an English-interface iPhone). Eval measured on-device transcription worse on dev (#21/#98, `Eval/Results/apple-engine-dev-20261219.md`, 42 fixtures, keyword score): Vietnamese SyER 32.6% against 4.3% for `gpt-transcribe`, English WER 15.2% against 3.9%, Item F1 8.8 points lower from transcription alone (interval [−13.6, −4.4]).
- **Automatic writing** plans Apple first when Apple Intelligence can run on this iPhone, then OpenAI when the **Wearer** has saved a key. When the Apple stage fails for a **Recording** (the model is not ready, the transcript is too long without Private Cloud Compute, or any error the Apple stage throws), writing runs again on OpenAI. Saving a key is the consent to send data to OpenAI (ADR-0001), so a fallback needs no further question.
- **Apple** never falls back: the **Wearer** chose to keep that stage on the iPhone. On-device transcription hears the **Wearer**'s **spoken language**, English or Vietnamese, chosen next to it in Transcription settings and defaulting to the first of the two in the iPhone's preferred languages. Neither the interface language nor the **Note language** decides it: the interface says nothing about what is spoken, and the **Note language** changes what a **Note** is written in, never what was said (ADR-0010).
- **Transcript Only** (writing alone) runs no writing stage: the **Note** is its transcript, titled by its calendar event or its first words, with no summary, **Items** or sections, and needs neither a key nor Apple Intelligence to write. It is for a **Wearer** who takes the transcript elsewhere, such as to another assistant (#126). Nothing answers a **Question** meanwhile. Once the setting allows it, Write Again With… adds a **Template**'s sections.
- **OpenAI** needs the key; the app asks for it once when the **Wearer** picks it.
- A stage with nothing to run on (Apple cannot run it and there is no key) has no plan: the pipeline keeps the **Recording** queued with the problem in the **Wearer**'s words, and makes the **Note** once a stage can run. A failure of the last stage in a plan is the pipeline's to keep and retry, as before. A **Recording** is never lost to a missing stage.

A transcript without words (nothing transcribed, or only spaces and punctuation) is given to no writing stage: a model asked to write from nothing invents a **Note** (#123). `StagedEngine` returns an empty draft instead, at no cost, and the **Note** is one in which nothing was heard: no title, no **Items**, nothing delivered.

A **Template**'s sections are written by OpenAI alone, where the setting and the key let it write (ADR-0012).

Every **Note** records where each stage ran, so a **Wearer** can see that a **Note** was transcribed or written by OpenAI after a fallback.

A **Destination** has one interface too (a **Note** or selected **Items** in, delivery status out), and **Rules** target a **Destination** by identity rather than by hard-coded behaviour.

A new **Engine** or **Destination** is one new adapter, with no change to capture, storage or **Rules**.

## Considered options

- **One Engine per Note, chosen whole** (the decision this replaces): simpler, but it cannot pair OpenAI's transcription with on-device writing, and when the Apple model is not ready the only way out is to send everything to OpenAI.
- **Automatic choice only, no setting**: hides a privacy choice. Note takers that offer both local and cloud models let the user pick per stage (Superwhisper: a voice model and a language model per mode; AI Notes: a provider per feature for transcription, summary and chat), and none of the apps checked falls back silently; the hybrid SDKs that do fall back (Firebase AI Logic, "prefer on-device") leave the choice to the developer. WristNote keeps Automatic as the default for a **Wearer** who never opens Settings, makes the fallback visible on the **Note**, and lets the **Wearer** pin a stage.

## Consequences

- Eval runs every combination the setting allows as a system (`transcription=apple|openai,extraction=apple|openai`), so the setting is backed by numbers on dev.
- Engine selection moves from "a saved key means OpenAI" to the setting: with Automatic, a key moves transcription to OpenAI and is a fallback for writing.
- Sources for the competitor check: https://superwhisper.com/docs/get-started/choose-your-model, https://apps.apple.com/app/id6749819451 (release notes 2.5 and 2.6), https://firebase.google.com/docs/ai-logic/hybrid/ios/configuration-options, https://developer.apple.com/documentation/foundationmodels/detecting-available-apple-foundation-models
