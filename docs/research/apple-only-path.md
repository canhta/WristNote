# Research: Apple-only path for WristNote (transcription + structured extraction)

As of 2026-12-14. Sources are Apple primary docs, WWDC transcripts, the Apple newsroom and support pages, and official
Firebase and OpenAI pages. Apple doc pages were read through their JSON data endpoints
(`developer.apple.com/tutorials/data/documentation/<path>.json`), which hold the same content as the cited `developer.apple.com/documentation/<path>` URL.
**UNVERIFIED** marks anything I could not confirm in a primary source.

Product constraints: (1) no user login, (2) prefer Apple services over a third-party backend, (3) no third-party API key in the binary.

## Headline: what changed at WWDC26 (iOS 27 / watchOS 27)

- Foundation Models now offers a **server model on Private Cloud Compute (PCC)** to third-party apps: `PrivateCloudComputeLanguageModel`, with a 32K-token context and reasoning levels. It needs **iOS/macOS/watchOS/visionOS 27**. https://developer.apple.com/documentation/foundationmodels/adding-server-side-intelligence-with-private-cloud-compute
- Apple: "no account setup, no authentication and no API keys… no token costs to you, the developer. Each user gets a daily limit. And users can upgrade to iCloud+ to get higher limits. This model is available for apps with less than 2M downloads." https://developer.apple.com/videos/play/wwdc2026/319/
- Eligibility: the developer must be enrolled in the App Store Small Business Program, have fewer than 2M first-time downloads across all its apps, and hold a **managed entitlement** (`com.apple.developer.private-cloud-compute`) that Apple must grant. A developer who passes the threshold "must migrate to an alternative solution within 6 months". "Expanded access… will be available for a fee in the future." https://developer.apple.com/private-cloud-compute/ , https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.private-cloud-compute
- PCC is callable **from watchOS 27**: "you can even call Private Cloud Compute from watchOS." https://developer.apple.com/videos/play/wwdc2026/319/ , https://developer.apple.com/videos/play/wwdc2026/241/
- **Conflict with the stated target:** the project targets iOS 26 + watchOS 26. PCC and watchOS Foundation Models need OS 27. On OS 26 only the on-device model (4,096 tokens) is available.

## A. CloudKit

| Question | Finding |
|---|---|
| Server-side code (functions/triggers)? | **No.** The CloudKit framework is described as "interfaces for moving data between your app and your iCloud containers", and the docs list no feature for running developer code on the server. The server-facing pieces are CloudKit Web Services and CloudKit JS, which *your own* server or web page calls using an API token or a server-to-server key. https://developer.apple.com/documentation/cloudkit , https://developer.apple.com/documentation/cloudkitjs . I found no Apple doc that describes server-side functions (a claim of absence). |
| Store a secret only server code can read? | **No.** With no server code there is no reader except clients. "Apps can always store data in a public area that is readable by all users", so a key placed in the public DB is readable by every install. The private DB belongs to the user's own iCloud account. https://developer.apple.com/documentation/cloudkit , https://developer.apple.com/documentation/cloudkit/ckdatabase |
| Proxy to a third-party API? | **No** such feature is documented. Subscriptions and push notifications only fire on CloudKit record changes. (Absence claim, so treat as UNVERIFIED.) |
| Pricing / quotas | Apple's page: "Store private data securely in your users' iCloud accounts for limitless scale… and get up to 1PB of storage for your app's public data." https://developer.apple.com/icloud/cloudkit/ . I found no current published per-request or transfer quota table: **UNVERIFIED**. Private-DB data counts against the *user's* iCloud storage (same page, implied by "in your users' iCloud accounts"). |
| Requires iCloud sign-in? | Public DB: "always available, even when the device doesn't have an active iCloud account… can fetch… but it can't create or modify records. CloudKit requires an iCloud account for writing to the public database." Private and shared DBs: "All access… requires an iCloud account." This is the device's iCloud account, not an app login. https://developer.apple.com/documentation/cloudkit/ckdatabase |

**Conclusion:** CloudKit can sync and store transcripts and results. It cannot hide a key or proxy to OpenAI.

## B. Apple general compute / secret proxy / PCC

