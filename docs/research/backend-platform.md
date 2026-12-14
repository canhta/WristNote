# Backend platform research: Firebase vs Supabase vs plain container

Researched 2026-12-14 from primary sources only. Every claim has a link. **UNVERIFIED** marks anything no primary source confirmed.

Requirements recap: keep the OpenAI key off the device; proxy transcription and Responses API structured output; verify a genuine install (App Attest); keep a per-device monthly budget of audio minutes; handle multi-minute jobs (about 30 one-minute segments, at most 4 in parallel, then one extraction call; about 15 MB in total); store no content and log no content; one developer runs it.

## 0. Facts that apply to every option

- **OpenAI transcription:** files can be up to 25 MB. `gpt-transcribe` is now the recommended model. `whisper-1`, `gpt-4o-transcribe`, `gpt-4o-mini-transcribe` and `gpt-4o-transcribe-diarize` are deprecated and shut down on **2027-02-26**. `stream=true` is supported with `gpt-transcribe`. [OpenAI speech-to-text](https://developers.openai.com/api/docs/guides/speech-to-text)
- **Structured output:** the Responses API takes `text.format = {type: "json_schema", strict: true, schema}`. The JS SDK has a `zodTextFormat` helper and `responses.parse`. The Python SDK takes a Pydantic `BaseModel` as `text_format` in `responses.parse`. [OpenAI structured outputs](https://developers.openai.com/api/docs/guides/structured-outputs)
- **Official OpenAI SDKs:** TypeScript/JavaScript, Python, .NET, Java, Go, Ruby. The JS SDK targets "Node.js, Deno, or Bun". [OpenAI libraries](https://developers.openai.com/api/docs/libraries)
  - openai-node needs Node 22 or later (Node 20 is no longer supported). It also runs on Deno 1.28+, Bun 1.0+, Cloudflare Workers and Vercel Edge. [openai-node README](https://github.com/openai/openai-node)
  - openai-python needs Python 3.10 or later and has an `AsyncOpenAI` client. [openai-python README](https://github.com/openai/openai-python)
- **Apple App Attest** (`DCAppAttestService`): iOS 14+, **watchOS 9+**, macOS 11+, tvOS 15+. **DeviceCheck** (`DCDevice`): iOS 11+, watchOS 9+. [DCAppAttestService](https://developer.apple.com/documentation/devicecheck/dcappattestservice), [DCDevice](https://developer.apple.com/documentation/devicecheck/dcdevice) (versions read from Apple's documentation JSON metadata)
- **DIY App Attest** means building the server-side attestation and assertion verification yourself. Apple describes it in [Validating apps that connect to your server](https://developer.apple.com/documentation/devicecheck/validating-apps-that-connect-to-your-server).
- **Firebase App Check works without Firebase hosting.** Any backend can verify its tokens:
  - Admin SDK `verifyToken` exists in Node, Python, Go and Java.
  - Any other language can verify the token as a JWT against `https://firebaseappcheck.googleapis.com/v1/jwks`.
  - Clients send the token in the `X-Firebase-AppCheck` header.
  - [App Check: custom backend](https://firebase.google.com/docs/app-check/custom-resource-backend)
  - This means option C, and even B, can still use App Check.
- **App Check does not identify a device.** The token's subject is the app's App ID ([same page](https://firebase.google.com/docs/app-check/custom-resource-backend)). A per-device budget therefore needs a separate device identity, for example an anonymous auth user ID or a self-issued ID tied to an App Attest key. The proof that such an identity resists reinstall or reset is **UNVERIFIED**; see open questions.

## A. Firebase (Cloud Functions 2nd gen + App Check + Firestore)

**Languages**
- Node.js 20 and 22 are fully supported (18 is deprecated). Python runs 3.10 to 3.15, with 3.15 the default (3.10 is deprecated, deployable until April 2027). [Get started](https://firebase.google.com/docs/functions/get-started)
- Both have official OpenAI SDKs (see section 0).
- One gap: openai-node needs Node 22+, so Firebase's Node 20 runtime is ruled out. Use Node 22.

**Limits (2nd gen HTTP or callable)**
- Timeout: up to 60 minutes (1st gen: 540 s). Request: 32 MB. Response: 32 MB, or 10 MB when streaming. Memory: 32 GiB. [Quotas](https://firebase.google.com/docs/functions/quotas)
- The version comparison page says "up to 16GiB RAM with 4 vCPU", which conflicts with the 32 GiB on the quotas page. [Version comparison](https://firebase.google.com/docs/functions/version-comparison)
- Concurrency: default 80, settable from 1 to 1000. It needs at least 1 full CPU. [Manage functions](https://firebase.google.com/docs/functions/manage-functions)
- Cold starts: `minInstances` keeps instances warm, and those instances are billed at idle rates. [Manage functions](https://firebase.google.com/docs/functions/manage-functions)
- Swift callable client: the default timeout is **70 s**. Raise it with `timeoutInterval` and also raise the server timeout. Callables can stream partial results to Swift (`.stream(request)`, server-side `sendChunk()`). [Callable](https://firebase.google.com/docs/functions/callable)
- Callable payloads must be JSON-encodable, so audio would have to travel base64 in JSON. The base64 workaround is an inference and its overhead is **UNVERIFIED** here. The alternative is an `onRequest` function with multipart upload and manual App Check verification. [Callable](https://firebase.google.com/docs/functions/callable)

**App Attest / App Check**
- App Check has an App Attest provider, set up through `AppCheckProviderFactory` → `AppAttestProvider` before `FirebaseApp.configure()`, with a `DeviceCheckProvider` fallback. [App Attest provider](https://firebase.google.com/docs/app-check/ios/app-attest-provider)
  - Token TTL ranges from 30 min to 7 days (default 1 h).
  - App Attest **sandbox tokens are not accepted**, so use the debug provider for development.
- watchOS support:
  - The platform table lists App Check App Attest and DeviceCheck providers on watchOS 9+, and Cloud Functions on watchOS. Firestore is not listed for watchOS, and Auth is "partial".
  - Firebase calls watchOS support **community-supported** only. [Firebase Apple platforms](https://firebase.google.com/docs/ios/learn-more)
  - The App Attest provider page says the product is not available on watchOS targets, which conflicts with that table. Exact watchOS behavior is **UNVERIFIED**.
- Enforcement:
  - Callables: `enforceAppCheck: true` (Node), or `enforce_app_check=True` (Python, preview).
  - Replay protection (`consumeAppCheckToken`) is beta and **Node only** for callables. The client must request limited-use tokens. [App Check + Functions](https://firebase.google.com/docs/app-check/cloud-functions)
  - Through the Admin SDK, consume/replay protection works in Node, Python, Go and Java. [Custom backend](https://firebase.google.com/docs/app-check/custom-resource-backend)
- Swift API for custom HTTP: `AppCheck.appCheck().token(forcingRefresh:)` or `limitedUseToken()`. [Custom resource (iOS)](https://firebase.google.com/docs/app-check/ios/custom-resource)

**Budget counter:** a Firestore document per device. Firestore offers transactions; this exact pattern was not researched, so it is **UNVERIFIED**.

**Secrets:** run `firebase functions:secrets:set`, which stores the value in Cloud Secret Manager. Bind it per function with `defineSecret` (Node) or `SecretParam` (Python). Changing a value requires a redeploy. Secret Manager includes 6 active versions free and 10k accesses per secret per month free. [Config/secrets](https://firebase.google.com/docs/functions/config-env)

**Pricing**
- Deploying functions **requires the Blaze plan**. [Get started](https://firebase.google.com/docs/functions/get-started)
- Outbound networking is "Not applicable" on Spark.
- Blaze free tier per month: 2M invocations, 400K GB-s, 200K CPU-s and 5 GB egress. Egress then costs $0.12/GB. [Pricing](https://firebase.google.com/pricing)
- Firestore Standard free tier per day: 20K writes, 50K reads, 20K deletes. [Pricing](https://firebase.google.com/pricing)
- App Check: "No-cost, subject to quotas and limits" per provider. [Pricing](https://firebase.google.com/pricing)

**Logging**
- Functions log to Cloud Logging. The `HttpRequest` log entry has method, URL, size, status, user agent, IP and latency, but **no body field**. [LogEntry](https://docs.cloud.google.com/logging/docs/reference/v2/rest/v2/LogEntry)
- `_Default` retention is 30 days (1 to 3650 configurable). `_Required` is 400 days. [Logging quotas](https://docs.cloud.google.com/logging/quotas)
- Request log volume can't be tuned in Cloud Run itself; use Cloud Logging exclusions instead. [Cloud Run logging](https://docs.cloud.google.com/run/docs/logging)
- Content stays out of logs as long as your code doesn't log it.

**Long-running work:** a single 60-minute request fits, but the Swift callable timeout must be raised. Streaming is available for progress updates.

## B. Supabase (Edge Functions + Postgres)

**Languages**
- Edge Functions run on a Deno-compatible runtime ("TypeScript first", plus WASM). **Python is not mentioned** as supported. [Edge Functions](https://supabase.com/docs/guides/functions)
- openai-node supports Deno ([README](https://github.com/openai/openai-node)). How it is imported in Supabase specifically (npm: or JSR) is **UNVERIFIED**.

**Limits** ([Limits](https://supabase.com/docs/guides/functions/limits))
- Memory: 256 MB.
- Wall clock: **150 s on Free, 400 s on Pro** and above.
- **CPU time: 2 s** per worker, excluding async I/O.
- Request idle timeout: 150 s. A function that hasn't responded by then returns 504.
- Function bundle: 20 MB via CLI, 5 MB server-side.
- **Request body size limit is not documented.** A Supabase GitHub issue says earlier figures were removed as inaccurate. [Issue #54579](https://github.com/supabase/supabase/issues/54579) **UNVERIFIED**
- Whether the 2 s CPU limit is hit when parsing multipart audio of several MB is **UNVERIFIED**.
- Cold start figures: **UNVERIFIED** (not found in the docs).

**Background tasks:** `EdgeRuntime.waitUntil(promise)` keeps running after the response, but it is still capped by the wall-clock, CPU and memory limits. A `beforeunload` event fires before shutdown. [Background tasks](https://supabase.com/docs/guides/functions/background-tasks)

**App Attest:** **no native support** in Supabase docs. A search found only third-party packages, such as `@bradford-tech/supabase-integrity-attest` on [JSR](https://jsr.io/@bradford-tech/supabase-integrity-attest); their quality is **UNVERIFIED**. Two other paths:
- **Anonymous sign-ins** give each device a user ID. Supabase recommends CAPTCHA/Turnstile plus an IP rate limit (30/h default) and does not mention attestation. [Anonymous auth](https://supabase.com/docs/guides/auth/auth-anonymous)
- **Firebase App Check tokens** can be verified as JWTs against the public JWKS. [Custom backend](https://firebase.google.com/docs/app-check/custom-resource-backend)

**Budget counter:** a Postgres row, which supports atomic updates. The SQL pattern was not researched (**UNVERIFIED**).

**Secrets:** run `supabase secrets set NAME=value` or use the dashboard, then read with `Deno.env.get`. No redeploy is needed. [Secrets](https://supabase.com/docs/guides/functions/secrets)

**Pricing:** Free includes 500K Edge invocations, 500 MB database and 5 GB egress. **Free projects pause after 1 week of inactivity.** Pro costs $25/mo and includes 2M invocations (then $2/M) and 250 GB egress. [Pricing](https://supabase.com/pricing)

**Logging:** invocation logs record method, path, status, time and a few headers (`authorization` and custom headers are excluded). "Request and response bodies are not logged." `console.*` output is logged. No setting was found to turn logging off. [Logging](https://supabase.com/docs/guides/functions/logging) Retention per plan: **UNVERIFIED**.

**Long-running work:** a single 30-minute job does **not** fit in one request (150 s idle and 400 s wall clock). It needs one request per segment from the client, or chunked background work that the client polls. Both are inferences from the limits above.

## C. Plain container (Cloud Run, Fly.io)

**Languages:** any language that runs in a container, including Node, Python and Deno, all with OpenAI SDK support (section 0). The "any language" point follows from the container model.

**Cloud Run** ([Quotas](https://docs.cloud.google.com/run/quotas))
- Limits:
  - Request timeout: 60 min.
  - Request body: 32 MiB over HTTP/1, **no limit over HTTP/2**.
  - Memory: 32 GiB. vCPU: 8. Concurrency: up to 1000 per instance.
- Cold starts happen when scaling from zero; min instances reduce them. [Tips](https://docs.cloud.google.com/run/docs/tips/general)
- Background work after the response gets almost no CPU under request-based billing. Use instance-based billing for that, or keep the work inside the request. [Tips](https://docs.cloud.google.com/run/docs/tips/general)
- Secrets: Secret Manager, exposed as an env var (pin a version) or a mounted volume. [Secrets](https://docs.cloud.google.com/run/docs/configuring/services/secrets)
- Pricing (request-based billing):
  - Free per month: 180K vCPU-s, 360K GiB-s, 2M requests. Requests then cost $0.40/M.
  - Idle min instances are billed at idle rates.
  - Outbound free tier: 1 GiB/month within North America.
  - [Pricing](https://cloud.google.com/run/pricing)
- Logging: the same Cloud Logging behavior as option A. There is no body field, and request logs can be excluded through Cloud Logging. [Cloud Run logging](https://docs.cloud.google.com/run/docs/logging)

**Fly.io**
- Pricing:
  - The Free plan gives $1 credit without a card, then $5 of usage per month once a card is added, up to 3 Machines.
  - shared-cpu-1x costs $2.19/mo at 256 MB and $3.69/mo at 512 MB.
  - A stopped Machine bills only rootfs storage ($0.15/GB/mo).
  - Egress: $0.02/GB in North America and Europe.
  - [Pricing](https://docs.fly.io/about/pricing)
- Config ([fly.toml](https://docs.fly.io/reference/configuration)):
  - `auto_stop_machines` defaults to "off", `auto_start_machines` to true, `min_machines_running` to 0.
  - Concurrency `soft_limit` defaults to 20.
  - `http_options.idle_timeout` is configurable.
  - **No request timeout or body-size limit is documented** (**UNVERIFIED**).
- Secrets: `fly secrets set`, injected as env vars. Values are encrypted in a vault and never logged. [Secrets](https://docs.fly.io/apps/secrets)
- Logging of request bodies by the Fly proxy: **UNVERIFIED**.

**App Attest:** none built in. Options are DIY Apple verification (Apple link, section 0), or Firebase App Check verified through the Admin SDK or JWKS ([custom backend](https://firebase.google.com/docs/app-check/custom-resource-backend)). The budget counter needs a separate database, such as Firestore, Postgres or SQLite on a volume (not researched).

## Does multi-minute work need streaming or background jobs?

- **A / C (Cloud Run-based):** one request can run up to 60 min ([Firebase quotas](https://firebase.google.com/docs/functions/quotas), [Cloud Run quotas](https://docs.cloud.google.com/run/quotas)), so a synchronous request is possible. Streaming (Firebase callable `sendChunk`, [Callable](https://firebase.google.com/docs/functions/callable)) or per-segment requests would keep the connection alive and show progress. How well a long iOS/watchOS connection survives backgrounding is **UNVERIFIED**.
- **B (Supabase):** required. The 150 s idle and 400 s wall-clock limits rule out a single 30-minute job ([Limits](https://supabase.com/docs/guides/functions/limits)).
- **Platform-neutral pattern:** the client uploads each one-minute segment as its own request (about 0.5 MB each, as an estimate). The server transcribes it, increments the budget and returns the text. A final request sends the joined transcript for extraction. Every request stays short, nothing is stored server-side, and the transcript lives on the device between calls. This is an inference, not a documented recommendation.

## Language choice: TypeScript vs Python

| | TypeScript | Python |
|---|---|---|
| Firebase Functions | Yes, Node 20/22 ([docs](https://firebase.google.com/docs/functions/get-started)) | Yes, 3.10 to 3.15 ([docs](https://firebase.google.com/docs/functions/get-started)) |
| Supabase Edge Functions | Yes, Deno ([docs](https://supabase.com/docs/guides/functions)) | Not supported (not mentioned) |
| Container (Cloud Run / Fly) | Yes | Yes |
| OpenAI SDK | Official; Node 22+, Deno, Bun ([README](https://github.com/openai/openai-node)) | Official; 3.10+, sync and async ([README](https://github.com/openai/openai-python)) |
| Structured output helper | `zodTextFormat` + `responses.parse` ([docs](https://developers.openai.com/api/docs/guides/structured-outputs)) | Pydantic `text_format` + `responses.parse` ([same](https://developers.openai.com/api/docs/guides/structured-outputs)) |
| App Check verification | Admin SDK `verifyToken`, plus `consume` (beta); callable `consumeAppCheckToken` is Node only ([1](https://firebase.google.com/docs/app-check/custom-resource-backend), [2](https://firebase.google.com/docs/app-check/cloud-functions)) | Admin SDK `verify_token(consume=True)`; callable `enforce_app_check` is in preview ([same](https://firebase.google.com/docs/app-check/cloud-functions)) |
| Schema → JSON Schema | Zod `z.toJSONSchema()`, which can target draft-2020-12, draft-07 or OpenAPI 3.0 ([Zod](https://zod.dev/json-schema)) | Pydantic models feed FastAPI's automatic OpenAPI/JSON Schema ([FastAPI](https://fastapi.tiangolo.com/features/)) |

**Sharing types with Swift**
- Apple's [swift-openapi-generator](https://github.com/apple/swift-openapi-generator) generates Swift client code from OpenAPI 3.0/3.1. The generated code runs on iOS 13+ and watchOS 6+. The project is incubating in the Swift Server Workgroup.
- [quicktype](https://github.com/glideapps/quicktype) generates Swift from JSON Schema or TypeScript. Whether its output uses Codable is **UNVERIFIED**.
- Either language can emit one JSON Schema that serves both purposes: the OpenAI `json_schema` format and Swift codegen. OpenAI strict mode supports only a subset of JSON Schema; the exact list was not read (**UNVERIFIED**).
- Firebase's Python 3.10 runtime is deprecated, and openai-node dropped Node 20, so pin current runtimes: Node 22, Python 3.11 or later.

## Trade-offs

| Criterion | A. Firebase | B. Supabase | C. Container (Cloud Run / Fly) |
|---|---|---|---|
| Server to run yourself | None (managed functions) | None (managed functions) | You build an image and own the HTTP server |
| Languages | TS, Python | TS (Deno) only | Any |
| Single long request | Up to 60 min | 150 s idle / 400 s wall (Pro) | 60 min (Cloud Run); Fly undocumented |
| Upload size | 32 MB per request | Undocumented | 32 MiB HTTP/1, unlimited HTTP/2 (Cloud Run) |
| App Attest | Native App Check provider + Swift SDK | None native; DIY, third-party or Firebase App Check JWT | DIY, or Firebase App Check via Admin SDK |
| watchOS client | App Check listed on watchOS 9+ but community-supported, with a conflicting doc | DIY App Attest works on watchOS 9+ (Apple) | Same as B |
| Counter store | Firestore | Postgres | Bring your own |
| Free tier caveat | Blaze (card) required | Free projects pause after 7 days idle | Cloud Run free tier; Fly $5/mo credit with card |
| Body logging | Not logged by the platform; app logs only | "Bodies are not logged" | Not logged on Cloud Run; Fly UNVERIFIED |
| Secrets | Secret Manager; redeploy to change | Dashboard/CLI; no redeploy | Secret Manager / Fly vault |

## Open questions

1. **Per-device identity:** App Check proves the app, not the device. What device ID keys the minute budget (Firebase Anonymous Auth, Supabase anonymous user, or a self-issued ID tied to an App Attest key), and how does it hold up against reinstall or reset?
2. **Does the Watch call the backend directly, or relay through the iPhone?** This decides whether Firebase App Check on watchOS (community-supported, with conflicting docs) matters.
3. Supabase Edge Function request body limit, and CPU time for multipart parsing. Needs a measurement or an answer from Supabase support.
4. One long request versus one request per segment: how does each behave when iOS backgrounds the app (URLSession background transfer)?
5. Budget unit: client-reported duration or server-measured audio length? This affects trust in the counter.
6. Migrate to `gpt-transcribe` before 2027-02-26, and confirm its pricing and limits.
7. Firebase docs disagree on 2nd gen max memory (16 GiB vs 32 GiB). This doesn't matter at our scale.
8. Fly.io proxy request timeout and request logging behavior: confirm with Fly docs or support.
