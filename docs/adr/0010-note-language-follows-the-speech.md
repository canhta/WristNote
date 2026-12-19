# A Note is written in the language the Wearer mostly spoke, unless the Wearer chooses one

English and Vietnamese are both first class. A Wearer records in English, in Vietnamese, in English with a Vietnamese accent, or in both languages in one sentence, and the Note must read naturally for them without a setting to fiddle with.

## Decision

- **Automatic (default).** The extraction model writes the Note in the language the Wearer mostly spoke in that Recording. For mixed speech it keeps the dominant language and leaves words from the other language (names, product names, borrowed terms) as spoken. The transcript has no speaker labels, so when other people speak another language the Wearer's own is favoured.
- **Override.** Profile has `noteLanguage`: Automatic, English or Tiếng Việt. A choice reaches the Engine as `EngineInput.noteLanguage` and the extraction message carries a `Note language: English|Vietnamese` line, which the prompt tells the model to obey by translating what was said. Names and product terms still stay as spoken.
- **What follows the language.** The title, the one-liner, every Item's text and wrist text and every Mark summary. Evidence quotes are never translated: they are copied verbatim from the Segment, so grounding and replay keep working.
- **Chosen first.** The extraction schema's first property is `chosenLanguage`, `en` or `vi`, and the prompt has the model pick it by the rule above before it writes anything else. A Note is English or Vietnamese, the two languages the product transcribes and supports; the model still picks, from the speech, so there is no detector. It keeps a Template's words (a heading in Spanish, a request for French) from pulling the Note into another language (#77).
- **Ask.** An answer is in the language of the question, whatever language the Note or transcript is in (`answer.v1`, unchanged). The Wearer may ask in Vietnamese about an English Note and the reverse.
- **Transcription.** It always gets `en` and `vi` hints, whatever the Note language: speech is transcribed as spoken. Keywords keep their diacritics: no stripping on the way to the API, and the duplicate check ignores case only, so "Đạt" and "Dat" are two keywords. Search and Rules matching stay diacritic-insensitive through the one folding function.
- **Interface.** The app's words follow the device (or the per-app language in Settings): English or Vietnamese, both complete, in String Catalogs with one table per feature (#51). The interface language and the Note language are separate: a Vietnamese interface can hold English Notes. What is sent to the Engine in a language of its own (built-in Templates, `noteLanguage`) is read in that language, not the interface's. The OpenAI disclosure is one version in both languages, so a change to either asks again.
- **Prompt.** The rule is in `note-extraction.v5` (earlier versions deleted). It is tuned on Eval dev only (ADR-0008).

## Why not

- **A setting only.** Most Wearers never open it. Automatic must be right on its own.
- **Always English, or always the app's language.** A Vietnamese memo turned into an English Note loses what the Wearer said, and the app's interface language says nothing about the language of a Recording.
- **Detecting the language on the iPhone and passing it in.** The model already reads the whole transcript. A detector would be a second opinion that fails on exactly the mixed speech the rule is for.
- **Translating quotes.** An Evidence quote is the proof an Item was said. It stays as spoken.

## Consequences

- Eval gold Notes carry `expectedLanguage` (ADR-0009) and the Note-level hard check compares the Note against it.
- A new Engine receives `noteLanguage` and is expected to honour it the same way.