- **Xcode Cloud is CI/CD only:** "Xcode Cloud is a CI/CD system". https://developer.apple.com/documentation/xcode/xcode-cloud . The WWDC26 newsroom lists no new Apple backend service. Core AI is on-device and Xcode Cloud got faster builds. https://www.apple.com/newsroom/2026/06/apple-aids-app-development-with-new-intelligence-frameworks-and-advanced-tools/
- **No general serverless compute or secret proxy for third parties** appears in any Apple source I read (absence claim, UNVERIFIED).
- **PCC is accessible**, but only as the Apple model through Foundation Models (see headline). It is not general compute and cannot call OpenAI.
- **Third-party LLMs inside Foundation Models:** a new `LanguageModel` protocol lets Claude, Gemini, or any provider back a `LanguageModelSession`. https://developer.apple.com/videos/play/wwdc2026/241/ . Apple still says: "never store private keys in your app binary. Always fetch access tokens with a secure mechanism like OAuth… store them… using KeyChain" (WWDC26 241). For package authors, Apple recommends a token provider or sign-in flow, and App Attest to "protect cloud-based language model services". https://developer.apple.com/videos/play/wwdc2026/339/ . The protocol does **not** remove the need for a proxy or token server.

## C. Foundation Models framework

- **Models:** "AFM Core: 3 billion parameters, 4-8K tokens context, on-device"; "AFM Core Advanced: 20 billion parameters, 8K tokens context, on-device"; "AFM Cloud: 32K tokens context, server". "Each device has a single on-device AFM." https://developer.apple.com/documentation/foundationmodels/detecting-available-apple-foundation-models
- **Context window on iOS 26:** "Apple's on-device foundation model has a context window of 4096 tokens per language model session". That limit covers instructions, prompts, tool schemas, `Generable` schemas, and output. https://developer.apple.com/documentation/technotes/tn3193-managing-the-on-device-foundation-model-s-context-window . On iOS 27 and later, read `contextSize` at runtime. https://developer.apple.com/documentation/foundationmodels/systemlanguagemodel/contextsize
- **Token math (my estimate, not Apple's):** ~60 min of speech is roughly 8–10k words, or about 11–14k tokens at Apple's "three to four characters" per token (TN3193). That exceeds 4K/8K on-device, so **chunking is mandatory**. It fits within 32K PCC only before schema, instruction, and reasoning overhead, so it is tight and needs testing.
- **Chunking guidance:** "split the task into smaller steps, run each step with a new language model session, and then assemble the results… adding the result of the previous summarization to the prompt". (TN3193)
- **Structured output:** `@Generable` plus `@Guide`. "Constrained sampling prevents the model from producing malformed output." https://developer.apple.com/documentation/foundationmodels/generating-swift-data-structures-with-guided-generation . "fundamentally guarantees structural correctness using… constrained decoding". https://developer.apple.com/videos/play/wwdc2025/286/ . Schemas consume tokens. https://developer.apple.com/documentation/foundationmodels/generable
- **Quality guidance:** the on-device model "is optimized for use cases like summarization, extraction, classification… It's not designed for world knowledge or advanced reasoning… Device scale models require tasks to be broken down into smaller pieces." https://developer.apple.com/videos/play/wwdc2025/286/ . The framework overview adds: "When you need more reasoning capabilities and context size, use Private Cloud Compute". https://developer.apple.com/documentation/foundationmodels . Apple publishes no accuracy numbers for meeting-commitment extraction: **UNVERIFIED, must evaluate** (Apple suggests the Evaluations framework, see the PCC article).
- **Languages:** Apple Intelligence (iOS 27) supports "English, Danish, Dutch, French, German, Italian, Norwegian, Portuguese, Spanish, Swedish, Turkish, **Vietnamese**, Chinese (simplified), Chinese (traditional), Japanese, and Korean". https://support.apple.com/en-us/121115 . The model is multilingual and supports mixed-language prompts. It throws an unsupported-language error, and guardrails may miss short phrases in unsupported languages. https://developer.apple.com/documentation/foundationmodels/supporting-languages-and-locales-with-foundation-models . Vietnamese was "coming soon" in Sept 2025 (https://www.apple.com/hr/newsroom/2025/09/apple-today-released-new-apple-intelligence-features/). The exact iOS 26.x release that added it (reportedly 26.1) is **UNVERIFIED**. Code-switched EN/VI quality: **UNVERIFIED**.
- **Devices:** "people need a device that supports Apple Intelligence" (framework overview). iOS 27 list: "iPhone Duo, iPhone 16 models or later, iPhone 15 Pro, iPhone 15 Pro Max, iPhone Air…". Watch: "Series 9 or later, Ultra 2 or later, and Apple Watch SE 3 when paired with an Apple Intelligence-enabled iPhone". https://support.apple.com/en-us/121115 . Unavailable reasons are `deviceNotEligible`, `appleIntelligenceNotEnabled` (iOS 26 only; "In iOS 27… Apple Intelligence is on by default and can no longer be turned off"), and `modelNotReady`. (Detecting-models article)
- **watchOS:** the framework lists watchOS 27.0 (https://developer.apple.com/documentation/foundationmodels). `SystemLanguageModel` (on-device) lists **no watchOS** platform. https://developer.apple.com/documentation/foundationmodels/systemlanguagemodel . On Watch, therefore, only PCC is available, from watchOS 27. watchOS 26 has none.
- **Rate limits:** on-device usage is "Unlimited" and PCC is "Limit per day" (PCC article table). On iOS 26, on-device `rateLimited` "will only happen if your app is running in the background and exceeds the system defined rate limit". https://developer.apple.com/documentation/foundationmodels/languagemodelsession/generationerror/ratelimited(_:) . Background processing of a 60-min transcript therefore risks throttling. PCC quota numbers are not published ("Daily limits may vary…", https://developer.apple.com/private-cloud-compute/): **UNVERIFIED** how many 60-min extractions fit in a day.
- **Model versions change with OS updates** (26.0–26.3, 26.4, 27.0), so prompts need versioning. https://developer.apple.com/documentation/foundationmodels/systemlanguagemodel

## D. SpeechAnalyzer / SpeechTranscriber / DictationTranscriber

- **Platforms:** SpeechAnalyzer and SpeechTranscriber list iOS, iPadOS, Mac Catalyst, macOS, tvOS, and visionOS 26, with **no watchOS**. https://developer.apple.com/documentation/speech/speechtranscriber , https://developer.apple.com/documentation/speech/speechanalyzer . WWDC25: "available for all platforms but watchOS with certain hardware requirements". https://developer.apple.com/videos/play/wwdc2025/277/ . I found no WWDC26 change.
- **Long-form and on-device:** "good for long-form and distant audio, such as lectures, meetings, and conversations". "Remember that transcription is entirely on device but the models need to be fetched" through AssetInventory. "Your app can have language support for a limited number of languages at a time." (WWDC25 277) File transcription uses the `.offlineTranscription` preset (277 code sample).
- **Locales:** Apple does not publish a static list. `supportedLocales` returns "locales that may not be installed but are downloadable" and "is empty if the device does not support the transcriber". https://developer.apple.com/documentation/speech/speechtranscriber/supportedlocales . **Vietnamese support for SpeechTranscriber: UNVERIFIED.** Check `SpeechTranscriber.supportedLocale(equivalentTo:)` at runtime. A transcriber is created with a single locale (277), so mixed EN/VI in one stream is **UNVERIFIED**. Accented English uses the en-* model, and its accuracy is **UNVERIFIED**.
- **DictationTranscriber:** "similar to system dictation features and compatible with older devices… does not support languages or locales that `SFSpeechRecognizer` only supports via network access". It supports `AnalysisContext` contextual strings and custom vocabulary. https://developer.apple.com/documentation/speech/dictationtranscriber . Also no watchOS.
- **Accuracy:** Apple gives no WER figures, only "fast, accurate even at longer distances" (277). **UNVERIFIED** for our audio (watch mic, accents).
- **Implication:** the Watch records and the iPhone transcribes. `WCSession.transferFile` sends files asynchronously and "may throttle delivery speeds". https://developer.apple.com/documentation/watchconnectivity/wcsession/transferfile(_:metadata:)

## E. No-login abuse protection

- **App Attest needs a developer-run server.** "you send the result to your server… Your server deems the app instance to be valid if it can successfully verify the attestation object." https://developer.apple.com/documentation/devicecheck/establishing-your-app-s-integrity . Server steps (challenge, cert chain, nonce, public-key storage, receipts, fraud metric) are at https://developer.apple.com/documentation/devicecheck/validating-apps-that-connect-to-your-server . Keys are per device and "don't survive app reinstallation, device migration, or restoration". watchOS extensions are supported (establishing article). WWDC26 adds new iOS 27 signals such as launch validation category: https://developer.apple.com/videos/play/wwdc2026/201/
- **DeviceCheck** also needs a server: "an Apple server interface that you access from your own server", with 2 bits per device. https://developer.apple.com/documentation/devicecheck
- **Firebase App Check + App Attest:** "App Check uses App Attest to verify that requests to Firebase services are coming from your authentic app." It can fall back to `DeviceCheckProvider`, and the production App Attest environment is required. https://firebase.google.com/docs/app-check/ios/app-attest-provider . For a custom backend: "Verify the App Check token using the Admin SDK", with optional replay protection (`consume: true`, limited-use tokens). No end-user auth is mentioned. https://firebase.google.com/docs/app-check/custom-resource-backend . So **App Attest-backed calls with no user account are possible**, with Firebase doing the attestation verification. App Check only proves *genuine app*, not *per-user quota*. Per-device rate limiting must be built on top (UNVERIFIED design).
- **Sign in with Apple is a login:** guideline 4.8 lists it among "Login Services" for "the user's primary account". https://developer.apple.com/app-store/review/guidelines/ . Guideline 5.1.1(v) supports the no-login goal: "If your app doesn't include significant account-based features, let people use it without a login." (same URL)

## BYOK facts (for architecture iv)

- **Review Guidelines (last updated Oct 16, 2026):** no rule names user-supplied API keys. Relevant rules:
  - 3.1.1: "Apps may not use their own mechanisms to unlock content or functionality, such as license keys". Whether a user's OpenAI key counts as such a mechanism is **UNVERIFIED** and a review risk, especially if WristNote also sells IAP.
  - 5.1.2(i): "You must clearly disclose where personal data will be shared with third parties, including with third-party AI, and obtain explicit permission before doing so."
  - 4.2 minimum functionality: the app should work beyond the key (e.g., the on-device path).
  - Source: https://developer.apple.com/app-store/review/guidelines/
  - I found no primary-source example of an approved BYOK app: **UNVERIFIED**.
- **Keychain:**
  - `…AfterFirstUnlockThisDeviceOnly` is "recommended for items that need to be accessed by background applications" and does not migrate. https://developer.apple.com/documentation/security/ksecattraccessibleafterfirstunlockthisdeviceonly
  - `…WhenUnlockedThisDeviceOnly` is for foreground-only use. https://developer.apple.com/documentation/security/ksecattraccessiblewhenunlockedthisdeviceonly
  - "Always use the most restrictive option". https://developer.apple.com/documentation/security/restricting-keychain-item-accessibility
  - `kSecAttrSynchronizable` syncs the key through iCloud Keychain, and synced items cannot use `ThisDeviceOnly`. watchOS 7+ participates in keychain sync. https://developer.apple.com/documentation/security/ksecattrsynchronizable
  - Access groups share items among a team's apps. https://developer.apple.com/documentation/security/sharing-access-to-keychain-items-among-a-collection-of-apps . Sharing between the iPhone app and the Watch app via access groups is **UNVERIFIED (likely no; they are separate devices)**. Recommendation: keep the key on the iPhone only, since the Watch only records.
- **Background upload:**
  - Background sessions let "transfers… continue even when the app itself is suspended or terminated", but not after a user force-quit. Use `isDiscretionary` for large transfers. https://developer.apple.com/documentation/foundation/urlsessionconfiguration/background(withidentifier:)
  - Upload tasks carry custom headers through the `URLRequest`, so an `Authorization` header works. "when you create an upload task for a file in a background session, the system copies that file". https://developer.apple.com/documentation/foundation/urlsessionuploadtask
  - Multipart bodies must therefore be pre-written to a file. Apple DTS forum statements that background sessions accept *only* file uploads (https://developer.apple.com/forums/thread/10239) could not be fetched (HTTP 429): **UNVERIFIED wording**.
  - The response (transcript JSON) is delivered when the app is relaunched or woken.
  - Whether the scheduler delays a 60-min upload: **UNVERIFIED**, test it.
- **OpenAI side:**
  - "Never deploy your key in client-side environments like browsers or mobile apps" and "OpenAI does not support the sharing of API keys". https://help.openai.com/en/articles/5112595-best-practices-for-api-key-safety
  - Keys found leaked "inside an app in an app store" are disabled. https://help.openai.com/en/articles/8304786-how-can-i-keep-my-openai-accounts-secure
  - Permissions are All, Restricted (per-endpoint scopes), or Read only. Per-key "monthly hard spend limit in USD", returning 429 `api_key_spend_limit_exceeded` with non-instant enforcement. Keys are project-scoped. https://help.openai.com/en/articles/8867743-assign-api-key-permissions
  - Project hard limits and key expiry dates are available (best-practices page).
  - Services Agreement (eff. Jan 1, 2026): "Customer will not share Account access credentials…"; §3.3(g) prohibits "buy, sell, or transfer API keys… with a third party". https://openai.com/policies/services-agreement/
  - Whether a user pasting their own key into an app on their own device breaches these terms is **UNVERIFIED (legal read needed)**. OpenAI publishes no explicit BYOK policy that I found.

## F. Candidate architectures (no pick)

**(i) Fully on-device: SpeechTranscriber + on-device Foundation Models, no backend.**
- Confirmed: no login, no key, no server. On-device STT on iPhone, Watch records only. `@Generable` output. Vietnamese is an Apple Intelligence language (C).
- Limits: 4K (iOS 26) to 8K context, so map-reduce chunking is required. Background `rateLimited` risk. Needs an Apple Intelligence iPhone. Weaker reasoning.
- Unknown: SpeechTranscriber Vietnamese and EN/VI code-switch support. Extraction quality across chunk boundaries (dates, owners). Time and battery for 60 min.
- Spike: run `supportedLocales` on device. Transcribe 3 real 60-min recordings (EN, VI-accented EN, mixed). Chunked extraction measured against a hand-labeled gold set. Measure wall time in foreground and background.

**(i-b) On-device STT + Apple PCC model (iOS/watchOS 27 only).**
- Confirmed: no login, no keys, no developer token cost, 32K context, reasoning, `@Generable`, callable from watchOS 27.
- Requirements: raising the deployment target to 27, a managed entitlement, Small Business Program enrollment, fewer than 2M downloads, migration within 6 months if the threshold is exceeded, and a future fee.
- Unknown: entitlement approval time. Daily quota per user versus 60-min extractions. Whether 60 min of tokens plus schema fits in 32K.
- Spike: apply for the entitlement, test with simulated quota in Xcode, measure tokens with `tokenCount(for:)`.

**(ii) On-device STT + cloud LLM via a minimal proxy (App Attest/App Check, no accounts).**
- Confirmed: Firebase App Check + App Attest verifies genuine apps without user auth. The key stays server-side. App Attest needs a server regardless.
- Constraint conflict: this violates "Apple-only". CloudKit cannot be the proxy.
- Unknown: per-device abuse limits, cost per hour of audio (see the separate Firebase/OpenAI research).
- Spike: proxy endpoint with App Check limited-use tokens, attestation success rate, and behavior on reinstall.

**(iii) Cloud STT + cloud LLM via a minimal proxy (App Attest, no accounts).**
- Confirmed: same attestation story as (ii). The iPhone must upload ~60 min of audio, and background upload from a file is supported.
- Unknown: upload reliability and time under the background scheduler, and proxy timeout limits for long audio.
- Spike: 60-min file background upload while the app is suspended, then measure end-to-end latency.

**(iv) BYOK: device calls OpenAI directly (key pasted by the user, stored in Keychain).**
- Confirmed: no backend, no login, no key in the binary. Keychain `AfterFirstUnlockThisDeviceOnly` allows background access. Background file uploads can carry an `Authorization` header. OpenAI offers per-key spend caps, restricted scopes, and expiry.
- Risks: friction (users need an OpenAI account and billing). OpenAI guidance against keys in mobile apps (aimed at developer keys). Guideline 3.1.1 interpretation. 5.1.2(i) disclosure required.
- Unknown: App Review outcome, the OpenAI terms read, whether the 60-min transcription request size is accepted (see the OpenAI research), and suspended-app completion in practice.
- Spike: TestFlight external review with BYOK onboarding plus a disclosure screen. Background multipart-from-file upload to the transcription endpoint with the app suspended and relaunched.

**Cross-cutting:** a hybrid is allowed by the constraints. For example, (i) by default with (i-b) on OS 27 when eligible, or (iv) as an opt-in for unsupported devices or languages. Apple itself suggests falling back to "a different model as backup, such as another server-based large language model" on `deviceNotEligible` (detecting-models article).
