import DesignKit
import NoteKit
import SwiftUI

/// First run: notifications, the Engine (its OpenAI key), then the optional Calendar and
/// Reminders, each shown in the settings sheet it is also reachable from. One page at a
/// time (DESIGN.md, Components): the voice ring fills a step at a time around the step's
/// glyph, a large left-aligned title, one or two sentences, and Continue at the bottom.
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
      ScrollView {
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
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Spacing.xl)
        .padding(.top, Spacing.xxl)
        .id(model.step)
        .transition(motion.transition)
      }
      .scrollBounceBehavior(.basedOnSize)
      .safeAreaInset(edge: .bottom) {
        Button {
          Task { await advance() }
        } label: {
          Text(
            model.step?.isOptional == true
              ? LocalizedStringKey("Done") : LocalizedStringKey("Continue")
          )
          .frame(maxWidth: .infinity)
        }
        .buttonStyle(.glassProminent)
        .tint(Palette.accentFill)
        .controlSize(.large)
        .disabled(!model.canAdvance(engineReady: engineSetup.isReady))
        .padding(.horizontal, Spacing.xl)
        .padding(.bottom, Spacing.s)
      }
      .animation(motion.animation(.reveal), value: model.step)
    }
    .interactiveDismissDisabled()
    .sheet(isPresented: $isSettingUpEngine) { EngineSetupView() }
    .sheet(isPresented: $isChoosingCalendar) { CalendarSettingsView() }
    .sheet(isPresented: $isChoosingReminders) { RemindersSettingsView() }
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
    case .permissions, nil: "bell.badge"
    case .engine: "key"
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
    Text("While you record, the ring on your Watch moves with your voice.")
    Text(
      "A Note is announced by a notification, which also reaches your Watch. Continue asks to send you notifications. The Watch asks for the microphone the first time you record."
    )
    .foregroundStyle(.secondary)
  }

  @ViewBuilder private var engine: some View {
    if engineSetup.isReady && !engineSetup.hasOpenAIKey {
      Text(
        "Apple Intelligence turns your Recordings into Notes on this iPhone, with nothing to set up. With your own OpenAI key, OpenAI transcribes your Recordings, and writes Notes when this iPhone can't."
      )
      .foregroundStyle(.secondary)
      Button("Add Your OpenAI Key", systemImage: "key") { isSettingUpEngine = true }
        .buttonStyle(.bordered)
    } else {
      openAIEngine
    }
  }

  @ViewBuilder private var openAIEngine: some View {
    Text(
      "OpenAI turns your Recordings into Notes, with your own key. Until you add one, your Recordings wait safely on this iPhone."
    )
    .foregroundStyle(.secondary)
    if engineSetup.hasOpenAIKey {
      Button("Key Saved", systemImage: "checkmark.circle.fill") { isSettingUpEngine = true }
        .buttonStyle(.bordered)
    } else {
      Button("Add Your OpenAI Key", systemImage: "key") { isSettingUpEngine = true }
        .buttonStyle(.bordered)
    }
  }

  @ViewBuilder private var calendarAndReminders: some View {
    Text("Both are optional. Everything else works the same without them.")
      .foregroundStyle(.secondary)
    VStack(spacing: 0) {
      OnboardingChoice(
        title: LocalizedStringKey("Calendar"), systemImage: "calendar", isOn: calendarSetup.isOn
      ) { isChoosingCalendar = true }
      Divider().padding(.leading, Spacing.l)
      OnboardingChoice(
        title: LocalizedStringKey("Reminders"), systemImage: "checklist", isOn: remindersSetup.isOn
      ) { isChoosingReminders = true }
    }
    .background(.background.secondary, in: .rect(cornerRadius: Radius.card))
  }
}

/// The onboarding illustration: the voice ring, in ink, filling a step at a time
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

/// An optional setting on the last onboarding page: its name, On or Off, and a
/// tap that opens its sheet.
private struct OnboardingChoice: View {
  let title: LocalizedStringKey
  let systemImage: String
  let isOn: Bool
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack {
        Label(title, systemImage: systemImage)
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
