# WristNote

Chạm vào Apple Watch để ghi âm. iPhone sẽ viết cho bạn một ghi chú: bạn đã hứa gì, người khác nhờ bạn gì và bạn đang chờ ai việc gì.

[![CI](https://github.com/canhta/WristNote/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/canhta/WristNote/actions/workflows/ci.yml)
[![License: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE)
![iOS 27 | watchOS 27](https://img.shields.io/badge/platforms-iOS%2027%20%7C%20watchOS%2027-lightgrey.svg)

![WristNote trên Watch và iPhone: đang ghi âm, danh sách ghi chú, một ghi chú và câu trả lời trên cổ tay](docs/images/hero.png)

- Bắt đầu và dừng ghi một memo, cuộc họp hay buổi học chỉ bằng một chạm trên Watch, một Control hoặc nút Action.
- Mỗi ghi chú liệt kê việc bạn đã hứa, việc người khác nhờ bạn và việc bạn đang chờ. Dòng nào cũng nghe lại được đoạn âm thanh gốc.
- Ghi chú được gửi về cổ tay. Bạn có thể hỏi bằng giọng nói và nhận câu trả lời ngắn.
- Việc đã hứa được thêm vào Reminders. Bạn có thể chia sẻ ghi chú, hoặc tự động chuyển đi bằng Rule và Shortcuts.
- Không cần tài khoản, không có máy chủ riêng. Hiện ứng dụng dùng khoá OpenAI của chính bạn, lưu trong Keychain của iPhone. Lựa chọn miễn phí dùng Apple Intelligence đang được làm ([#21](https://github.com/canhta/WristNote/issues/21)).

Ứng dụng chưa có trên App Store. Khi phát hành sẽ có tên "WristNote: AI Note Taker".

## Chạy thử

Bạn cần Xcode 27 và [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
git clone https://github.com/canhta/WristNote.git && cd WristNote
xcodegen generate
swift test --package-path Packages/WristKit
open WristNote.xcodeproj
```

Chạy scheme `WristNote` trên iPhone đã ghép với Watch, rồi nhập khoá OpenAI trong ứng dụng. Simulator không chuyển âm thanh từ Watch sang iPhone ổn định.

[Kiến trúc](docs/ARCHITECTURE.md) · [Đóng góp](CONTRIBUTING.md) · [Bảo mật](SECURITY.md) · [English](README.md) · [Giấy phép](LICENSE) · [Cho AI agent](AGENTS.md)
