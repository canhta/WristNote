# The open Chunk is written as PCM and encoded to AAC when it closes

While a **Chunk** is being recorded, the Watch writes its audio as 16-bit PCM in a CAF file (`<sequence>.caf`, 32 KB per second at 16 kHz mono). When the Chunk closes it is encoded into the AAC `.m4a` that travels to the iPhone, and the CAF file is deleted. After the app is killed, the relaunch encodes whatever the CAF file holds into the **Recording**'s partial final Chunk, and Marks in the open Chunk are kept in the Recording's journal. The Chunk format the iPhone receives does not change.

The CAF file is the Chunk's only audio until its `.m4a` is saved with the journal, so it is deleted only then. A Chunk that cannot be encoded or saved keeps its sequence and its CAF file, waits in the journal, and is tried again when the next Chunk closes and after a relaunch. A Recording's folder never leaves the Watch while it holds a CAF file.

We did this because an AAC file written by `AVAudioFile` cannot be opened until it is closed, so a killed app lost the whole open Chunk: up to 30 s. On a Mac, a writer killed with `SIGKILL` 12.1 s into its file left a PCM CAF that read back all 193,600 frames, while AAC in `.m4a` and AAC in CAF could not be read at all (#31).

Considered and rejected:

- **Fragmented MP4 via `AVAssetWriter.movieFragmentInterval`**: `AVAssetWriter` is `API_UNAVAILABLE(watchos)` in the watchOS 27 SDK.
- **Shorter Chunks**: these still lose up to one Chunk, and every extra Chunk is one more `transferFile`, receipt and metadata file. That costs more radio and battery than the PCM writes do.

The cost is about 1 MB of flash writes per 30 s Chunk and an encode at each rotation, which buffers in the microphone pump. The total encoding work is the same as before; it now runs at once when the Chunk closes instead of spread across it.
