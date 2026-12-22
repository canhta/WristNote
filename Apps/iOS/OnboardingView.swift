import DesignKit
import NoteKit
import SwiftUI

/// First run: notifications, the Engine (its OpenAI key), then the optional Calendar and
/// Reminders, each the Settings page it is also reachable from. One page at a
/// time (DESIGN.md, Components): the step's glyph, a large left-aligned title, one or two
/// sentences in secondary, and one action at the bottom (with Not Now under it while the
/// key is missing).
struct OnboardingView: View {
  @Environment(OnboardingModel.self) private var model
  @Environment(EngineSetupModel.self) private var engineSetup
  @Environment(CalendarSetupModel.self) private var calendarSetup
  @Environment(RemindersSetupModel.self) private var remindersSetup
  @Environment(\.motionPolicy) private var motion
  @Environment(\.dismiss) private var dismiss
  @State private var isSettingUpEngine = false
  @State private var isChoosingCalendar = false
  @State private var isChoosingReminders = false
  /// The height the page can fill above the bottom bar.
  @State private var visibleHeight: CGFloat = 0
  /// Whether the page is taller than that, and scrolls under the bar.
  @State private var overflows = false
  @ScaledMetric(relativeTo: .largeTitle) private var glyphSize: CGFloat = 52

  var body: some View {
    NavigationStack {
      ScrollView {
        // The page's block sits a little above the middle, its optical
        // centre: two parts of the free space above it, three below. When
        // it is taller than the screen it scrolls under the bottom bar,
        // behind its scroll edge.
        VStack(alignment: .leading, spacing: 0) {
          Spacer(minLength: Spacing.xl)
          Spacer(minLength: 0)
          page
          Spacer(minLength: Spacing.xl)
          Spacer(minLength: 0)
          Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: visibleHeight, alignment: .leading)
        .padding(.horizontal, Spacing.xl)
        .id(model.step)
        .transition(motion.transition)
      }
      .scrollBounceBehavior(.basedOnSize)
      // A page taller than the screen gets a hard edge, so its words never
      // read through the action; one that fits shows no edge at all.
      .scrollEdgeEffectStyle(overflows ? .hard : .soft, for: .bottom)
      .onScrollGeometryChange(for: Fit.self) { geometry in
        Fit(
          visibleHeight: geometry.containerSize.height - geometry.contentInsets.top
            - geometry.contentInsets.bottom,
          contentHeight: geometry.contentSize.height)
      } action: { _, fit in
        visibleHeight = max(fit.visibleHeight, 0)
        overflows = fit.contentHeight > fit.visibleHeight + 1
      }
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
      }
      .animation(motion.animation(.reveal), value: model.step)
    }
    .interactiveDismissDisabled()
    .sheet(isPresented: $isSettingUpEngine) { EngineSetupView() }
    .sheet(isPresented: $isChoosingCalendar) { SettingsSheet { CalendarSettingsView() } }
    .sheet(isPresented: $isChoosingReminders) { SettingsSheet { RemindersSettingsView() } }
  }

  /// How the page sits in the scroll view.
  private struct Fit: Equatable {
    let visibleHeight: CGFloat
    let contentHeight: CGFloat
  }

  /// The step's glyph, title and words.
  private var page: some View {
    VStack(alignment: .leading, spacing: Spacing.l) {
      Image(systemName: systemImage)
        .font(.system(size: glyphSize))
        .symbolRenderingMode(.hierarchical)
        .foregroundStyle(.primary)
        .accessibilityHidden(true)
      Text(title)
        .font(.largeTitle.bold())
        .accessibilityAddTraits(.isHeader)
      switch model.step {
      case .permissions, nil: permissions
      case .engine: engine
      case .calendarAndReminders: calendarAndReminders
      }
    }
  }

  /// The key's page with no Engine ready: nothing else lets the Wearer on.
  private var needsKey: Bool { model.step == .engine && !engineSetup.isReady }

  private var advanceTitle: LocalizedStringKey {
    model.isOnLastStep ? "Done" : "Continue"
  }

  private var title: LocalizedStringKey {
    switch model.step {
    case .permissions, nil: "Welcome to WristNote"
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
      "Notifications tell you when a Note is ready, with its to-dos, and when one needs you. They show on your Watch too."
    )
    .foregroundStyle(.secondary)
  }

  @ViewBuilder private var engine: some View {
    Text(engineText)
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

  /// Who writes Notes on this iPhone, as EngineSelection plans it: under
  /// Automatic, Apple Intelligence where it can run, OpenAI with the key
  /// otherwise (ADR-0004).
  private var engineText: LocalizedStringKey {
    let appleWrites = engineSetup.writers.first == .apple
    switch (appleWrites, engineSetup.hasOpenAIKey) {
    case (true, false):
      return
        "Apple Intelligence writes your Notes on this iPhone. With your OpenAI key, OpenAI transcribes, and writes when this iPhone can't."
    case (true, true):
      return engineSetup.writers.contains(.openAI)
        ? "Apple Intelligence writes your Notes on this iPhone, and OpenAI with your key when it can't."
        : "Apple Intelligence writes your Notes on this iPhone."
    case (false, true):
      return "OpenAI writes your Notes with your own key."
    case (false, false):
      return
        "OpenAI writes your Notes with your own key. Until you add it, Recordings wait safely on this iPhone."
    }
  }

  @ViewBuilder private var calendarAndReminders: some View {
    Text("Both are optional.")
      .foregroundStyle(.secondary)
    VStack(spacing: 0) {
      OnboardingChoice(
        title: "Calendar", detail: "Names Notes after your meetings.", systemImage: "calendar",
        isOn: calendarSetup.isOn
      ) { isChoosingCalendar = true }
      Divider().padding(.leading, Spacing.l)
      OnboardingChoice(
        title: "Reminders", detail: "Adds your to-dos.", systemImage: "checklist",
        isOn: remindersSetup.isOn
      ) { isChoosingReminders = true }
    }
    .background(.background.secondary, in: .rect(cornerRadius: Radius.card))
  }
}

/// An optional setting on the last onboarding page: its name and what it
/// does, On or Off, and a tap that opens its sheet.
private struct OnboardingChoice: View {
  let title: LocalizedStringKey
  let detail: LocalizedStringKey
  let systemImage: String
  let isOn: Bool
  let action: () -> Void
  /// One width for every row's glyph, so the names line up.
  @ScaledMetric(relativeTo: .body) private var glyphWidth: CGFloat = 28

  var body: some View {
    Button(action: action) {
      HStack {
        Label {
          VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(title)
            Text(detail)
              .font(.subheadline)
              .foregroundStyle(.secondary)
          }
        } icon: {
          Image(systemName: systemImage)
            .frame(width: glyphWidth)
        }
        .foregroundStyle(.primary)
        Spacer()
        Text(isOn ? LocalizedStringKey("On") : LocalizedStringKey("Off"))
          .foregroundStyle(.secondary)
        Image(systemName: "chevron.right")
          .font(.footnote.weight(.semibold))
          .foregroundStyle(.tertiary)
      }
      .padding(Spacing.l)
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
  }
}
