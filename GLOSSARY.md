# WristNote

A personal, Watch-first note taker: the **Wearer** captures speech with one tap and gets back a **Note** written from their own point of view.

## Capture

**Wearer**:
The one person who owns and uses the app; every **Note** is written for them. Other people in the room are never users.
_Avoid_: User (ambiguous with app-store users), owner, speaker

**Recording**:
One continuous capture session, from start to stop, on the Watch or the iPhone, or one imported audio file. Pause and resume stay inside the same **Recording**.
_Avoid_: Session, capture, clip

**Mode**:
What kind of **Recording** it is: memo, meeting or lecture, chosen at start or inferred afterwards (auto). The **Wearer** reads them as Memo, Meeting and Lecture on every surface (iPhone, Watch, Controls, Shortcuts).
_Avoid_: Type, template, route, Quick Memo

**Mark**:
A moment the **Wearer** flags during a **Recording** as important. What the **Note** says about it is a **Flagged Mark**.
_Avoid_: Bookmark, flag, star, highlight

**Chunk**:
A fixed-length slice of a **Recording**'s audio, moved from Watch to iPhone. A transport unit with no meaning to the **Wearer**.
_Avoid_: Part, piece, file

**Segment**:
A stretch of speech within a **Recording**, the unit that is transcribed and cited as evidence.
_Avoid_: Utterance (a smaller unit inside a Segment), chunk

**Speaker turn**:
A stretch in which one voice speaks. It says which voice, never who: the voices of a **Recording** are numbered, and are not kept with the **Note**.
_Avoid_: Diarization, speaker name

**Live transcript**:
The words shown on the iPhone while it records, written down on the device as they are heard. A first draft to read along: it is never stored, and the **Note**'s transcript is made from the audio (ADR-0015).
_Avoid_: Captions, realtime transcript

## Result

**Note**:
What the **Wearer** gets back from exactly one **Recording**: title, summary and **Items**, with the transcript behind them. **Chunks** that arrive after the **Recording**'s audio was deleted become a second, partial **Note**.
_Avoid_: Memo (that is a **Mode**), summary, result

**Item**:
One line of a **Note**, such as a **Commitment**, an **Ask**, a **Follow-up**, a decision or a key point, citing the **Segments** it came from.
_Avoid_: Entry, bullet, action item

**Commitment**:
An **Item** the **Wearer** agreed to do.
_Avoid_: My task, promise, action item

**Ask**:
An **Item** someone else requested of the **Wearer**.
_Avoid_: Asked of me, request, incoming task

**Task**:
An **Item** that is a to-do but neither a **Commitment** nor an **Ask**, such as one a memo lists.
_Avoid_: Action item, todo item

**To-do**:
A **Commitment**, Task or **Ask**: an **Item** the **Wearer** can tick off and add to Reminders, with a title, details, a due day and time, an owner and a priority. A word for code and docs; the **Wearer** reads the kind's name.
_Avoid_: Action item, reminder (that is what Reminders makes of it)

**Follow-up**:
An **Item** the **Wearer** is waiting on from someone else.
_Avoid_: Waiting-for, dependency

**Evidence**:
The **Segments** and moment in the audio that an **Item** is drawn from.
_Avoid_: Source, citation, proof

**Flagged Mark**:
A **Note**'s entry for one **Mark**: a summary of what was said around it, with its **Evidence**, timed at the **Mark**. Listed with the **Note**, apart from its **Items**. "Flagged" names only this entry; the moment itself is a **Mark**.
_Avoid_: Flag, highlight, bookmark summary

**Question**:
What the **Wearer** dictates on the Watch about one **Note**. The **Engine** answers it from that **Note**'s transcript alone. Asking is the verb; an **Ask** is an **Item**, never a **Question**.
_Avoid_: Query, prompt

**Answer**:
The reply to a **Question**: at most 60 words, with the **Evidence** it comes from, or a statement that the transcript does not hold it.
_Avoid_: Response, result

## Organisation

**Series**:
All **Notes** whose **Recordings** overlapped the same recurring calendar event, grouped automatically.
_Avoid_: Folder, project, collection, thread

