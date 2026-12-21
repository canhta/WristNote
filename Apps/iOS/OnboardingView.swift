import DesignKit
import NoteKit
import SwiftUI

/// First run: notifications, the Engine (its OpenAI key), then the optional Calendar and
/// Reminders, each the Settings page it is also reachable from. One page at a
/// time (DESIGN.md, Components): the voice ring fills a step at a time around the step's
/// glyph, a large left-aligned title, one or two sentences, and one action at the bottom
/// (with Not Now under it while the key is missing).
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

  var body: some View {
    NavigationStack {
      GeometryReader { proxy in
        ScrollView {
          // The page's block sits a little above the middle, its optical
          // centre: two parts of the free space above it, three below. When
          // it is taller than the screen it simply scrolls.
          VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: Spacing.xl)
            Spacer(minLength: 0)
            page
            Spacer(minLength: Spacing.xl)
            Spacer(minLength: 0)
            Spacer(minLength: 0)
          }
          .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .leading)
          .padding(.horizontal, Spacing.xl)
          .id(model.step)
          .transition(motion.transition)
        }
        .scrollBounceBehavior(.basedOnSize)
      }
      // One prominent action, in a bar the content never scrolls under: on
      // the key's page, until an Engine is ready, adding the key is the step,
      // and Not Now leaves it for later (Recordings wait, and the Notes
      // screen offers the key); then Continue.
      .safeAreaBar(edge: .bottom) {
        VStack(spacing: Spacing.s) {
          if needsKey {
            ProminentButton("Add Key") { isSettingUpEngine = true }
            Button("Not Now") { Task { await advance() } }
              .controlSize(.large)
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

  /// The step's ring, title and words.
  private var page: some View {
    VStack(alignment: .leading, spacing: Spacing.l) {
      OnboardingRing(progress: progress, systemImage: systemImage)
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

  /// How much of onboarding is done once this step is: the ring fills a third at a time.
  private var progress: Double {
    let steps = Onboarding.Step.allCases
    guard let step = model.step, let index = steps.firstIndex(of: step) else { return 1 }
    return Double(index + 1) / Double(steps.count)
  }

  private func advance() async {
    await model.advance()
    if model.isFinished { dismiss() }
  }

  @ViewBuilder private var permissions: some View {
    Text("Notifications tell you when a Note is ready, with its to-dos, and when one needs you.")
    Text("They show on your Watch too. The Watch asks for the microphone when you first record.")
      .foregroundStyle(.secondary)
  }

  @ViewBuilder private var engine: some View {
    if engineSetup.isReady && !engineSetup.hasOpenAIKey {
      Text(
        "Apple Intelligence writes your Notes on this iPhone. With your OpenAI key, OpenAI transcribes, and writes when this iPhone can't."
      )
      .foregroundStyle(.secondary)
      // Optional here, so quieter than the bottom action.
      Button("Add Key", systemImage: "key.fill") { isSettingUpEngine = true }
        .buttonStyle(.bordered)
    } else {
      openAIEngine
    }
  }

  @ViewBuilder private var openAIEngine: some View {
    if engineSetup.hasOpenAIKey {
      Text("OpenAI writes your Notes with your own key.")
        .foregroundStyle(.secondary)
      // A status, not an action: the key is changed in Settings.
      Label("Your key is saved on this iPhone.", systemImage: "checkmark.circle.fill")
    } else {
      Text(
        "OpenAI writes your Notes with your own key. Until you add it, Recordings wait safely on this iPhone."
      )
      .foregroundStyle(.secondary)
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

/// The onboarding illustration: the voice ring, in lime, filling a step at a time
/// around the step's glyph.
private struct OnboardingRing: View {
  let progress: Double
  let systemImage: String
  @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 72

  var body: some View {
    ZStack {
      VoiceRing(.progress(progress), tint: Palette.accent, presentation: .resting)
      Image(systemName: systemImage)
        .font(.title.weight(.semibold))
        .foregroundStyle(Palette.accent)
    }
    .frame(width: size, height: size)
    .accessibilityHidden(true)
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
