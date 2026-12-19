#if DEBUG
  import AVFoundation
  import Foundation
  import NoteKit
  import TransferKit
  import os

  /// A short spoken Recording made on this iPhone with the speech
  /// synthesizer and received as if from the Watch, so the app's own Engine
  /// makes its Note: what the UI tests drive without a Watch.
  /// `-recordSpokenNote <UUID>` names the Note's ID.
  enum SpokenRecording {
    static let launchArgument = "-recordSpokenNote"

    /// The Note ID the launch arguments ask for, if any.
    static var requestedNoteID: UUID? {
      let arguments = ProcessInfo.processInfo.arguments
      guard let index = arguments.firstIndex(of: launchArgument),
        arguments.indices.contains(index + 1)
      else { return nil }
      return UUID(uuidString: arguments[index + 1])
    }

    static let text =
      "Remind me to send Lan the revised deck before Friday's design review. I also need to book the review room."

    /// Records the spoken Note when the launch arguments ask for one.
    @MainActor static func runIfAsked(
      receive: @escaping @Sendable (Chunk) async throws -> Void
    ) {
      guard let noteID = requestedNoteID else { return }
      let logger = Logger(category: "SpokenRecording")
      Task { @MainActor in
        do {
          let folder = FileManager.default.temporaryDirectory
            .appending(path: "SpokenChunks-\(noteID.uuidString)", directoryHint: .isDirectory)
          try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
          defer { try? FileManager.default.removeItem(at: folder) }
          let file = folder.appending(path: "0.m4a")
          let milliseconds = try await speak(to: file)
          try await receive(
            Chunk(
              metadata: ChunkMetadata(
                recording: RecordingStart(noteID: noteID, mode: .auto, noticeGiven: true),
                sequence: 0, startMilliseconds: 0, durationMilliseconds: milliseconds,
                isFinal: true, marks: []),
              file: file))
          logger.notice("Spoken Recording \(noteID, privacy: .public), \(milliseconds) ms")
        } catch {
          logger.error("Spoken Recording \(noteID, privacy: .public) failed: \(error)")
        }
      }
    }

    /// Writes the spoken text as AAC and returns its length.
    @MainActor private static func speak(to url: URL) async throws -> Int {
      let synthesizer = AVSpeechSynthesizer()
      let finish = SpeechFinish()
      synthesizer.delegate = finish
      let utterance = AVSpeechUtterance(string: text)
      utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
      var file: AVAudioFile?
      var frames: AVAudioFramePosition = 0
      var failure: (any Error)?
      // The synthesizer ends with its delegate's didFinish, not an empty
      // buffer, and stops calling back once it is released.
      await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
        finish.continuation = continuation
        synthesizer.write(utterance) { buffer in
          guard let buffer = buffer as? AVAudioPCMBuffer, buffer.frameLength > 0 else { return }
          do {
            if file == nil {
              file = try AVAudioFile(
                forWriting: url,
                settings: [
                  AVFormatIDKey: kAudioFormatMPEG4AAC,
                  AVSampleRateKey: buffer.format.sampleRate,
                  AVNumberOfChannelsKey: buffer.format.channelCount,
                  AVEncoderBitRateKey: 32_000,
                ],
                commonFormat: buffer.format.commonFormat,
                interleaved: buffer.format.isInterleaved)
            }
            try file?.write(from: buffer)
            frames += AVAudioFramePosition(buffer.frameLength)
          } catch {
            failure = error
          }
        }
      }
      withExtendedLifetime(synthesizer) {}
      if let failure { throw failure }
      guard let file, frames > 0 else { throw CocoaError(.fileWriteUnknown) }
      let milliseconds = Int(Double(frames) / file.processingFormat.sampleRate * 1000)
      file.close()
      return milliseconds
    }
  }

  /// Resumes the spoken Recording when the synthesizer has written it all.
  @MainActor private final class SpeechFinish: NSObject, AVSpeechSynthesizerDelegate {
    var continuation: CheckedContinuation<Void, Never>?

    nonisolated func speechSynthesizer(
      _ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance
    ) {
      Task { @MainActor in self.resume() }
    }

    nonisolated func speechSynthesizer(
      _ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance
    ) {
      Task { @MainActor in self.resume() }
    }

    private func resume() {
      continuation?.resume()
      continuation = nil
    }
  }
#endif
