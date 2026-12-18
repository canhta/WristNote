# No backend and no login in v1: the Engine is chosen per device, Apple first, the Wearer's own OpenAI key otherwise

v1 ships with no server and no accounts. The **Engine** is chosen automatically. On a device that supports Apple Intelligence (iPhone 15 Pro or later), transcription runs on the iPhone (SpeechTranscriber) and extraction runs on Apple's Foundation Models, using Private Cloud Compute for long transcripts: no cost to the **Wearer** or us, no key, no sign-in, data inside Apple's privacy boundary. On an ineligible device (iPhone 14 and older), or when the **Wearer** opts into higher accuracy, the app asks once for the **Wearer**'s own OpenAI key (Keychain, iPhone only) and calls `gpt-transcribe` and an OpenAI extraction model directly from the iPhone. This is gated on spike results: if on-device transcription fails the accuracy bar for Vietnamese-accented or mixed English, or the Private Cloud Compute daily quota cannot cover a 60-minute meeting, we add a thin Firebase function **Engine** (App Check with App Attest, no accounts) with paid minutes. Sources: `docs/research/apple-only-path.md`, `docs/research/backend-platform.md`, `docs/research/openai-audio-models.md`.

## Considered Options

- **Own server (Fastify container or Firebase) with OpenAI by default**: best known accuracy, but we pay per minute (600 min ≈ $2.70/month transcription alone), must verify devices, and need a subscription from day one.
- **Supabase Edge Functions**: a 400 s wall-clock limit cannot hold a 30-minute meeting in one request, and there is no built-in App Attest.
- **BYOK only**: no cost to us, but almost no ordinary **Wearer** has an OpenAI key, so it fails the one-tap promise for the public.
- **Apple only**: excludes every iPhone older than the 15 Pro, including the lead developer's own device.

## Consequences

- No ffmpeg, no server-side audio, no budget enforcement code in v1.
- Telling the **Wearer** before data leaves the device (App Review 5.1.2(i)) applies to the OpenAI path and to Private Cloud Compute disclosure.
- Private Cloud Compute requires an Apple-granted entitlement, the Small Business Program and under 2M downloads; past that we have 6 months to move. Apply for the entitlement before coding starts.
- Testing the Apple **Engine** needs an Apple Intelligence iPhone; the simulator does not replace it.
- Built in #21: the Engine is chosen by `EngineSelection`. A saved OpenAI key is the Wearer's opt-in to OpenAI; without one, the Apple Engine runs when `SystemLanguageModel` is available, and otherwise the app asks for a key. A device whose Siri language Apple Intelligence cannot pair with the device language (Vietnamese Siri on macOS 27.2) reports `modelNotReady` and falls back to OpenAI the same way.
- Until the Private Cloud Compute entitlement is granted (#3), the Apple Engine extracts on device only: a transcript longer than the on-device context is split into windows of whole Segments and merged. `SpeechTranscriber` has no Vietnamese locale, so Vietnamese is transcribed with `DictationTranscriber`; each Recording is transcribed in one language (the Wearer's Note language, else their preferred one).
