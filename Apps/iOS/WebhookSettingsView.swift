import DesignKit
import DestinationKit
import NoteKit
import SwiftData
import SwiftUI

/// The Webhook Destination's settings. Without an address, the fields for it;
/// with one, who receives the Notes, when and what, a test, and the Notes
/// that did not arrive with Retry.
struct WebhookSettingsView: View {
  @Environment(WebhookSetupModel.self) private var model
  @Environment(\.noteCommands) private var commands
  @Query(filter: #Predicate<Note> { $0.hasFailedDelivery }) private var undelivered: [Note]
  @State private var address = ""
  @State private var token = ""
  /// Whether the fields show over a saved address: Replace Address.
  @State private var isReplacing = false
  @State private var isConfirmingRemove = false
  @State private var isRetrying = false

  private var isEntering: Bool { model.host == nil || isReplacing }

  private var notSent: [DeliveryRecord] {
    undelivered.compactMap { note in
      note.deliveries.first { $0.destination == .webhook && !$0.succeeded }
    }
  }

  var body: some View {
    Form {
      if isEntering {
        fields
      } else if let host = model.host {
        choices(host)
        test
        arrivals
        actions
      }
    }
    .onAppear { model.opened() }
    .onChange(of: address) { model.clearProblem() }
    .onChange(of: token) { model.clearProblem() }
    // A Note may arrive while the page is open.
    .onChange(of: notSent) { model.refresh() }
    .sheetTitle(Text("Webhook"))
    .navigationBarBackButtonHidden(isReplacing)
    .toolbar {
      if isReplacing {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel", action: clearFields)
        }
      }
      if isEntering {
        ToolbarItem(placement: .confirmationAction) {
          Button("Save", action: save)
            .disabled(address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
      }
    }
  }

  private func save() {
    if model.save(address: address, token: token) { clearFields() }
  }

  private func clearFields() {
    address = ""
    token = ""
    isReplacing = false
    model.clearProblem()
  }

  private var fields: some View {
    Section {
      TextField("Address", text: $address)
        .textContentType(.URL)
        .keyboardType(.URL)
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
      SecureField("Token (Optional)", text: $token)
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
    } footer: {
      VStack(alignment: .leading, spacing: Spacing.s) {
        if let problem = model.problem { ProblemLabel(problem) }
        Text(
          "Paste the webhook address from the service that will receive your Notes. It stays in this iPhone’s Keychain."
        )
      }
    }
  }

  private func choices(_ host: String) -> some View {
    @Bindable var model = model
    return Section {
      LabeledContent("Sent To") { Text(verbatim: host) }
      Toggle("Send Every Note", isOn: $model.isOn)
        .tint(.green)
      Picker("What to Send", selection: $model.content) {
        Text("Note").tag(ShareContent.note)
        Text("Transcript").tag(ShareContent.transcript)
        Text("Note and Transcript").tag(ShareContent.noteAndTranscript)
      }
      .tint(.secondary)
    } footer: {
      VStack(alignment: .leading, spacing: Spacing.s) {
        if model.isOn {
          Text("Each new Note goes straight from this iPhone to \(host). Audio is never sent.")
        } else {
          Text("Only Notes a Rule sends here go to \(host). Audio is never sent.")
        }
        Text("A Note with only a transcript is sent as its transcript.")
      }
    }
  }

  private var test: some View {
    Section {
      Button("Send Test", systemImage: "paperplane") {
        Task { await model.sendTest() }
      }
      .disabled(model.isTesting)
    } footer: {
      if model.isTesting {
        ProgressView()
      } else {
        switch model.testReply {
        case nil: EmptyView()
        case .accepted: Text("The test arrived.")
        case .refused(let status):
          ProblemLabel(LocalizedStringResource("The address refused it (error \(status))."))
        case .unreachable:
          ProblemLabel(LocalizedStringResource("The address didn’t answer. Try again later."))
        }
      }
    }
  }

  @ViewBuilder private var arrivals: some View {
    if model.lastSentAt != nil || !notSent.isEmpty {
      Section {
        if let lastSentAt = model.lastSentAt {
          LabeledContent("Last Sent") {
            Text(lastSentAt, format: .dateTime.day().month(.abbreviated).hour().minute())
          }
        }
        if !notSent.isEmpty {
          LabeledContent("Notes Not Sent") { Text(notSent.count, format: .number) }
          Button("Retry", systemImage: "arrow.clockwise") {
            Task {
              isRetrying = true
              await commands.retryFailedDeliveries(to: .webhook)
              isRetrying = false
              model.refresh()
            }
          }
          .disabled(isRetrying)
        }
      } footer: {
        if notSent.contains(where: { $0.retryAt != nil }) {
          Text("WristNote tries again by itself.")
        }
      }
    }
  }

  private var actions: some View {
    Section {
      Button("Replace Address", systemImage: "arrow.triangle.2.circlepath") {
        isReplacing = true
      }
      Button("Remove Webhook", systemImage: "trash", role: .destructive) {
        isConfirmingRemove = true
      }
      .confirmationDialog(
        "Remove this webhook?", isPresented: $isConfirmingRemove, titleVisibility: .visible
      ) {
        Button("Remove Webhook", role: .destructive) { model.remove() }
      } message: {
        Text("Notes are no longer sent to it.")
      }
    } footer: {
      if let problem = model.problem { ProblemLabel(problem) }
    }
  }
}
