# Eval has a dev set for tuning and a golden set held out for decisions

Eval has two sets:

- **dev** (`Eval/Fixtures/dev`): synthetic fixtures and windows of open corpora. Anyone may use it to build and tune prompts.
- **golden** (`Eval/Fixtures/golden`): real recordings that others published openly, with reviewed gold Notes (#9). It is used only to decide between Engines, models and prompt versions.

A third set, `Eval/Fixtures/templates`, holds Template variants of dev fixtures (the same audio and gold Items under a Template, ADR-0012). It is synthetic like dev, so it is tuned on like dev; golden is never varied by Template.

`eval --set dev|golden|templates` defaults to `dev`.

Why: the dev fixtures were what the prompts were tuned against (#8, #13, #14, #37, #40), so they cannot also pick the winning model. A set nobody tunes against keeps its numbers honest.

## Recordings

- Nobody records for the golden set, and the Wearer is never asked to. Every fixture is a window of real speech its publisher released under CC0, CC BY or the public domain: no NC, SA or ND material, and no Standard YouTube Licence. The evidence for each source is in `docs/research/golden-sources.md`, its credit in `Eval/Fixtures/ATTRIBUTION.md`.
- **Consent** is the publisher's open release. ICSI's participants signed a consent form and knew the meetings would be published; a YouTube channel that marks a video CC BY has published it for reuse. A recording whose publisher did not release it openly is not used. If a speaker or publisher asks for removal, the fixture is deleted in a new commit.
- Audio comes from a host that permits downloading, never from YouTube, whose Terms forbid downloading even a CC BY video. `Eval/Fixtures/fetch-real.py` rebuilds each fixture's audio and transcript from its `source.json`; CC BY allows the cut audio to be committed, so it is.
- The **reference transcript** is the source's own transcript written by people: the corpus transcript, or the captions the publisher uploaded. `fetch-real.py` cleans it only mechanically (fillers, annotations, speaker labels, glosses in brackets). A clip without a trustworthy human transcript is not used; no model writes one.
- The audio is not from a Watch microphone. Headsets, a desktop microphone and whatever a channel recorded stand in for it. Device conditions come from the device spikes (#7), not from golden.

## Rules

- Prompts, schemas and Engines are tuned on dev only. Nobody who tunes one reads golden. Only whoever builds the set and its reviewer read it, and neither tunes anything.
- Code and tests never name a golden fixture. A test guards this.
- **Gold Notes** are written by hand from the reference transcript, never from the output of an Engine or any other model. Each starts with `"reviewed": false`.
- **Review**: someone who did not write the gold Note, and has not seen its author's reasoning, checks it against the transcript with the checklist in `Eval/Fixtures/GOLD.md`, then sets `"reviewed": true` or sends corrections.
- A golden run prints scores per kind and in total only, and refuses `--show-items`.
- A golden run writes `Eval/Results/golden-<UTC time>.json`. It records models, prompt versions, fixture counts per kind and language mix, scores and cost. It names no fixture and holds no text. Decisions cite it.
- A golden run fails when the set is empty, or when any gold Note says `"reviewed": false`.
- A golden run gets its transcript one of two ways:
  - **Live** (the default): the app's transcription model transcribes the audio on OpenAI. Only this measures transcription, so a decision about transcription (the transcription model, keywords, the language hint) needs a live run and OpenAI credit. OpenCode Go (`--inference opencode-go`) has no transcription model, so it is refused with live transcription.
  - **Reference** (`--transcription reference`): the Engine extracts from each fixture's reviewed reference transcript and hears no audio. WER, SyER and entity recall are not measured, and the report says so in its header. It is valid for decisions about extraction, a prompt or an extraction model, and it may run on OpenCode Go.
- Replayed transcription (`--transcription replay`) is refused: it comes from the dev cassettes, and the golden set is never recorded.

## Who may run golden

The human, or an agent working a decision ticket (#20 is the first). Never someone tuning or checking their own change, and never the agent building the set. Every run is recorded. A rerun needs a written reason, and a disappointing score is not one.

## Consequences

- Dev numbers are directional only. A model or prompt choice comes from a golden run.
- Until a golden run with reviewed gold Notes, model choices are provisional. The first, #20, decided the extraction model on the reference transcript; its transcription questions wait for a live run with OpenAI credit.
- The golden set covers what open sources hold: real English meetings and memo-like clips, and a little real Vietnamese and mixed speech. It has no Vietnamese-accented English and no mixed meeting; its README lists the gaps.
- The golden set and its sources are public, so its scores are indicative. A model trained on crawled data may have seen the corpora or the videos. When results look tuned-to, refresh the set with new windows or sources and retire the old ones.
- CI never runs golden.
