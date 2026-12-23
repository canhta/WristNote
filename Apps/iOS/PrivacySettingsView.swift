import DesignKit
import EngineKit
import NoteKit
import SwiftData
import SwiftUI

/// How long audio is kept, what notifications show, and what the OpenAI key
/// has spent this month.
struct PrivacySettingsView: View {
  @Environment(PrivacySettings.self) private var settings
  @Query(filter: #Predicate<Note> { $0.processedAt != nil }) private var processed: [Note]
  @Query private var questions: [QuestionUsage]

  var body: some View {
    @Bindable var settings = settings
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
        if settings.retention == .keep {
          Text("A Recording that didn’t become a Note is always kept.")
        } else {
          Text(
            "A Recording that didn’t become a Note is always kept. An incomplete one is kept for up to 30 days."
          )
        }
      }
      Section {
        Toggle("Show Note Text in Notifications", isOn: $settings.showsNoteTextInNotifications)
          .tint(.green)
      } header: {
        Text("Notifications")
      } footer: {
        Text("Also on Apple Watch.")
      }
      usageSection
    }
    .sheetTitle(Text("Privacy"))
  }

  private var usageSection: some View {
    let usage = UsageMeter.usage(of: processed, questions: questions, inMonthOf: .now)
    return Section {
      LabeledContent(
        "Transcribed",
        value: Measurement(value: usage.audioMinutes, unit: UnitDuration.minutes).formatted(
          .measurement(
            width: .abbreviated, usage: .asProvided,
            numberFormatStyle: .number.precision(.fractionLength(1)))))
      if let cost = EngineKit.ModelConfiguration.current.cost(of: usage) {
        LabeledContent(
          "Estimated cost",
          value: cost.formatted(.currency(code: "USD").precision(.fractionLength(2))))
      }
    } header: {
      Text("OpenAI This Month")
    } footer: {
      Text("Your OpenAI account has the exact bill.")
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
