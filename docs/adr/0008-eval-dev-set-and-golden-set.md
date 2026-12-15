# Eval has a dev set for tuning and a golden set held out for decisions

Eval has two sets. **dev** (`Eval/Fixtures/dev`) holds the synthetic fixtures; any run and any worker may use it while building and tuning prompts, with every number and every transcript visible. **golden** (`Eval/Fixtures/golden`) holds the real recordings from #9 with human-reviewed gold Notes, and is used only to compare Engines, models and prompt versions for a decision. `eval` takes `--set dev|golden` and defaults to `dev`.

We did this because the six synthetic fixtures were both the thing prompts were tuned against (#8, #13, #14, #37, #40) and the numbers #20 would use to choose models. A prompt that was edited until those fixtures passed will score well on them whatever it does on real speech, so the same fixtures cannot also pick the winner. A set that is never read while iterating keeps its numbers honest. The dev fixtures are already contaminated, so they all go to dev.

## Rules

- Prompts are tuned on dev only. Golden is for decisions.
- A golden run prints scores per kind of fixture and in total only: no fixture name, transcript, Item text or per-Item diff, and `--show-items` is refused. A golden result therefore cannot tell anyone which sentence to change in a prompt.
- A golden run writes a record to `Eval/Results/golden-<UTC time>.json` with the date, Engine, transcription and extraction models, prompt versions, keywords, number of runs, the number of fixtures per kind and language mix, scores and cost. It names no fixture and holds no text from one. A decision cites that file. The record is built from the same description that prints the run header, so a golden run cannot be recorded without its prompt versions and model configuration.
- A golden fixture's gold Note is drafted by `eval draft-gold`, with a model that is none of the extraction candidates so the key does not favour one, and is marked `"reviewed": false` until the human has checked it. A golden run refuses the set while any gold Note is unreviewed, and names no fixture when it does.
- An empty golden set is an error: `eval --set golden` says so and exits non-zero, rather than reporting zero fixtures as a pass.
- No code or test names a golden fixture or reads its `gold.json`, and unit tests build their own fixtures (a temporary folder, a scripted Engine) rather than reading dev or golden audio. A test fails when a Swift file under `Eval`, `Packages/WristKit` or `Apps` names a golden fixture or the golden folder.
- **Golden fixtures are committed and public.** Each fixture's `audio.m4a`, `transcript.txt` and `gold.json` live in `Eval/Fixtures/golden/<fixture>/` in this public repository, with one copy, versioned with the code it judges. Everyone in a Recording agrees explicitly, on the Recording, to its publication in a public GitHub repository, permanently (git keeps history). There is no recording without that agreement, and a Recording with anyone who did not agree is not used (consent script in `Eval/Fixtures/golden/README.md`).
- Held-out still means: agents and prompt tuning never read the golden set, code and tests never name a golden fixture (a test guards this), golden output is aggregate-only, and golden runs only for decisions.
- Each gold Note records its kind and language mix (`en`, `accent`, `mixed`). The golden run record in `Eval/Results` counts fixtures per kind and language mix, with nothing more specific.

## Who may run golden

The human, or an agent running a ticket that is a decision between Engines, models or prompt versions (#20 is the first). Not a worker who is tuning a prompt, fixing an Engine bug or checking its own change: they use dev. Each golden run is a decision input and is recorded; running it again to get a better number defeats the held-out set, so a rerun needs a reason written next to the record, such as a changed candidate, not a disappointing score.

## Consequences

Dev numbers are directional: they say a change helped on fixtures we have seen. A model or prompt choice is made from a golden run. When golden is empty (until #9 lands) there is no basis for such a choice, and anything decided before is provisional (`ModelConfiguration` keeps its provisional extraction model until then).

Because the golden set is public, its scores are indicative, not proof: anyone, including a model trained on crawled data, may have seen the answers, and nothing stops someone outside the project from tuning against them. When golden results start to look tuned-to (they rise while real use does not, or they diverge from fresh Recordings), refresh the set with new Recordings and retire the old ones, recording why next to the run record. CI never runs golden.
