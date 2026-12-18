# Engines and Destinations sit behind seams, and an Engine is two stages

v1 has two **Engines** (Apple: on-device transcription and Foundation Models, with Private Cloud Compute for long transcripts once its entitlement is granted; OpenAI with the **Wearer**'s own key) and few **Destinations** (Reminders, share sheet, Shortcuts actions; the Watch is part of WristNote and is told about every **Note** directly, so it is not a **Destination**). Both lists are expected to grow: a paid server **Engine** if the Apple path falls short (ADR-0001), and Notion, Obsidian, Google Drive or email as **Destinations** later. Notion and Obsidian are explicitly out of v1.

## Decision

Making a **Note** is two stages, chosen separately:

- **Transcription**: **Segment** audio and context in, per-**Segment** text and usage out (`Transcriber`). Apple runs it on device (SpeechTranscriber, or DictationTranscriber where SpeechTranscriber has no locale); OpenAI with `gpt-transcribe`.
- **Writing**: a transcript and context in, a **Note** draft and usage out; and the answer to a **Question** from a **Note**'s transcript (`NoteWriter`). Apple writes with Foundation Models; OpenAI with the Responses API.

Each **Engine** is one adapter that offers either stage or both. The pipeline talks to one interface, `Engine` (audio and context in, **Note** draft out, with usage and where each stage ran); the only kind of `Engine` the app builds is a pair of stage plans, `StagedEngine`, made by `EngineSelection` from the **Wearer**'s setting. So "OpenAI transcription, Apple writing" is a setup like any other, for example for accented or mixed English and Vietnamese, which on-device transcription hears worse.

The setting, per stage, is **Automatic** (the default), **Apple** (called On-device for transcription) or **OpenAI**:

- **Automatic** plans Apple first when Apple can run the stage on this iPhone, then OpenAI when the **Wearer** has saved a key. When the Apple stage fails for a **Recording** (the model is not ready, the language is not supported, the transcript is too long without Private Cloud Compute, or any error the Apple stage throws), that stage runs again on OpenAI. Saving a key is the consent to send data to OpenAI (ADR-0001), so a fallback needs no further question.
- **Apple** never falls back: the **Wearer** chose to keep that stage on the iPhone.
- **OpenAI** needs the key; the app asks for it once when the **Wearer** picks it.
- A stage with nothing to run on (Apple cannot run it and there is no key) has no plan: the pipeline keeps the **Recording** queued with the problem in the **Wearer**'s words, and makes the **Note** once a stage can run. A failure of the last stage in a plan is the pipeline's to keep and retry, as before. A **Recording** is never lost to a missing stage.

Every **Note** records where each stage ran, so a **Wearer** can see that a **Note** was transcribed or written by OpenAI after a fallback.

A **Destination** has one interface too (a **Note** or selected **Items** in, delivery status out), and **Rules** target a **Destination** by identity rather than by hard-coded behaviour.

A new **Engine** or **Destination** is one new adapter, with no change to capture, storage or **Rules**.

## Considered options

- **One Engine per Note, chosen whole** (the decision this replaces): simpler, but it cannot pair OpenAI's transcription with on-device writing, and when the Apple model is not ready the only way out is to send everything to OpenAI.
- **Automatic choice only, no setting**: hides a privacy choice. Note takers that offer both local and cloud models let the user pick per stage (Superwhisper: a voice model and a language model per mode; AI Notes: a provider per feature for transcription, summary and chat), and none of the apps checked falls back silently; the hybrid SDKs that do fall back (Firebase AI Logic, "prefer on-device") leave the choice to the developer. WristNote keeps Automatic as the default for a **Wearer** who never opens Settings, makes the fallback visible on the **Note**, and lets the **Wearer** pin a stage.

## Consequences

- Eval runs every combination the setting allows as a system (`transcription=apple|openai,extraction=apple|openai`), so the setting is backed by numbers on dev.
- Engine selection moves from "a saved key means OpenAI" to the setting: with Automatic, a key is a fallback, not a switch.
- Sources for the competitor check: https://superwhisper.com/docs/get-started/choose-your-model, https://apps.apple.com/app/id6749819451 (release notes 2.5 and 2.6), https://firebase.google.com/docs/ai-logic/hybrid/ios/configuration-options, https://developer.apple.com/documentation/foundationmodels/detecting-available-apple-foundation-models