**Rule**:
A condition the **Wearer** sets (on **Series**, **Mode**, words in the **Note**, words in the calendar event's title, or who is invited) that sends matching **Notes** to a **Destination**, or has them written with a **Template**.
_Avoid_: Automation, filter, workflow

**Template**:
A named set of instructions for a **Note**'s sections: which there are, what to focus on and how long they are. Built in, or written by the **Wearer**. A separate summary pass writes the sections after the **Items** are extracted, so a Template never changes an **Item**, the title or the one-liner.
_Avoid_: Prompt, preset, style, format

## Vocabulary

**Profile**:
What the **Wearer** tells the app about themselves: name, role and a vocabulary list of names and terms.
_Avoid_: Account, user settings, persona

**Note language**:
The language a **Note** is written in: the **Profile** setting Automatic (the language the **Wearer** mostly spoke in that **Recording**), English or Vietnamese. It never changes what was said: Evidence quotes stay verbatim.
_Avoid_: Output language, locale (that is the app's interface language)

**Spoken language**:
The language on-device transcription hears a **Recording** in, English or Vietnamese, chosen in Transcription settings next to On This iPhone or on the record screen, where it sets the **Live transcript** too, and defaulting to the first of the two in the iPhone's preferred languages. Neither the interface language nor the **Note language** sets it (ADR-0004). OpenAI transcription hears both.
_Avoid_: Recognition locale, input language

**Watch style**:
How the Watch app looks, picked in Watch Settings → Style: State wash (the default), Instrument or Big numbers. Every style has the same controls in the same places; it changes only colour, ring and type size (DESIGN.md, Watch).
_Avoid_: Theme, skin, appearance (that is light and dark)

**Learned term**:
A word the **Wearer** corrected in a transcript, remembered so later **Recordings** are transcribed with it.
_Avoid_: Correction (that is the act), dictionary entry, custom word

**Keywords**:
The up-to-50 names and terms sent with transcription: the **Wearer**'s name, the attendees, the **Profile** vocabulary and the **Learned terms**.
_Avoid_: Vocabulary (that is the **Profile**'s own list), hints

## Delivery

**Destination**:
A place outside WristNote that a **Note**, or some of its **Items**, is delivered to, such as Reminders, a **Webhook** or the share sheet.
_Avoid_: Integration, export target, connector, sink

**Webhook**:
The **Destination** that posts a ready **Note** to an `https` address the **Wearer** gives, so another service can act on it.
_Avoid_: Hook, callback, API

**Engine**:
The service that turns a **Recording** into a **Note**: Apple's models by default, or OpenAI with the **Wearer**'s own key. It works in two stages chosen apart (ADR-0004): transcription (audio to transcript) and writing (transcript to **Note**, and **Answers**); each stage runs on Apple or OpenAI. A word for code and docs: what the **Wearer** reads names the Engine itself ("OpenAI", "your OpenAI key", "Apple Intelligence", "this iPhone") and the stages ("Transcription", "Writing"), never "Engine".
_Avoid_: Provider, backend, model

## Wearer-facing words (en / vi)

What the **Wearer** reads, one word per concept on every surface (iPhone, Watch, Controls, Shortcuts, notifications). English is the development language; Vietnamese is plain and short, with no anglicism where a common word exists. "AI", "OpenAI", "Apple Intelligence", "iPhone", "Apple Watch" and "WristNote" stay as they are. The words live in the String Catalogs (`*.xcstrings`, one table per feature, `StringCatalogTests`); change a pair here and there together.

| English | Vietnamese | Note |
|---|---|---|
| Note | ghi chú | Never "memo". |
| Recording | bản ghi âm | The act is "ghi âm". |
| Mark (verb and noun) | Đánh dấu / điểm đánh dấu | Flagged Mark: "điểm đã đánh dấu"; its heading: "Đã đánh dấu". |
| Mode | Chế độ | |
| Memo / Meeting / Lecture | Ghi nhanh / Cuộc họp / Bài giảng | |
| Series | Chuỗi | Recurring calendar event. Keychain stays "Keychain" so the two never meet. |
| Template | mẫu | Built-in names are in the Note's language, not the interface's. |
| Standard | Chuẩn | The built-in **Template** a **Note** gets unless another is chosen. Code calls it `default`; the Wearer never reads "Default". |
| Rule | Quy tắc | |
| Destination | nơi nhận | |
| Item | mục | |
| Commitment | Cam kết | |
| Task | Việc cần làm | |
| Done / Not Done | Xong / Chưa xong | The tick on a to-do. |
| In Reminders | Đã có trong Lời nhắc | A to-do already added. |
| Priority: High / Medium / Low / None | Mức ưu tiên: Cao / Trung bình / Thấp / Không có | |
| Ask | Yêu cầu | Something someone asked of the **Wearer**. |
| Follow-up | Chờ phản hồi | What the **Wearer** waits on from someone else. |
| Decision | Quyết định | |
| Key Point | Ý chính | |
| Term / Review Question | Thuật ngữ / Câu hỏi ôn tập | Lecture. |
| Evidence | dẫn chứng | The button that replays it: "Nghe lại đoạn này". |
| Transcript | Bản chép lời | |
| Transcript Only | Chỉ bản chép lời | Writing setting: the **Note** is its transcript, with nothing written from it. |
| Spoken Language | Ngôn ngữ nói | Transcription settings and the record screen; what this iPhone hears. |
| Question / Answer | Câu hỏi / Câu trả lời | |
| Profile | Hồ sơ | |
| Vocabulary | Từ vựng | |
| Reminders / Calendar | Lời nhắc / Lịch | Apple's own words for the apps. |
| Webhook | Webhook | |
| Send Notes Automatically | Tự động gửi ghi chú | The settings page of the **Destinations** that receive **Notes** without being asked. |
| Double Tap | Chạm đúp | |
| Style / State wash / Instrument / Big numbers | Kiểu giao diện / Theo trạng thái / Đồng hồ đo / Số lớn | Watch Settings. |
| Undo / Pause / Resume / Stop | Hoàn tác / Tạm dừng / Tiếp tục / Dừng | |
| Retry | Thử lại | |
| Recording, Syncing, Waiting to process, Processing, Ready, Failed | Đang ghi âm, Đang đồng bộ, Chờ xử lý, Đang xử lý, Sẵn sàng, Không thành công | Note status. |
