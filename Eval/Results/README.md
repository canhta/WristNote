# Results

One JSON file per golden run, `golden-<UTC time>.json`, written by `eval --set golden`. This repository is public, so a record holds aggregates only:
- the date, Engine, models, prompt versions, whether keywords were on, and the number of runs;
- the number of fixtures per kind and language mix (`meeting/mixed: 3`);
- scores per kind of fixture and in total (mean, worst run and each run);
- the cost.

It holds no fixture name, transcript, Item or vocabulary, so it can be committed and cited by a decision (ADR-0008). Dev runs write no file.
