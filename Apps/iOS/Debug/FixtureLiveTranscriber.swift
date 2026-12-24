#if DEBUG
  import Foundation
  import NoteKit

  /// What `-silentMicrophone` hears: a scripted talk, a word at a time, so the
  /// live transcript has something to show in the simulator; in Vietnamese
  /// with `-fixtureVietnamese`, and it fails
  /// after six seconds with `-noLiveTranscript`.
  struct FixtureLiveTranscriber: LiveTranscriber {
    struct Unavailable: Error {}

    private static let english = [
      "Good morning, everyone.", "The home page design is done.",
      "Huy, can you send me the vendor list before Thursday?",
      "I’ll book the room for the follow-up next week.",
      "We keep the sign-in as it is for now, and look at it again after the launch.",
      "One open question is who tells the customers about the new prices.",
    ]
    private static let vietnamese = [
      "Chào mọi người, mình bắt đầu nhé.", "Bên mình đã xong phần thiết kế trang chủ.",
      "Anh Hùng gửi giúp mình tài liệu đối tác trước thứ Năm được không?",
      "Mình sẽ đặt phòng cho buổi họp tuần sau.",
      "Phần đăng nhập giữ nguyên, sau khi ra mắt mình xem lại.",
    ]

    func hear(
      _ audio: AsyncStream<[Float]>, sampleRate: Double
    ) -> AsyncThrowingStream<LiveTranscriberEvent, any Error> {
      let launch = DebugLaunch.current
      return AsyncThrowingStream { continuation in
        let work = Task {
          let talk = launch.isVietnamese ? Self.vietnamese : Self.english
          var words: [LiveTranscriberEvent] = []
          for sentence in talk + talk + talk {
            var said = ""
            for word in sentence.split(separator: " ") {
              said += said.isEmpty ? String(word) : " " + word
              words.append(.guess(said))
            }
            words.append(.final(said))
          }
          continuation.yield(.listening)
          var next = words.makeIterator()
          var buffers = 0
          // A word every two buffers, so it stops with the audio.
          for await _ in audio {
            buffers += 1
            if buffers == 60, launch.hasNoLiveTranscript {
              continuation.finish(throwing: Unavailable())
              return
            }
            guard buffers.isMultiple(of: 2), let event = next.next() else { continue }
            continuation.yield(event)
          }
          continuation.finish()
        }
        continuation.onTermination = { _ in work.cancel() }
      }
    }
  }
#endif
