import DesignKit
import EngineKit
import NoteKit
import SwiftData
import SwiftUI

/// How long audio is kept, what notifications show, and what the OpenAI key
/// has spent this month.
struct PrivacySettingsView: View {
  @Environment(PrivacySettings.self) private var settings
  @Environment(\.dismiss) private var dismiss
  @Query(filter: #Predicate<Note> { $0.processedAt != nil }) private var processed: [Note]
  @Query private var questions: [QuestionUsage]
  @AppStorage(RecordingNotice.startSoundKey) private var playsStartSound = true

  var body: some View {
    @Bindable var settings = settings
    NavigationStack {
      Form {
        Section {
          Picker("Keep Audio", selection: $settings.retention) {
            ForEach(AudioRetention.allCases, id: \.self) { Text($0.title) }
          }
          .pickerStyle(.inline)
          .labelsHidden()
        } header: {
          Text("Audio")
        } footer: {
          Text(
            "Notes and transcripts stay. Audio is deleted from this iPhone when the time is up. A Recording that couldn't be turned into a Note is always kept."
          )
        }
        Section {
          Toggle("Meeting start sound", isOn: $playsStartSound)
        } footer: {
          Text("A meeting recorded on this iPhone plays a short sound when it starts.")
        }
        Section {
          Toggle("Show Note Text in Notifications", isOn: $settings.showsNoteTextInNotifications)
        } header: {
          Text("Notifications")
        } footer: {
          Text(
            "When this is off, notifications and the Watch say only that a Note is ready, waiting or not added, without its title or what was said."
          )
        }
        usageSection
      }
      .sheetTitle(Text("Privacy"))
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(role: .close) { dismiss() }
        }
      }
    }
  }

  private var usageSection: some View {
    let usage = UsageMeter.usage(of: processed, questions: questions, inMonthOf: .now)
    return Section {
      LabeledContent(
        "Audio",
        value: Measurement(value: usage.audioMinutes, unit: UnitDuration.minutes).formatted(
          .measurement(
            width: .abbreviated, usage: .asProvided,
            numberFormatStyle: .number.precision(.fractionLength(1)))))
      ForEach(usage.tokensByModel.sorted { $0.key < $1.key }, id: \.key) { model, tokens in
        LabeledContent {
          Text("\(tokens.input, format: .number) in · \(tokens.output, format: .number) out")
        } label: {
          Text("Tokens")
          Text(model)
        }
      }
      if let cost = EngineKit.ModelConfiguration.current.cost(of: usage) {
        LabeledContent(
          "Estimated cost",
          value: cost.formatted(.currency(code: "USD").precision(.fractionLength(2...4))))
      }
    } header: {
      Text("OpenAI This Month")
    } footer: {
      Text(
        "Counted from your Notes and Questions on this iPhone. Your OpenAI account has the exact bill."
      )
    }
  }
}

extension AudioRetention {
  var title: String {
    switch self {
    case .deleteAfterProcessing: String(localized: "Delete After Processing")
    case .sevenDays: String(localized: "7 Days")
    case .keep: String(localized: "Keep")
    }
  }
}
