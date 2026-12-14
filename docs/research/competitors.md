# Research: Competitors to WristNote

As of 2026-12-14. Sources are official websites, pricing pages, help centres, App Store listings (apps.apple.com, including "What's New" and reviews) and official changelogs. **SECONDARY** marks press or third-party reviews used to fill gaps. **UNVERIFIED** marks anything I could not confirm in a primary source. Prices are US App Store or US website prices.

WristNote recap: Watch-first, one tap, relays audio through the iPhone, writes the note from the wearer's point of view (my commitments, asked of me, follow-ups, decisions), sends tasks to Reminders, needs no login, may take the user's own OpenAI key (BYOK), and is aimed at Vietnam and Vietnamese-accented or mixed Vietnamese-English speech.

## 0. Headline findings

- **An App Store app already uses the name "WristNote":** "AI Notes for Watch - WristNote" by Lufian Labs. It is iPhone + Apple Watch + Mac, English only, has templates, action items and a call mode, and costs Plus $14.99/mo, Pro $29.99/mo or $249.99/yr, plus minute packs. 15 ratings. https://apps.apple.com/us/app/ai-notes-for-watch-wristnote/id6751943342
- **Apple now ships ambient summaries on the Watch:** Siri Recap and Live Rewind, on Series 12 / Ultra 4 with iPhone 16 or later, in beta with watchOS 27.3. English only at launch. Not available in the EU or China, or to users under 18. No audio is stored, and recaps auto-delete after up to 7 days. Exports to Notes and Journal. Live Rewind plays a chime and shows a mic indicator. https://support.apple.com/en-us/148354
- **Limitless is gone.** Meta bought it on 2025-12-05 and sales stopped (SECONDARY: https://www.techcrunch.com/2025/12/05/meta-acquires-ai-device-startup-limitless/). On 2026-12-14 its US App Store listing returned 404 (https://apps.apple.com/app/id6737710033). TurboScribe has no official iOS app (SECONDARY, from a search snippet of https://turboscribe.ai/help/does-turboscribe-have-a-mobile-app).
- **Apps that record on the Watch:** Just Press Record, Whisper Memos, Voicenotes, Cleft Notes, Letterly, Notta, Granola, Omi, Apple Voice Memos, and the listing-only cases (Bee, AudioPen, WristMark).
  - Standalone recording without the iPhone is documented for Just Press Record, Whisper Memos, Voicenotes, Granola and Voice Memos.
  - Plaud, Otter, Fireflies and TurboScribe have no Watch app.
- **Vietnamese transcription is documented for Otter, Plaud, Granola (mobile) and Omi.** Each picks **one language per recording**, so mixed Vietnamese-English speech is not handled as such (sources in §1).
- **No login:** Just Press Record (UNVERIFIED) and WristMark appear to need none. Every AI product with cloud processing requires an account.
- **BYOK:** only Omi (a Deepgram key) and WristMark (an OpenAI-compatible key).
- **No product writes notes in the first person** ("my commitments", "asked of me"). The closest is Fireflies, whose action items are "automatically assigned to each participant" (https://fireflies.ai/mobile).

## 1. Per-product facts

### Watch and voice-memo apps

**Just Press Record**. https://apps.apple.com/us/app/just-press-record/id1033342465
- **Platforms:** iPhone, iPad, Mac, Vision Pro and Watch. The Watch records standalone and syncs later.
- **Capture:** a one-tap complication, Action Button, Siri, Shortcuts, Control Centre and widgets. Recording time is unlimited.
- **Transcription:** "30+ languages" in the description, 13 listed. Vietnamese UNVERIFIED.
- **Output:** no AI summaries and no speaker ID.
- **Organization and export:** iCloud Drive sync; WAV/AIF/M4A export; auto-publish to a folder (v52.0).
- **Price:** $6.99 one-time. No account (UNVERIFIED).

**Whisper Memos**. https://whispermemos.com, https://apps.apple.com/us/app/whisper-memos-speech-to-text/id6443658039
- **Watch:** standalone since Aug 2023 (https://whispermemos.com/changelog/2023-08-apple-watch). Cellular watches upload right away; Wi-Fi-only watches upload on reconnect.
- **Capture:** one-tap complication, Siri, Action Button, Lock Screen Live Activity. 120 min per memo.
- **Agents:** you say an agent's name while recording and the memo is routed to that agent's destination. This is a voice-driven rule.
- **Languages:** 58 (99+ with auto-detect), on a choice of about 8 speech engines. Vietnamese UNVERIFIED.
- **Speakers:** meeting mode labels speakers, using names spoken aloud.
- **Output:** AI summary plus custom prompt "tabs" (for example a to-do list).
- **Integrations:** email, Notion, Things, Todoist, Drafts, Day One, Evernote, Zapier, MCP.
- **Privacy and account:** Private mode deletes the transcript after delivery. The privacy label links email, audio and user ID to the user, so an account is implied.
- **Price:** $69.99/yr, or $9.99/mo in-app.

**AudioPen**. https://audiopen.ai/pricing, https://apps.apple.com/us/app/audiopen/id6502638001
- **Platforms:** the App Store lists Watch support (watchOS 11+); the website does not mention it. Standalone recording UNVERIFIED.
- **Output:** rewrites speech in a chosen style; you can speak one language and get text in another.
- **Languages:** the App Store lists EN/FR/DE/PT/ES.
- **Integrations and account:** webhooks, Zapier (paid). Account required.
- **Price:** free tier limited to 3-min recordings. Prime allows 15 min and costs $99/yr on the web or $11/mo in-app.

**Voicenotes**. https://voicenotes.com/watch, https://voicenotes.com/pricing, https://apps.apple.com/us/app/id6483293628
- **Watch:** raise the wrist and tap the complication to record. Records offline and transcribes after reconnecting.
- **Login required:** the Watch shows "Please log in from the mobile app" (https://help.voicenotes.com/en/articles/11130637-troubleshooting-voicenotes-on-your-smartwatch).
- **Languages and speakers:** 100+ languages (Vietnamese UNVERIFIED). Auto speaker naming on Pro.
- **Output:** summaries, meeting templates, custom "creations", Ask AI.
- **Organization:** tags, calendar integration.
- **Integrations:** Notion, Todoist, Zapier. No bulk export.
- **Price:** Free gives 30 min per meeting and 14 days of history. Pro is $9/mo on the web, $14.99/mo in-app.

**Cleft Notes**. https://www.cleftnotes.com, https://apps.apple.com/us/app/cleft-notes/id6479458038
- **Watch:** complication; recordings are transcribed on the iPhone. Standalone recording UNVERIFIED.
- **Transcription:** on-device Whisper, or Apple Speech on iOS 26+; works offline. English listed only.
- **Output:** Organized, Verbatim or custom styles. One note holds the summary, action items and transcript.
- **Organization:** tags and tag Views (v1.15.0).
- **Exports:** Apple Notes, Apple Reminders, Journal, Notion, Obsidian, Things, Zapier, Shortcuts actions. The only voice app found with native Apple Notes + Reminders export.
- **Account:** sign-in required. **Price:** $6.99/mo or $39.99/yr.

**Letterly**. https://letterly.app/blog/letterly-apple-watch/, https://apps.apple.com/us/app/letterly-ai-note-taker/id6464049772
- **Watch:** a companion app; tap to start and stop, wait for "Synced". Transcripts cannot be viewed on the Watch.
- **Languages:** 90+, with mid-sentence language switching. Vietnamese not named.
- **Output:** 25+ rewrite styles.
- **Organization and integrations:** tags; Zapier, webhooks, MCP.
- **Account:** login required.
- **Price:** in-app $19.99/mo, $69.99 to $99.99/yr, lifetime $199.99 to $249.99.

**Apple Voice Memos, Notes and Audio Intelligence**
- **Voice Memos on the Watch:** tap Record. Recordings sync through iCloud; no transcript on the Watch. https://support.apple.com/guide/watch/apd441786282/watchos
- **Action Button:** on Ultra it can start a memo. https://support.apple.com/HT213335
- **Voice Memos transcripts:** on iPhone/Mac, with summaries through Writing Tools. https://support.apple.com/guide/voice-memos/view-a-transcription-of-a-recording-vm4a03609f0d/4.0/mac/27
  - Transcription languages listed: EN, ES, PT, IT, FR, DE, JA, KO, ZH. **No Vietnamese.** https://support.apple.com/en-mide/guide/ipad/ipad282bee5e/ipados
- **Apple Intelligence** supports Vietnamese in iOS 27. https://support.apple.com/en-us/121115
- **Notes:** records audio with a transcript, and a summary on iOS 26+. https://support.apple.com/guide/mac-help/mchl2102c2ae
- **Siri Recap and Live Rewind:** see §0. A third-party report says bystanders get no indicator for Recap (SECONDARY: https://www.pymnts.com/?p=4177752).

**Other Watch-first apps found**
- **WristMark.** https://apps.apple.com/us/app/wristmark/id6762519498
  - On-device transcription and summaries, or summaries via a BYOK OpenAI-compatible key.
  - Wrist-tap timestamps; reminders and calendar drafts.
  - Label says "Data Not Collected".
  - $0.99/mo, $6.99/yr, or $24.99 lifetime.
- **Chirp Notes:** on-device Whisper, English only, $2.99. v1.4 *removed* AI summaries and BYOK. https://apps.apple.com/us/app/chirp-notes/id6756493835
- **"AI Notes for Watch - WristNote":** see §0.

### In-person and wearable recorders

**Plaud (Note, NotePin, NotePin S, Note Pro)**. https://www.plaud.ai/pages/plaud-ai-plan-pricing, https://apps.apple.com/us/app/plaud-ai-notetaker/id6450364080
- **Hardware:** $159 to $189. **No Watch app**; iPhone/iPad/Vision Pro, desktop and web.
- **Capture:** long-press the device; a red LED and a vibration confirm (https://support.plaud.ai/hc/en-us/articles/50947244050201-Start-recording).
- **Languages:** 112+ **including Vietnamese**, one per recording (https://support.plaud.ai/hc/en-us/articles/53422487420953-How-many-languages-does-Plaud-support-for-transcription).
- **Speakers:** labels, with find-and-replace of names.
- **Output:** 10,000+ templates, mind maps, Ask Plaud, an agent that writes follow-up emails.
- **Organization:** nested folders, timeline, Google Calendar (preview).
- **Export and integrations:** TXT/MD/DOCX/PDF/SRT, MP3/WAV (https://support.plaud.ai/hc/en-us/articles/50835453223705-Export-files); Zapier, Notion, Slack, MCP. No Apple Notes or Reminders found (UNVERIFIED).
- **Privacy:** cloud processing; claims SOC 2 and HIPAA; no training unless you opt in (https://global.plaud.ai/pages/trust).
- **Price:** Free 300 min/mo. Pro $17.99/mo or $99.99/yr for 1,200 min. Unlimited $29.99/mo.

**Limitless pendant**. Discontinued; see §0. It was a $99 pendant and had no Watch app (SECONDARY: https://techcrunch.com/2024/04/17/a16z-backed-rewind-pivots-to-build-ai-powered-pendant-to-record-your-conversations).

**Bee (Amazon)**. https://apps.apple.com/us/app/bee-your-personal-ai/id6480349491, https://www.bee.computer/
- **Status:** Amazon acquired Bee in July 2025 (SECONDARY: https://techcrunch.com/2025/07/22/amazon-acquires-bee-the-ai-wearable-that-records-everything-you-say/). New devices in Oct 2026 at $74.99 and $99.99 (SECONDARY: https://techcrunch.com/2026/10/15/amazons-bee-launches-two-new-personal-ai-devices-starting-at-75/).
- **Watch:** the App Store lists watchOS 10+. Whether it records on the Watch is UNVERIFIED.
- **Capture:** always-on ambient. Listing is English only.
- **Output:** summaries, suggested to-dos, daily recaps.
- **Privacy:** raw audio is processed in memory and deleted; transcripts are encrypted with user-held keys.
- **Price:** Pro $11.99/mo or $99/yr.

**Omi**. https://www.omi.me/pages/product, https://feedback.omi.me/changelog, https://apps.apple.com/us/app/omi-ai-smart-meeting-notes/id6502156163
- **Hardware:** pendant $129 to $179.
- **Watch:** a Watch app that records when the pendant is not nearby (added 2025-10-11, changelog). Reliability reports include an 11-hour Watch recording lost (https://omi.featurebase.app/p/apple-watch-recording-lost-after-11-hours-6-minutes).
- **Languages:** 30+ **including Vietnamese**, one per conversation, set in Settings (https://www.omi.me/pages/learn-languages-and-your-data).
- **Speakers:** speech profiles on Pro.
- **Output:** summaries, tasks, memories, Daily Recap, templates.
- **Integrations:** Notion, Zapier, MCP.
- **Code:** open source; optional local mode.
- **BYOK:** a Deepgram key skips the cap (changelog, 2026-04-26).
- **Price:** Pro $29.99/mo, now "the only plan" (App Store What's New).

**Otter.ai**. https://otter.ai/pricing, https://apps.apple.com/us/app/otter-ai-voice-notes/id1276437113
- **Platforms:** **no Watch app**; iPhone/iPad. Capture is one tap, a Siri Shortcut or a widget.
- **Languages:** **Vietnamese added 2026-11-10**; switching language mid-meeting is "coming soon" (https://otter.ai/blog/otter-ai-announces-its-biggest-multilingual-leap-yet-27-new-languages-and-multilingual-capabilities).
- **Speakers and output:** speaker ID on free; summaries, action items; templates on Pro.
- **Organization:** calendar sync.
- **Export and integrations:** Zapier on Pro+. No Apple Notes or Reminders found (UNVERIFIED). Account required.
- **Price:** Free 300 min/mo with 30 min per conversation. Pro $16.99/mo for 1,200 min.

**Notta and Notta Memo**. https://www.notta.ai/en/pricing, https://apps.apple.com/us/app/notta-transcribe-ai-notetaker/id1480649572, https://notta.ai/en/hardware/memo
- **Watch:** listed (watchOS 9+). Reportedly one tap and auto-sync (SECONDARY: https://aismiley.co.jp/ai_news/notta-available-on-applewatch/). Standalone recording UNVERIFIED.
- **Languages:** 58 for transcription. The UI has Vietnamese; Vietnamese transcription UNVERIFIED.
- **Speakers and output:** speaker ID, plus voice profiles in v6.87.13; 30+ templates.
- **Export:** TXT/DOCX/PDF/SRT.
- **Notta Memo:** $149; hold the button 2 s to start.
- **Price:** Free 120 min/mo but **3 min per recording**. Pro $14.99/mo in-app.

**TurboScribe**: web only. Free 3 files/day; Unlimited $20/mo (SECONDARY snippet of https://turboscribe.ai/). There is no App Store presence, so no reviews.

### Meeting assistants (UX reference)

**Granola**. https://docs.granola.ai/help-center/ios/apple-watch, https://apps.apple.com/us/app/id6739429409, https://www.granola.ai/pricing
- **Watch app** (watchOS 11+): tap the complication, then an upcoming meeting or "new note", then End. Records offline, then syncs to the iPhone for processing.
  - A chime at start and end cannot be turned off; calls or Siri pause recording.
  - The Watch launch was 2026-07-28 (https://www.granola.ai/blog/granola-for-apple-watch).
- **iPhone:** the home screen is a list of upcoming calendar meetings, with a Live Activity while recording. Login required.
- **Languages:** 17 on mobile, Vietnamese included; one language per meeting (https://docs.granola.ai/help-center/customising-granola/multi-language.md).
- **Speakers and audio:** labels are "Speaker A/B"; audio is deleted after transcription.
- **Templates:** chosen with `/`, and a summary can be re-run in another template. **Recipes** are saved prompts that run on one meeting or across many.
  - https://docs.granola.ai/help-center/taking-notes/customise-notes-with-templates.md
  - https://docs.granola.ai/help-center/getting-more-from-your-notes/recipes.md
- **Folders:** **future meetings in a recurring series can be auto-added to a folder**; chat across a folder; folder rules auto-post to Slack, Zapier and others (https://docs.granola.ai/help-center/sharing/folders/spaces-and-folders.md).
- **Price:** Free (30 days of history); Business $14/user/mo.

**Fireflies.ai**. https://fireflies.ai/mobile, https://apps.apple.com/us/app/fireflies-ai-notetaker/id6463164203
- **Platforms and capture:** **no Watch app.** In person: tap Record, then Stop (https://guide.fireflies.ai/articles/4565146696-how-to-transcribe-offline-meetings-using-fireflies-mobile-app).
- **UX:** summaries by topic with action items and decisions; action items assigned per participant.
  - **Daily Brief** of open action items, **Meeting Prep** from past meetings, a Tasks tab (What's New 0.8.x).
  - Ask Fred chat across meetings.
- **Account and price:** login required (Google or Microsoft). Pro $10/mo billed yearly, $18 monthly (https://guide.fireflies.ai/articles/3734844560-learn-about-the-fireflies-pricing-plans).

## 2. Comparison table

Legend: Y = yes, N = no, ? = UNVERIFIED, SA = Watch records standalone, iP = Watch needs the iPhone to process. Sources are in §1.

| Product | Watch records | Vietnamese ASR | Speaker ID | "My" perspective | Grouping | Apple Notes / Reminders | Login | BYOK | Entry paid price |
|---|---|---|---|---|---|---|---|---|---|
| Just Press Record | Y, SA | ? | N | N | iCloud folders | N / N | N? | N | $6.99 once |
| Whisper Memos | Y, SA | ? | Y (meeting mode) | N | Agents (voice routing) | N / N (Things, Todoist) | Y (implied) | N | $69.99/yr |
| AudioPen | Listed, ? | N (5 langs) | N | N | ? | N / N | Y | N | $99/yr |
| Voicenotes | Y, SA | ? | Y (Pro) | N | Tags, calendar | N / N | Y | N | $9/mo |
| Cleft Notes | Y, iP? | N (EN) | N | N | Tags, Views | **Y / Y** | Y | N | $39.99/yr |
| Letterly | Y, iP? | ? (auto-detect 90+) | Multi-speaker mode | N | Tags | N / N | Y | N | $69.99/yr |
| Apple Voice Memos / Notes | Y, SA (no transcript on Watch) | N | N | N | Folders | Native | Apple ID | N/A | Free |
| Apple Siri Recap | Ambient, S12/U4 | N (EN only) | N | N (summary only) | Siri app | Export to Notes | Apple ID | N/A | Free |
| WristMark | Y, ? | ? | ZH/EN | N | ? | Reminders drafts | N? | **Y** | $6.99/yr |
| "WristNote" (Lufian) | Y, ? | N (EN) | ? | N | Templates | ? | ? | N | $14.99/mo |
| Plaud | N (pendant) | **Y** (1/recording) | Labels | N | Folders, Google Cal | N / N | Y? | N | $99.99/yr + device |
| Bee | Listed, ? | N (EN) | Alexa Voice ID (SECONDARY) | N | Daily recap | ? | Y? | N | $99/yr + device |
| Omi | Y, ? (loss reports) | **Y** (1/conv.) | Pro profiles | N | Daily Recap | ? | ? | **Y** (Deepgram) | $29.99/mo |
| Otter | N | **Y** (Nov 2026) | Y | N | Calendar | N / N | Y | N | $16.99/mo |
| Notta | Y, ? | ? | Y, voice profiles | N | Templates | N / N | Y | N | $14.99/mo |
| TurboScribe | N (web) | ? | ? | N | ? | N | Y? | N | $20/mo |
| Granola | Y, iP (offline capture) | **Y** (mobile) | Speaker A/B | N | **Recurring series to folder**, calendar | N / N | Y | N | $14/user/mo |
| Fireflies | N | ? | Y | Per-participant items | Rules, channels | N / N | Y | N | $10/mo |

## 3. What users complain about (App Store excerpts)

**Lost or failed recordings and sync**
- Cleft Notes: "the audio recording did not save for any, so there is no way to recover what was said". https://apps.apple.com/us/app/cleft-notes/id6479458038?see-all=reviews
- Cleft Notes: "Keeps telling me I need to manually sync." (same URL)
- Voicenotes: "stopped recording mid-session multiple times without warning". https://apps.apple.com/us/app/id6483293628
- Whisper Memos: "sometimes there is a delay in uploading the memos from my Apple Watch". https://apps.apple.com/us/app/whisper-memos-speech-to-text/id6443658039
- Whisper Memos: "a single recording being duplicated into multiple slightly differently structured recordings" (same URL)
- Just Press Record: "regularly fails to transcribe files, routinely quits, and cannot be counted on to sync". https://apps.apple.com/us/app/just-press-record/id1033342465?see-all=reviews
- "WristNote" (Lufian): "Was never able ton transcribe anything after waiting hours." https://apps.apple.com/us/app/ai-notes-for-watch-wristnote/id6751943342
- Plaud: "It sometimes takes a couple tries to get recordings going." https://apps.apple.com/us/app/plaud-ai-notetaker/id6450364080
- Omi: "The device constantly disconnects (or refuses to connect) to the app". https://apps.apple.com/us/app/omi-ai-smart-meeting-notes/id6502156163

**Price and paywalls**
- Letterly: "hiding the fact that this app costs 70 dollars a month". https://apps.apple.com/us/app/letterly-ai-note-taker/id6464049772?see-all=reviews
- Whisper Memos: "Now it gives you like 10 tries than you're forced to the subscription." (URL above)
- Plaud: "The cost is quite high." (URL above)

**Getting notes out**
- Voicenotes: "There's no bulk export option, so you have to download files one by one." (URL above)
- Notta: "Can't find a way to automate this- seem to have to go to export or copy and paste commands." https://apps.apple.com/us/app/notta-transcribe-ai-notetaker/id1480649572
- Bee: "I need to copy everything from my phone to my Mac to put it into my CRM". https://apps.apple.com/us/app/bee-your-personal-ai/id6480349491
- Plaud: "false and misleading advertising that their system integrates with many things." (URL above)
- Granola: "you lose 100% of the formatting and end up with a massive unreadable block of text." https://apps.apple.com/us/app/id6739429409

**Summary and transcript quality**
- AudioPen: "left out a little bit of nuance and information". https://apps.apple.com/us/app/audiopen/id6502638001?see-all=reviews
- Bee: "often hallucinates." (URL above)
- Notta: "Still buggy on the AI summary generator." (URL above)
- Just Press Record: "Transcriptions are often shaky" (URL above)
- Omi: "it will not learn my voice." (URL above)

**Accounts, privacy and trust**
- Fireflies: "it forces you to login with a federated Microsoft or Google ID". https://apps.apple.com/us/app/fireflies-ai-notetaker/id6463164203
- "WristNote" (Lufian): "collects too much data and does a poor job of ai summarizing." (URL above)
- Letterly: "it shows the orange color light, saying that it's still listening" (URL above)

**Limits on the wrist**
- Whisper Memos: users asking for an "option to extend it to 30 minutes or an hour" (URL above)
- AudioPen: "all of its icons are very tiny" (URL above)
- Letterly: transcripts cannot be viewed on the Watch (https://letterly.app/blog/letterly-apple-watch/)

## 4. Gaps WristNote could own (observations, not decisions)

1. **First-person output.** No product found structures notes as "my commitments / asked of me". Fireflies assigns action items per participant (https://fireflies.ai/mobile). Granola labels speakers "Speaker A/B" with no "me" (https://docs.granola.ai/help-center/ios/transcription.md).
2. **Mixed Vietnamese-English speech.**
   - Plaud, Omi, Granola and Otter support Vietnamese but each fixes one language per recording, and Otter lists mid-meeting switching as "coming soon" (§1).
   - Letterly claims mid-sentence switching but does not name Vietnamese.
   - Apple Voice Memos transcription and Siri Recap do not support Vietnamese.
3. **No login.** Every cloud AI competitor requires an account. Voicenotes' Watch app will not work until you log in on the phone (help article above). Fireflies reviews complain about forced federated login.
4. **BYOK.** Only Omi (Deepgram) and WristMark offer it; Chirp Notes dropped it in v1.4.
5. **Reading the note on the wrist.** Letterly does not show transcripts on the Watch. Just Press Record and Voice Memos show no AI output there. The other Watch apps found treat the Watch mainly as a capture device (UNVERIFIED for Whisper Memos and Voicenotes).
6. **Reminders + Apple Notes export.** Only Cleft Notes has both natively. Plaud, Otter, Notta, Granola and Fireflies show none (UNVERIFIED as absence claims).
7. **Grouping by recurring meeting.** Only Granola auto-files a recurring series into a folder, and it needs a login and a team-oriented product. No voice-memo app groups by calendar series.
8. **Reliability on the Watch.** Lost or stuck recordings is the most common complaint category (§3).
9. **Name collision.** "AI Notes for Watch - WristNote" already exists on the App Store (§0).
10. **Apple's own entry is narrow:** English only, Series 12 / Ultra 4, no EU, summary only with no structure or tasks (https://support.apple.com/en-us/148354). It does set user expectations for consent indicators and retention.

## 5. Things to copy (observed patterns with evidence)

- **One-tap complication plus Action Button** as the capture standard: Just Press Record, Whisper Memos, Voicenotes, Cleft Notes (listings above). Apple's Ultra Action Button can start a Voice Memo (https://support.apple.com/HT213335).
- **Offline Watch capture with visible sync states** ("saving → syncing to phone → uploading → generating"): Granola (https://docs.granola.ai/help-center/ios/apple-watch). Letterly shows "Synced".
- **Start from the calendar:** Granola's iPhone home screen and Watch list upcoming meetings to tap, and recurring series auto-file into folders (Granola docs above).
- **Voice-routed rules:** Whisper Memos "Agents" route a memo by a spoken keyword (App Store listing).
- **Re-run a note in another template, and saved prompts across many meetings:** Granola templates and recipes.
- **Daily Brief / Meeting Prep** from open action items and past meetings: Fireflies What's New.
- **Daily recap:** Omi Daily Recap, Bee daily recaps.
- **Consent signals:** Granola's unskippable chime; Apple's Live Rewind chime and mic indicator; Plaud's red LED (sources above).
- **Retention defaults:** Granola deletes audio after transcription; Bee deletes raw audio after processing; Siri Recap auto-deletes within 7 days unless saved; Whisper Memos Private mode deletes transcripts after delivery.
- **Native Apple exports and Shortcuts actions** (Notes, Reminders, Journal; search, latest summary, export): Cleft Notes.
- **Speaker naming:** Whisper Memos uses names spoken aloud; Notta adds voice profiles (v6.87.13).
- **Simple pricing:** Just Press Record ($6.99 one-time) and WristMark ($6.99/yr) are the low-price anchors. Paywall surprises draw angry reviews (Letterly, Whisper Memos in §3).
