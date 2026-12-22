import CaptureKit
import DesignKit
import NoteKit
import SwiftUI

/// First run: notifications, the Engine (its OpenAI key), then the optional Calendar and
/// Reminders, each the Settings page it is also reachable from. One page at a
/// time (DESIGN.md, Components): the step's glyph, a large left-aligned title, one or two
/// sentences in secondary, and one action at the bottom (with Not Now under it while the
/// key is missing). Every page is a grouped list led by that header, so it stays in place
/// from page to page; the last page's rows push Calendar and Reminders.
struct OnboardingView: View {
  @Environment(OnboardingModel.self) private var model
  @Environment(EngineSetupModel.self) private var engineSetup
  @Environment(CalendarSetupModel.self) private var calendarSetup
  @Environment(RemindersSetupModel.self) private var remindersSetup
  @Environment(RecordingSession.self) private var recording
  @AppStorage(RecordingNotice.etiquetteKey) private var etiquetteAcknowledged = false
  @Environment(\.motionPolicy) private var motion
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @State private var isSettingUpEngine = false
  /// Whether the page is taller than the space above the bottom bar, and
  /// scrolls under it.
  @State private var overflows = false
  /// How far the header sits in from the list's edge.
  @State private var headerLead: CGFloat = 0
  @ScaledMetric(relativeTo: .largeTitle) private var glyphSize: CGFloat = 52

  var body: some View {
    NavigationStack {
      page
        // A page taller than the screen gets a hard edge and an opaque bar,
        // so its words never read through or under the action; one that fits
        // shows no edge at all.
        .scrollEdgeEffectStyle(overflows ? .hard : .soft, for: .bottom)
        .onScrollGeometryChange(for: Bool.self) { geometry in
          geometry.contentSize.height
            > geometry.containerSize.height - geometry.contentInsets.top
            - geometry.contentInsets.bottom + 1
        } action: { _, overflowing in
          overflows = overflowing
        }
        .id(model.step)
        .transition(motion.transition)
        // One prominent action: on the key's page, until an Engine is ready,
        // adding the key is the step, and Not Now leaves it for later
        // (Recordings wait, and the Notes screen offers the key); then Continue.
        .safeAreaBar(edge: .bottom) {
          VStack(spacing: Spacing.xs) {
            if needsKey {
              ProminentButton("Add Key") { isSettingUpEngine = true }
              Button {
                Task { await advance() }
              } label: {
                Text("Not Now")
                  .frame(maxWidth: .infinity, minHeight: 44)
                  .contentShape(.rect)
              }
              .buttonStyle(.borderless)
            } else {
              ProminentButton(advanceTitle) { Task { await advance() } }
            }
          }
          .padding(.horizontal, Spacing.xl)
          .padding(.bottom, Spacing.s)
          .background {
            if overflows {
              Rectangle().fill(Color(.systemGroupedBackground)).ignoresSafeArea(edges: .bottom)
            }
          }
        }
        .animation(motion.animation(.reveal), value: model.step)
    }
    .interactiveDismissDisabled()
    .sheet(isPresented: $isSettingUpEngine) { EngineSetupView() }
  }

