# Eval has a dev set for tuning and a golden set held out for decisions

`Eval/Fixtures` is two sets. **dev** holds the synthetic fixtures; any run and any worker may use it while building and tuning prompts, with every number and every transcript visible. **golden** holds the real recordings from #9 with human-reviewed gold Notes, and is used only to compare Engines, models and prompt versions for a decision. `eval` takes `--set dev|golden` and defaults to `dev`.

We did this because the six synthetic fixtures were both the thing prompts were tuned against (#8, #13, #14, #37, #40) and the numbers #20 would use to choose models. A prompt that was edited until those fixtures passed will score well on them whatever it does on real speech, so the same fixtures cannot also pick the winner. A set that is never read while iterating keeps its numbers honest. The dev fixtures are already contaminated, so they all go to dev.

## Rules

- Prompts are tuned on dev only. Golden is for decisions.
- A golden run prints scores per kind of fixture and in total only: no fixture name, transcript, Item text or per-Item diff, and `--show-items` is refused. A golden result therefore cannot tell anyone which sentence to change in a prompt.
- A golden run writes a record to `Eval/Results/golden-<UTC time>.json` with the date, Engine, transcription and extraction models, prompt versions, keywords, number of runs, scores and cost. A decision cites that file. The record is built from the same description that prints the run header, so a golden run cannot be recorded without its prompt versions and model configuration.
- A golden fixture's gold Note is drafted by `eval draft-gold`, with a model that is none of the extraction candidates so the key does not favour one, and is marked `"reviewed": false` until the human has checked it. A golden run refuses the set while any gold Note is unreviewed, and names no fixture when it does.
- An empty golden set is an error: `eval --set golden` says so and exits non-zero, rather than reporting zero fixtures as a pass.
- No code or test names a golden fixture or reads its `gold.json`, and unit tests build their own fixtures (a temporary folder, a scripted Engine) rather than reading dev or golden audio. A test fails when a Swift file under `Eval`, `Packages/WristKit` or `Apps` names a golden fixture or the golden folder.
- Other people's voices stay out of git without consent. A golden fixture may hold the transcript and gold Note only, with its audio stored outside the repository by path (#9).

## Who may run golden

The human, or an agent running a ticket that is a decision between Engines, models or prompt versions (#20 is the first). Not a worker who is tuning a prompt, fixing an Engine bug or checking its own change: they use dev. Each golden run is a decision input and is recorded; running it again to get a better number defeats the held-out set, so a rerun needs a reason written next to the record, such as a changed candidate, not a disappointing score.

## Consequences

Dev numbers are directional: they say a change helped on fixtures we have seen. A model or prompt choice is made from a golden run. When golden is empty (until #9 lands) there is no basis for such a choice, and anything decided before is provisional (`ModelConfiguration` keeps its provisional extraction model until then).
