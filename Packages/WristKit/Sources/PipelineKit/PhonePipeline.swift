#if os(iOS)
  import DestinationKit
  import EngineKit
  import Foundation
  import NoteKit
  import SwiftData
  import TransferKit
  import UserNotifications
  import os

  /// The iPhone pipeline as the app runs it, assembled once: the Note
  /// pipeline and the question answerer on one Engine, Chunks and requests
  /// from the Watch, the Watch's Template names, the Note's notifications,
  /// and the scheduler that decides when the work runs. Debug fixtures build
  /// it too, swapping only the Engine and the calendar.
  ///
  /// Kept alive by the app, because WCSession and the notification center
  /// hold their delegates weakly.
  public final class PhonePipeline: Sendable {
    /// What the app's screens ask of the pipeline about Notes.
    public let commands: NoteCommands
    /// Told the next calendar event, for the Template the Watch names.
    public let templateNames: WatchTemplateNamesPublisher
    private let scheduler: PipelineScheduler
    private let link: PhoneChunkLink
    private let responses: NotificationResponses
    private static let logger = Logger(category: "PhonePipeline")

    /// - Parameters:
    ///   - engine: The Engine Notes and Answers are made with; throws why
    ///     while none can run.
    ///   - calendar: The calendar events are read from; nil while calendar
    ///     context is off.
    ///   - noteDataRemoved: Removes what the Engine keeps for a Note outside
    ///     the pipeline, when the Note or its audio goes.
    ///   - noteDeleted: Called with each Note the Wearer deletes, on either
    ///     device.
    ///   - openNote: Opens a Note's link, for a tap on its notification.
    ///   - watchReachChanged: Called with whether the session reaches a Watch
    ///     app, whenever that may have changed.
    ///   - etiquetteAcknowledgedOnWatch: Called when the Wearer's etiquette
    ///     Got it on the Watch arrives.
    @MainActor public init(
      modelContainer: ModelContainer,
      chunkDirectory: URL,
      audioDirectory: URL,
      engine: @escaping @Sendable () throws(EngineSelection.Block) -> any Engine,
      speakers: any SpeakerFinder,
      destinations: [any Destination],
      calendar: @escaping @Sendable () -> (any CalendarSource)?,
      notifier: any NoteNotifier = UserNotificationNotifier(),
      noteDataRemoved: @escaping @Sendable (UUID) throws -> Void,
      noteDeleted: @escaping @Sendable (UUID) -> Void,
      openNote: @escaping @MainActor @Sendable (URL) -> Void,
      watchReachChanged: @escaping @Sendable (Bool) -> Void,
      etiquetteAcknowledgedOnWatch: @escaping @Sendable () -> Void
    ) {
      let inbox = ChunkInbox(directory: chunkDirectory)
      let outbox = WatchOutbox.default
      let pipeline = NotePipeline(
        modelContainer: modelContainer,
        inbox: inbox,
        audioDirectory: audioDirectory,
        engine: engine,
        speakers: speakers,
        destinations: destinations,
        retention: { AudioRetention.stored() },
        profile: { Profile.stored() },
        rules: { Rule.stored() },
        templates: { TemplateSettings.stored() },
        calendar: calendar,
        audioRemoved: { outbox.sendEvidenceExpiry(of: $0) },
        watch: outbox,
        notifier: notifier,
        showsNoteText: { NotificationSettings().showsNoteText },
        noteDataRemoved: noteDataRemoved,
        noteDeleted: noteDeleted
      )
      let scheduler = PipelineScheduler(
        pipeline: pipeline, network: NetworkPathMonitor(),
        backgroundRuns: BackgroundProcessingRuns())
      let commands = NoteCommands(pipeline: pipeline, scheduler: scheduler)
      let answerer = QuestionAnswerer(
        modelContainer: modelContainer, audioDirectory: audioDirectory, engine: engine)
      let templateNames = WatchTemplateNamesPublisher(
        modelContainer: modelContainer,
        send: { outbox.send($0) })
      self.commands = commands
      self.scheduler = scheduler
      self.templateNames = templateNames
      link = PhoneChunkLink(
        receiver: ChunkReceiver(inbox: inbox, receipts: SessionReceiptChannel()),
        outbox: outbox,
        received: { chunk in Task { try? await commands.receive(chunk) } },
        deletionRequested: { noteID in Task { await commands.delete(noteID: noteID) } },
        retryRequested: { noteID in Task { await commands.retry(noteID: noteID) } },
        deliveryRequested: { request in
          Task {
            await commands.deliver(
              noteID: request.noteID, to: request.destination, notifyingFailure: false)
          }
        },
        questionAsked: { question in
          Task {
            let result = await answerer.answer(question)
            await WatchAnswers(outbox: outbox).send(result.reply, clips: result.clipFiles)
          }
        },
        etiquetteAcknowledged: etiquetteAcknowledgedOnWatch,
        watchReachChanged: { reachesWatch in
          watchReachChanged(reachesWatch)
          if reachesWatch { Task { await templateNames.resend() } }
        }
      )
      responses = NotificationResponses(commands: commands, openNote: openNote)
      UNUserNotificationCenter.current().delegate = responses
    }

    /// Acts on what happened to the app. A launch also starts taking Chunks
    /// from the Watch and keeping its Template names current.
    public func handle(_ event: PipelineEvent) async {
      if case .launched = event {
        link.activate()
        await templateNames.start()
      }
      await scheduler.handle(event)
    }
  }

  /// Takes what the Wearer does with a Note's notification, on the iPhone or
  /// on the Watch for a button that runs here: a tap opens the Note, where its
  /// problem shows in context; a remedy, such as Add Key or Review, opens the
  /// Note and the remedy's screen over it; a deliver button, such as Add to
  /// Reminders or Try Again, delivers it; Retry makes the Note again.
  private final class NotificationResponses: NSObject, UNUserNotificationCenterDelegate,
    Sendable
  {
    private let commands: NoteCommands
    private let openNote: @MainActor @Sendable (URL) -> Void

    init(commands: NoteCommands, openNote: @escaping @MainActor @Sendable (URL) -> Void) {
      self.commands = commands
      self.openNote = openNote
    }

    /// Finishes on the main actor: UIKit takes its snapshot of the app inside
    /// `completionHandler`, and ends the app when that is on another thread,
    /// where the `async` form of this method calls it.
    func userNotificationCenter(
      _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
      withCompletionHandler completionHandler: @escaping @Sendable () -> Void
    ) {
      let noteID = (response.notification.request.content.userInfo["noteID"] as? String)
        .flatMap(UUID.init)
      let action = response.actionIdentifier
      Task { @MainActor in
        if let noteID { await act(on: action, noteID: noteID) }
        completionHandler()
      }
    }

    private func act(on action: String, noteID: UUID) async {
      let remedy = NoteNotification.remedy(ofAction: action)
      if let destination = NoteNotification.destination(ofAction: action) {
        await commands.deliver(noteID: noteID, to: destination, notifyingFailure: true)
      } else if action == NoteNotification.retryActionIdentifier {
        await commands.retry(noteID: noteID)
      } else if action == UNNotificationDefaultActionIdentifier || remedy != nil {
        // The note list opens a Note link; the app is in the foreground now.
        guard let link = NoteLink.url(for: noteID, opening: remedy) else { return }
        await openNote(link)
      }
    }
  }
#endif
