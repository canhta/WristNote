# The live transcript is made on the iPhone, to read along, and never kept

While the iPhone records, the Wearer sees the words as they are heard (#125). They come from Apple's Speech framework on the device (`SpeechLiveTranscriber`: `SpeechTranscriber` for English, `DictationTranscriber` for Vietnamese), whatever Engine makes the **Note**.

- **On the device.** Nothing new leaves the iPhone, it costs the Wearer nothing, and it needs neither a key nor a connection once the language's model is downloaded. A realtime OpenAI session would send every second twice and stop with the connection.
- **Never kept.** It is a first draft, rough in Vietnamese (no punctuation, some wrong words). The Note's transcript is made from the audio after the end, as before. So a Note never depends on what the screen showed, and there are not two transcripts to choose from.
- **It can't harm the Recording.** It gets a copy of the samples after they are written, through a buffer that drops what a slow or downloading model has not taken. When it fails, the screen says so and the Recording goes on.
- **One language at a time,** the Wearer's Spoken Language, which the record screen can change as they speak: Apple's transcribers take one locale each.
- **Not on the Watch.** The wrist is down while it records, and nobody reads along.
