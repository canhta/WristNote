# Attribution

Eval fixtures may include speech from third-party corpora, but only material released under **CC0** or **CC BY**. Non-commercial (NC) and no-derivatives (ND) material is never committed. Licences were checked against primary sources in docs/research/eval-methodology.md §6.

| Corpus | Licence | Allowed |
|---|---|---|
| AMI Meeting Corpus (signals, transcripts, manual annotations) | CC BY 4.0 | Yes, attribution below |
| Mozilla Common Voice, Vietnamese | CC0-1.0 | Yes |
| FLEURS (`vi_vn`, `en_us`) | CC BY 4.0 | Yes, attribution below |
| VIVOS | CC BY-NC-SA 4.0 | **No** |

Every fixture built from a corpus gets one entry here. The entry gives:

- the fixture folder;
- the corpus and its version;
- the source file or utterance IDs;
- the licence;
- what was changed (cut, mixed with noise, re-encoded).

CC BY requires credit, a link to the licence, and a note of changes.

## Fixtures

No fixture uses third-party speech yet. All current dev fixtures are synthetic: macOS `say` voices reading scripts written for this repository.