  /// The step's page: its header, the same on every page, then the last
  /// page's choices. The header starts where a row's words do, whatever
  /// margin the list keeps on this iPhone.
  private var page: some View {
    Form {
      Section {
        VStack(alignment: .leading, spacing: Spacing.l) {
          header
          switch model.step {
          case .permissions, nil: permissions
          case .engine: engine
          case .calendarAndReminders:
            Text("Both are optional.")
              .foregroundStyle(.secondary)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, headerLead)
        .onGeometryChange(for: CGFloat.self) {
          $0.frame(in: .global).minX
        } action: {
          headerLead = max(0, Spacing.xl - $0)
        }
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
      }
      if model.step == .calendarAndReminders {
        choices
      }
    }
  }

  /// The last page's choices: the optional settings, each row pushing its
  /// Settings page, then the one-time word on telling people, whose Got it
  /// counts on the Watch too.
  @ViewBuilder private var choices: some View {
    Section {
      NavigationLink {
        CalendarSettingsView()
      } label: {
        choice(
          "Calendar", detail: "Names Notes after your meetings.", systemImage: "calendar",
          isOn: calendarSetup.isOn)
      }
      NavigationLink {
        RemindersSettingsView()
      } label: {
        choice(
          "Reminders", detail: "Adds your to-dos.", systemImage: "checklist",
          isOn: remindersSetup.isOn)
      }
    }
    Section {
      let etiquette = VStack(alignment: .leading, spacing: Spacing.xs) {
        Text("Tell people you’re recording")
        EtiquetteText(mode: nil)
          .font(.subheadline)
          .foregroundStyle(.secondary)
      }
      // Without its glyph at accessibility sizes, as the rows above.
      if dynamicTypeSize.isAccessibilitySize {
        etiquette
      } else {
        Label {
          etiquette
        } icon: {
          Image(systemName: "person.2.wave.2")
        }
      }
      // An action row led by its glyph, as in Settings, so it never reads
      // as one more line of the words above.
      if !etiquetteAcknowledged {
        Button("Got it", systemImage: "hand.thumbsup") {
          withAnimation(motion.animation(.reveal)) { recording.acknowledgeEtiquette() }
        }
      }
    }
  }

  /// An optional setting's row: its name and what it does, then On or Off,
  /// trailing, or under them at accessibility sizes so no word breaks.
  @ViewBuilder private func choice(
    _ title: LocalizedStringKey, detail: LocalizedStringKey, systemImage: String, isOn: Bool
  ) -> some View {
    let state = isOn ? Text("On") : Text("Off")
    let name = VStack(alignment: .leading, spacing: Spacing.xs) {
      Text(title)
      Text(detail)
        .font(.subheadline)
        .foregroundStyle(.secondary)
      if dynamicTypeSize.isAccessibilitySize {
        state.foregroundStyle(.secondary)
      }
    }
    if dynamicTypeSize.isAccessibilitySize {
      name
    } else {
      LabeledContent {
        state
      } label: {
        Label {
          name
        } icon: {
          Image(systemName: systemImage)
        }
      }
    }
  }

  /// The step's glyph and title.
  @ViewBuilder private var header: some View {
    // In a box of one height, so the title sits in the same place on
    // every page, however tall the step's glyph is.
    Image(systemName: systemImage)
      .font(.system(size: glyphSize))
      .symbolRenderingMode(.hierarchical)
      .foregroundStyle(.primary)
      .frame(height: glyphSize * 1.4, alignment: .bottom)
      .accessibilityHidden(true)
    Text(title)
      .font(.largeTitle.bold())
      .foregroundStyle(.primary)
      .accessibilityAddTraits(.isHeader)
  }

  /// The key's page with no Engine ready: nothing else lets the Wearer on.
  private var needsKey: Bool { model.step == .engine && !engineSetup.isReady }

  private var advanceTitle: LocalizedStringKey {
    model.isOnLastStep ? "Done" : "Continue"
  }

  private var title: LocalizedStringKey {
    switch model.step {
    case .permissions, nil: "Notifications"
    case .engine: "Your OpenAI Key"
    case .calendarAndReminders: "Calendar & Reminders"
    }
  }

  private var systemImage: String {
    switch model.step {
    case .permissions, nil: "bell.badge.fill"
    case .engine: "key.fill"
    case .calendarAndReminders: "calendar"
    }
  }

  private func advance() async {
    await model.advance()
    if model.isFinished { dismiss() }
  }

  @ViewBuilder private var permissions: some View {
    Text(
      "Know when a Recording becomes a Note, with its to-dos, and when one needs you. Notifications show on your Watch too."
    )
    .foregroundStyle(.secondary)
  }

  @ViewBuilder private var engine: some View {
    engineText
      .foregroundStyle(.secondary)
    if engineSetup.hasOpenAIKey {
      // A status, not an action: the key is changed in Settings.
      Label("Your key is saved on this iPhone.", systemImage: "checkmark.circle.fill")
    } else if engineSetup.isReady {
      // Optional here, so quieter than the bottom action.
      Button("Add Key", systemImage: "key.fill") { isSettingUpEngine = true }
        .buttonStyle(.bordered)
    }
  }

  /// What makes Notes on this iPhone now, as EngineSelection plans both
  /// stages (ADR-0004): while one can't run, that Recordings wait comes
  /// first; once both can, who writes them.
  private var engineText: Text {
    let appleWrites = engineSetup.writers.first == .apple
    guard engineSetup.isReady else {
      if engineSetup.block != .openAIKeyNeeded, let problem = engineSetup.setupProblem {
        return Text(problem)
      }
      return appleWrites
        ? Text(
          "Apple Intelligence writes your Notes, and OpenAI transcribes your Recordings with your own key. Until you add it, they wait safely on this iPhone."
        )
        : Text(
          "OpenAI writes your Notes with your own key. Until you add it, Recordings wait safely on this iPhone."
        )
    }
    switch (appleWrites, engineSetup.hasOpenAIKey) {
    case (true, false):
      return Text(
        "Apple Intelligence writes your Notes on this iPhone. With your OpenAI key, OpenAI transcribes, and writes when this iPhone can’t."
      )
    case (true, true):
      return engineSetup.writers.contains(.openAI)
        ? Text(
          "Apple Intelligence writes your Notes on this iPhone, and OpenAI with your key when it can’t."
        )
        : Text("Apple Intelligence writes your Notes on this iPhone.")
    case (false, _):
      return Text("OpenAI writes your Notes with your own key.")
    }
  }
}
