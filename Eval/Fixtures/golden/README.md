# Golden set

Held out. Used only to compare Engines, models or prompt versions for a decision (ADR-0008), never while tuning a prompt. Tune on `../dev` instead.

## What goes in

Real recordings from #9 (10+ memos, 10+ meetings; English, Vietnamese-accented English and mixed Vietnamese-English), each with a gold Note the human has reviewed. One folder per fixture, named `<kind>-<slug>` (`memo-`, `meeting-`, `lecture-`; the kind is what scores group by), holding:

- `gold.json`: the reviewed gold Note, in the format of the dev fixtures.
- `audio.m4a`: the Recording, in the Watch Chunk format (AAC, mono, 16 kHz). Optional, see the audio rule.

## Rules

- No prompt, schema or Engine edit is made by reading a golden result. A golden run prints scores per kind and in total only; `--show-items` is refused.
- Nobody runs golden to iterate. A run is made to decide, by someone the ADR names, and its record is committed under `Eval/Results`.
- Nothing in `Sources`, `Tests` or the apps names a golden fixture or reads its `gold.json`. A test guards this.
- A fixture is added once, with its gold Note final. Changing a gold Note after a decision run needs a new decision run.
- A real recording never moves to `dev`. A new synthetic fixture goes to `dev`.

## Audio storage

Other people's voices stay out of git unless they agreed. A fixture whose participants have not agreed holds the transcript and the gold Note only, with the audio stored outside the repository by path, so it never lands in git. A fixture of the Wearer's own voice, or one whose participants agreed, may keep its `audio.m4a` here.
