#if DEBUG
  import Foundation
  import NoteKit

  /// The simulator cannot run `transferUserInfo`, so launching with
  /// `-seedFixtureNotes` stores Notes, and one Note each queued, processing and failed, as if the iPhone had sent them:
  /// `xcrun simctl launch <device> com.canhta.wristnote.watchkitapp -seedFixtureNotes`.
  enum FixtureNotes {
    static let launchArgument = "-seedFixtureNotes"
    /// With the seed argument, also opens the newest Note for a screenshot.
    static var opensFirstNote: Bool {
      ProcessInfo.processInfo.arguments.contains("-openFirstNote")
    }

    /// Starts the home screen scrolled down to the Recent Notes.
    static var scrollsToRecent: Bool {
      ProcessInfo.processInfo.arguments.contains("-scrollToRecent")
    }

    @MainActor static func seedIfAsked(into notes: WatchNotes) {
      guard ProcessInfo.processInfo.arguments.contains(launchArgument) else { return }
      for summary in summaries { notes.received(summary) }
      for update in statuses { notes.received(update) }
    }

    /// One Note in each state a Note can wait in.
    static var statuses: [NoteStatusUpdate] {
      let now = Date.now
      return [
        NoteStatusUpdate(
          noteID: UUID(), recordedAt: now.addingTimeInterval(-30), status: .processing,
          isPartial: false),
        NoteStatusUpdate(
          noteID: UUID(), recordedAt: now.addingTimeInterval(-600), status: .queued,
          isPartial: true),
        NoteStatusUpdate(
          noteID: UUID(), recordedAt: now.addingTimeInterval(-1_800), status: .failed,
          isPartial: false),
      ]
    }

    static func item(
      _ kind: ItemKind, _ text: String, _ wristText: String, owner: Owner = .me, due: Date? = nil
    ) -> ItemContent {
      ItemContent(
        kind: kind, text: text, wristText: wristText, owner: owner, due: due, confidence: 0.9,
        evidence: Evidence(segmentIDs: [0], timestampMilliseconds: 0))
    }

    static var summaries: [NoteSummary] {
      let now = Date.now
      return [
        NoteSummary(
          noteID: UUID(), recordedAt: now.addingTimeInterval(-60),
          title: "Deck for Lan",
          oneLiner: "Send Lan the revised deck by Friday; Minh wants the budget numbers.",
          mode: .memo, isPartial: true,
          items: [
            item(
              .commitment, "Send Lan the revised deck before Friday's design review.",
              "Send Lan the revised deck", due: now.addingTimeInterval(4 * 86_400)),
            item(
              .ask, "Minh asked for the Q1 budget numbers by Thursday.",
              "Budget numbers for Minh", owner: .named("Minh")),
            item(
              .followUp, "Waiting on Hoa to confirm the meeting room.",
              "Hoa confirms the room", owner: .named("Hoa")),
            item(.decision, "The launch moves to May.", "Launch moves to May", owner: .others),
          ]),
        NoteSummary(
          noteID: UUID(), recordedAt: now.addingTimeInterval(-3_600),
          title: "Groceries and pharmacy", oneLiner: "Pick up medicine and milk on the way home.",
          mode: .memo, isPartial: false,
          items: [
            item(
              .commitment, "Pick up the prescription at the pharmacy.", "Pick up the prescription")
          ]),
        NoteSummary(
          noteID: UUID(), recordedAt: now.addingTimeInterval(-7_200),
          title: "Idea: wrist summaries", oneLiner: "Show Commitments first on the Watch.",
          mode: .memo, isPartial: false, items: []),
        NoteSummary(
          noteID: UUID(), recordedAt: now.addingTimeInterval(-86_400),
          title: "Older Note", oneLiner: "Not among the three most recent.", mode: .memo,
          isPartial: false,
          items: []),
      ]
    }
  }
#endif
