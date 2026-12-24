# Voices are told apart on the iPhone, and only the model that writes the Note sees them

From a plain transcript the extraction model gave other people's promises to the **Wearer** as **Commitments** (#92): 20 in 30 runs of 6 dev meetings, whatever the reasoning effort. With who is speaking written before each line, 0. So `SpeakerKit` finds the voices in every **Recording** on the device before it is transcribed, and the extraction message carries them as "Speaker A:", "Speaker B:". This replaces ADR-0003, which left who said what to the words alone.

- **Voices, not people.** Nothing is enrolled and no voice print outlives the call. Which voice is the Wearer, and what the others are called, the model still reads from the words. When a promise could be anyone's, its owner is unknown, with a confidence of at most 0.5.
- **The labels stay inside the message.** The stored transcript, the Note, summaries and answers never hold one. Told not to, the model still wrote "waiting for Speaker C" now and then, so `SpeakerLabels` takes them out of its reply.
- **The audio is not cut at a change of voice.** Doing so lost words where people talk over each other (English WER from 0.9% to 3.8% on the dev meetings). Segments are cut as before, and `SpokenParts` divides a Segment's text by how long each turn lasts, preferring the end of a sentence.
- **Failing is allowed.** A Recording whose voices cannot be told apart, or that holds one, makes a Note without labels.
- **On the device, with FluidAudio** and pyannote's community-1 models (CC BY 4.0, 21 MB, inside the app; no download). No supported OpenAI transcription model labels speakers after 2027-02-26, and sending audio to another service breaks ADR-0001. They run on the CPU and the Neural Engine, because iOS refuses GPU work in the background. The Watch does not link them.
- **Tuned for short conversations.** The defaults join two people into one in a minute of talk. With `DeviceSpeakerFinder`'s settings and a voice print per turn (`VoiceGroups`), 95 to 97% of the speech in AMI distant-microphone clips of 1 to 5 minutes goes to the right person.

On 12 dev meetings, heard and written end to end, 3 runs, before and after: false Commitments 39 and 25, critical errors per hour 129 and 61, Item F1 58.6 and 64.1%, Commitment recall 88 and 91%, WER unchanged. What is left is mostly two people whose voices were joined.

Apple Intelligence, on the same 12 meetings from reference transcripts, 1 run: false Commitments 16 and 4, Commitment recall 56 and 64%, Item F1 47 and 41% (one run, too few to call).

Golden, reference transcripts, 3 runs a side, does not move: Item F1 41.9 and 42.1%, critical errors per hour 26.8 and 27.0, Commitment recall 60.4 and 60.5% (`Eval/Results/golden-20261224T025008Z` and `golden-20261224T035640Z`). A loss smaller than the set can detect (Item F1 6.2 points, Commitment recall 9.3) is not ruled out, and the gain itself is shown on dev only.

Loudness was considered and dropped again: at the wrist it varies with arm position and sleeves.
