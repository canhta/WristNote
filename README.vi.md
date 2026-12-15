# WristNote

Chạm vào Apple Watch để ghi âm một ghi nhớ nhanh, một cuộc họp hay một buổi học. iPhone biến bản ghi đó thành một ghi chú viết cho chính bạn: bạn đã hứa làm gì, người khác nhờ bạn việc gì, bạn đang chờ ai việc gì, và mỗi dòng đều kèm đoạn âm thanh làm bằng chứng.

[![CI](https://github.com/canhta/WristNote/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/canhta/WristNote/actions/workflows/ci.yml)
[![License: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE)
![Platforms: iOS 27, watchOS 27](https://img.shields.io/badge/platforms-iOS%2027%20%7C%20watchOS%2027-lightgrey.svg)
![Swift 6](https://img.shields.io/badge/Swift-6-orange.svg)

[English](README.md)

<p>
  <img src="docs/images/watch-recording.png" alt="Watch đang ghi một memo: đồng hồ 0:14, nút Mark, nút Tạm dừng và nút Dừng" height="260">
  <img src="docs/images/iphone-notes-light.png" alt="Danh sách Notes trên iPhone, có sự kiện lịch sắp tới và nút Record on Watch" height="260">
  <img src="docs/images/iphone-note-dark.png" alt="Một Note ở chế độ tối: một khoảnh khắc đã đánh dấu, các Commitment và Ask, mỗi dòng có nút phát Evidence" height="260">
  <img src="docs/images/watch-ask-answer.png" alt="Watch trả lời câu hỏi 'What did Minh want by Thursday?' kèm Evidence để nghe lại" height="260">
</p>

WristNote chưa có trên App Store. Khi phát hành, ứng dụng sẽ có tên "WristNote: AI Note Taker".

Các thuật ngữ trong ngoặc bên dưới giữ nguyên tiếng Anh vì code, issue và [GLOSSARY.md](GLOSSARY.md) dùng đúng những từ đó.

## WristNote làm gì

Bạn bắt đầu một bản ghi (Recording) từ ứng dụng trên Watch, complication trên mặt đồng hồ, một Control hoặc nút Action, và dừng bằng một lần chạm. Trong lúc bạn còn đang ghi, âm thanh đã được chuyển sang iPhone theo từng đoạn 30 giây (Chunk). Khi bạn dừng, iPhone viết ghi chú (Note) rồi gửi ngược về cổ tay bạn kèm một thông báo.

Mỗi bản ghi có một chế độ (Mode):

- Memo: một ý nghĩ ngắn thành tiêu đề, một câu tóm tắt và danh sách việc cần làm.
- Meeting: những việc bạn hứa làm (Commitment), những việc người khác nhờ bạn (Ask), những việc bạn đang chờ người khác (Follow-up), các quyết định và ý chính. Mỗi dòng (Item) ghi rõ ai phụ trách và hạn chót nếu có người nói ra ("trước thứ Sáu" được đổi thành ngày cụ thể).
- Lecture: ý chính, thuật ngữ và câu hỏi ôn tập.
- Auto: chế độ được chọn sau khi ghi xong (bản ghi từ hai phút trở xuống là memo).

Trong lúc ghi, bạn có thể đánh dấu (Mark) một khoảnh khắc quan trọng. Ghi chú sẽ tóm tắt những gì được nói quanh khoảnh khắc đó. Mỗi dòng đều dẫn nguồn (Evidence), tức là những đoạn âm thanh (Segment) mà nó được rút ra, và bạn có thể nghe lại ngay trên iPhone hoặc Watch.

Trên Watch, bạn đọc ghi chú theo từng trang, thêm các dòng vào Reminders, xoá ghi chú, hoặc đọc một câu hỏi (Question) về ghi chú đó ("Minh cần gì trước thứ Năm?") và nhận câu trả lời ngắn kèm đoạn âm thanh làm bằng chứng.

Trên iPhone, ghi chú được xếp theo ngày, lọc được theo chế độ và tìm được theo nội dung bản chép lời. Bản ghi thực hiện trong lúc có sự kiện lịch sẽ lấy tiêu đề và người tham dự của sự kiện đó; các ghi chú của cùng một sự kiện lặp lại được gom vào một chuỗi (Series).

Ghi chú được gửi đến các đích (Destination):

- Reminders: các Commitment của bạn, kèm hạn chót và đường dẫn về ghi chú, vào danh sách bạn chọn.
- Bảng chia sẻ (share sheet), để gửi sang Notes, Mail hay ứng dụng khác.
- Shortcuts: `Get Latest Note` và `Get Notes in Series`, cùng `Start Recording` và `Toggle Recording`.

Một quy tắc (Rule) tự gửi những ghi chú phù hợp đến một đích: "khi ghi chú thuộc Series X, có Mode Y hoặc chứa từ Z".

WristNote nhắm tới tiếng Anh, tiếng Anh giọng Việt và lời nói trộn tiếng Việt với tiếng Anh. Giao diện tiếng Việt đầy đủ đang được làm ([#51](https://github.com/canhta/WristNote/issues/51)).

## Quyền riêng tư

- WristNote không có máy chủ riêng và không cần tài khoản. Ứng dụng chỉ kết nối với dịch vụ của Apple và, nếu bạn nhập khoá, với OpenAI.
- Hiện tại, phần biến âm thanh thành ghi chú (Engine) là OpenAI, được gọi trực tiếp từ iPhone bằng khoá API của chính bạn (`gpt-transcribe` để chép lời). Khoá nằm trong Keychain của iPhone với lớp `AfterFirstUnlockThisDeviceOnly`: không đồng bộ sang máy khác và không bao giờ hiện lại. Trước khi dữ liệu rời khỏi máy, ứng dụng cho bạn biết dịch vụ nào sẽ xử lý âm thanh.
- Engine của Apple đang được lên kế hoạch: chép lời ngay trên máy và dùng Foundation Models của Apple qua Private Cloud Compute, không cần khoá, không tốn phí, trên các iPhone hỗ trợ Apple Intelligence ([#21](https://github.com/canhta/WristNote/issues/21), [ADR-0001](docs/adr/0001-no-backend-apple-ai-with-optional-byok.md)).
- Âm thanh trên Watch chỉ bị xoá sau khi iPhone xác nhận đã nhận. Trên iPhone, bạn chọn giữ âm thanh bao lâu: xoá sau khi xử lý, 7 ngày, hoặc giữ lại.
- Ghi chú và âm thanh được lưu với lớp bảo vệ tệp `completeUntilFirstUserAuthentication`, để iPhone vẫn viết xong ghi chú khi đang khoá trong túi ([ADR-0006](docs/adr/0006-file-protection-until-first-unlock.md)).
- Log chỉ chứa ID, thời lượng và mức sử dụng. Bản chép lời, âm thanh và nội dung ghi chú không bao giờ vào log.
- Màn hình mức sử dụng cho biết khoá của bạn đã tiêu bao nhiêu mỗi tháng, tính theo phút âm thanh và token.

## Kiến trúc

Hai ứng dụng mỏng (iPhone, Watch) và một target widget cùng dùng một Swift package, `Packages/WristKit`, chia mỗi ranh giới thành một module:

| Module | Chạy trên | Nội dung |
|---|---|---|
| NoteKit | cả hai | Mô hình miền: Note, Recording, Item, Series, Rule, Profile |
| CaptureKit | Watch | Ghi từ micro, xoay Chunk 30 giây, giữ an toàn Chunk đang mở khi ứng dụng bị tắt |
| TransferKit | cả hai | Chuyển Chunk từ Watch sang iPhone, biên nhận, ghép lại, gửi tin về Watch |
| EngineKit | iPhone | Protocol `Engine` và Engine OpenAI, prompt, cấu hình model |
| DestinationKit | iPhone | Protocol `Destination`, Reminders, văn bản chia sẻ, Shortcuts |
| PipelineKit | iPhone | Chunk → Segment → Engine → ghi chú đã kiểm tra và lưu → Watch và các Destination |

```mermaid
flowchart LR
  subgraph Watch
    R[Recorder<br/>CaptureKit] --> C[(Chunk trên đĩa)]
  end
  subgraph iPhone
    I[Hộp nhận Chunk<br/>TransferKit] --> P[Pipeline<br/>PipelineKit]
    P --> E[Engine<br/>EngineKit]
    E --> P
    P --> S[(Note đã lưu<br/>SwiftData)]
    P --> D[Destination<br/>Reminders, chia sẻ, Shortcuts]
  end
  C -- transferFile --> I
  I -- biên nhận --> C
  P -- transferUserInfo + thông báo --> W[Note trên Watch]
```

Một Chunk chỉ rời ổ đĩa của Watch sau khi biên nhận về tới. Engine và Destination là các adapter nằm sau protocol, nên phần ghi âm, phần lưu trữ và Rule không cần biết adapter nào đang chạy ([ADR-0004](docs/adr/0004-engines-and-destinations-are-seams.md)).

[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) (tiếng Anh) mô tả luồng xử lý chi tiết hơn và dẫn tới mọi ADR và tài liệu nghiên cứu.

## Bắt đầu

Bạn cần:

- Máy Mac có Xcode 27 (SDK iOS 27 và watchOS 27)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). Tệp `.xcodeproj` được sinh từ `project.yml` và không nằm trong git.
- Để chạy trên máy thật: một iPhone chạy iOS 27 đã ghép với Apple Watch chạy watchOS 27, và một khoá API OpenAI.

```sh
git clone https://github.com/canhta/WristNote.git
cd WristNote
xcodegen generate
open WristNote.xcodeproj
```

Hai simulator phải được ghép với nhau. Tạo một lần:

```sh
xcrun simctl pair \
  "$(xcrun simctl create 'WristNote Watch' com.apple.CoreSimulator.SimDeviceType.Apple-Watch-SE-3-44mm)" \
  "$(xcrun simctl create 'WristNote iPhone' com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro)"
```

Build cả hai ứng dụng từ dòng lệnh:

```sh
xcodebuild -scheme WristNote -destination 'platform=iOS Simulator,name=WristNote iPhone' build
xcodebuild -scheme 'WristNote Watch App' -destination 'platform=watchOS Simulator,name=WristNote Watch' build
```

Simulator không chạy ổn định `transferFile`, `transferUserInfo`, việc ghi âm khi hạ tay hay Apple Intelligence. Những gì phụ thuộc vào chúng phải được kiểm tra trên máy thật.

## Kiểm thử và Eval

```sh
swift test --package-path Packages/WristKit       # bộ kiểm thử nhanh
swift build --package-path Eval && swift test --package-path Eval
swift format lint --strict --recursive Apps Packages Eval   # không được in ra gì
```

CI chạy tất cả các lệnh trên và build cả hai ứng dụng cho mỗi lần push và mỗi pull request từ fork.

`Eval/` là công cụ dòng lệnh trên macOS, chấm điểm một Engine trên các bản ghi mẫu có ghi chú chuẩn (gold Note): tỉ lệ bắt được Commitment, số Item bịa ra, loại và người phụ trách của Item, và chi phí. Có hai bộ mẫu ([ADR-0008](docs/adr/0008-eval-dev-set-and-golden-set.md)):

- dev: bản ghi tổng hợp. Prompt được chỉnh trên bộ này, mọi bản chép lời và Item đều xem được.
- golden: bản ghi thật có ghi chú chuẩn đã được người duyệt, chỉ dùng khi cần quyết định giữa các Engine, model hoặc phiên bản prompt. Vì có giọng nói của người khác, bộ này chỉ nằm trong thư mục `Eval/Fixtures/golden` (git bỏ qua) trên máy của người bảo trì và không bao giờ được commit. Lần chạy golden chỉ in tổng điểm và lưu một bản ghi vào `Eval/Results/`.

Chạy thật sẽ gọi OpenAI và cần khoá trong `privates/.env` (git bỏ qua tệp này):

```sh
swift run --package-path Eval eval --env privates/.env              # bộ dev
swift run --package-path Eval eval --env privates/.env --show-items # kèm bản chép lời và Item
```

## Tình trạng và lộ trình

v1 được xây theo đặc tả ở [#1](https://github.com/canhta/WristNote/issues/1) và đã chạy trọn luồng với Engine OpenAI. Những việc còn lại trước khi phát hành nằm trong [các issue đang mở](https://github.com/canhta/WristNote/issues), chủ yếu là:

- Engine của Apple và tự chọn Engine ([#21](https://github.com/canhta/WristNote/issues/21)), cùng tính năng hỏi đáp trên Engine đó ([#43](https://github.com/canhta/WristNote/issues/43))
- Bộ bản ghi thật và báo cáo Eval để chọn model ([#9](https://github.com/canhta/WristNote/issues/9), [#20](https://github.com/canhta/WristNote/issues/20))
- Thử nghiệm trên Apple Watch SE 3 thật: ghi âm khi hạ tay và chuyển Chunk ([#7](https://github.com/canhta/WristNote/issues/7))
- Giao diện tiếng Việt ([#51](https://github.com/canhta/WristNote/issues/51))

[CHANGELOG.md](CHANGELOG.md) liệt kê những gì đã có trong v1.

## Đóng góp

Bạn có thể báo lỗi, đặt câu hỏi hoặc gửi pull request. Hãy đọc [CONTRIBUTING.md](CONTRIBUTING.md) trước: tài liệu này nói cách cài đặt, các bước kiểm tra một thay đổi phải qua và các quy tắc của codebase. Lỗ hổng bảo mật xin báo riêng theo [SECURITY.md](SECURITY.md). Mọi người tham gia đều theo [Quy tắc ứng xử](CODE_OF_CONDUCT.md).

## Dành cho AI agent

[AGENTS.md](AGENTS.md) (cũng được nạp qua [CLAUDE.md](CLAUDE.md)) là hướng dẫn làm việc cho các coding agent: cấu trúc thư mục, lệnh, quy tắc bắt buộc và cách xử lý một ticket. Agent cần đọc tệp đó, [GLOSSARY.md](GLOSSARY.md) và [docs/adr/](docs/adr/) trước khi sửa code.

## Giấy phép

Apache License 2.0. Xem [LICENSE](LICENSE) và [NOTICE](NOTICE).
