# Eval has a dev set for tuning and a golden set held out for decisions

Eval has two sets:

- **dev** (`Eval/Fixtures/dev`): synthetic fixtures. Anyone may use it to build and tune prompts.
- **golden** (`Eval/Fixtures/golden`): real recordings from #9 with reviewed gold Notes. It is used only to decide between Engines, models and prompt versions.

A third set, `Eval/Fixtures/templates`, holds Template variants of dev fixtures (the same audio and gold Items under a Template, ADR-0012). It is synthetic like dev, so it is tuned on like dev; golden is never varied by Template.

`eval --set dev|golden|templates` defaults to `dev`.

Why: the synthetic fixtures were what the prompts were tuned against (#8, #13, #14, #37, #40), so they cannot also pick the winning model. A set nobody reads while iterating keeps its numbers honest.

## Rules

- Prompts are tuned on dev only.
- Agents and prompt tuning never read golden.
- Code and tests never name a golden fixture. A test guards this.
- A golden run prints scores per kind and in total only, and refuses `--show-items`.
- A golden run writes `Eval/Results/golden-<UTC time>.json`. It records models, prompt versions, fixture counts per kind and language mix, scores and cost. It names no fixture and holds no text. Decisions cite it.
- A golden run fails when the set is empty, or when any gold Note says `"reviewed": false`.
- Gold Notes are drafted by `eval draft-gold` with a model that is none of the extraction candidates, then reviewed by the human.
- **Golden fixtures are committed, so they are public.** Each fixture holds its audio, transcript and gold Note. Everyone recorded agrees, by name on the Recording, to permanent publication in a public GitHub repository. Without that agreement there is no recording, and a Recording with anyone who did not agree is not used.

## Who may run golden

The human, or an agent working a decision ticket (#20 is the first). Never someone tuning or checking their own change. Every run is recorded. A rerun needs a written reason, and a disappointing score is not one.

## Consequences

- Dev numbers are directional only. A model or prompt choice comes from a golden run.
- Until golden has fixtures, model choices are provisional.
- The golden set is public, so its scores are indicative. Someone, or a model trained on crawled data, may have seen the answers. When results look tuned-to, refresh the set with new Recordings and retire the old ones.
- CI never runs golden.
