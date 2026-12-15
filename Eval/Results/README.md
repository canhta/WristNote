# Results

One JSON file per golden run, `golden-<UTC time>.json`, written by `eval --set golden`: the date, Engine, models, prompt versions, whether keywords were on, the number of runs, scores per kind of fixture and in total (mean, worst run and each run) and the cost. It holds no fixture name, transcript or Item, so it can be committed and cited by a decision (ADR-0008). Dev runs write no file.
