import DestinationKit
import NoteKit
import SwiftUI

/// One Note: title and one-liner, then its Items by kind, Commitments first.
struct NoteDetailView: View {
  let note: Note
  @Environment(\.retryNote) private var retryNote

  static let sections = ItemKind.allCases.map { ($0, $0.heading) }

  var body: some View {
    List {
      Section {
        VStack(alignment: .leading, spacing: 6) {
          Text(note.title.isEmpty ? "Untitled Note" : note.title)
            .font(.title2.bold())
          if !note.oneLiner.isEmpty {
            Text(note.oneLiner)
          }
          HStack(spacing: 6) {
            Text(note.createdAt, format: .dateTime.weekday().day().month().hour().minute())
            Text("·")
            Text(note.status.label)
            if note.isPartial { Text("· Partial") }
          }
          .font(.subheadline)
          .foregroundStyle(.secondary)
        }
      }
      ForEach(Self.sections, id: \.0) { kind, heading in
        let items = note.orderedItems.filter { $0.kind == kind }
        if !items.isEmpty {
          Section(heading) {
            ForEach(items) { item in
              ItemRow(item: item)
            }
          }
        }
      }
      if note.status == .ready && note.orderedItems.isEmpty {
        Section { Text("Nothing to act on in this Recording.").foregroundStyle(.secondary) }
      }
      if !note.deliveries.isEmpty {
        Section("Delivered To") {
          ForEach(note.deliveries, id: \.destination) { record in
            Label(
              record.destinationName,
              systemImage: record.succeeded ? "checkmark.circle" : "exclamationmark.triangle"
            )
            .badge(record.succeeded ? "Delivered" : "Failed")
          }
        }
      }
      if note.status == .queued {
        Section {
          if let retryAt = note.retryAt {
            Text(
              "No connection to OpenAI. Trying again \(retryAt, format: .relative(presentation: .named))."
            )
            .foregroundStyle(.secondary)
          } else {
            Text("Waiting for an Engine. Add your OpenAI key to turn this Recording into a Note.")
              .foregroundStyle(.secondary)
          }
        }
      }
      if note.status == .failed {
        Section {
          Text("This Recording could not be turned into a Note. The audio is still on this iPhone.")
            .foregroundStyle(.secondary)
          Button("Retry", systemImage: "arrow.clockwise") {
            let noteID = note.id
            Task { await retryNote(noteID) }
          }
        }
      }
    }
    .navigationTitle(note.mode == .auto ? "Note" : note.mode.rawValue.capitalized)
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      if note.status == .ready {
        ToolbarItem(placement: .topBarTrailing) {
          ShareLink(
            item: ShareText.format(Delivery(note)),
            subject: Text(note.title.isEmpty ? "Untitled Note" : note.title)
          )
        }
      }
    }
  }
}

private struct ItemRow: View {
  let item: Item

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(item.text)
      HStack(spacing: 8) {
        Label(item.owner.label, systemImage: "person")
        if let due = item.due {
          Label(due.formatted(.dateTime.weekday().day().month()), systemImage: "calendar")
        }
        if item.confidence <= 0.5 {
          Label("Unsure", systemImage: "questionmark.circle")
        }
      }
      .font(.caption)
      .foregroundStyle(.secondary)
    }
  }
}

extension Owner {
  var label: String {
    switch self {
    case .me: "Me"
    case .others: "Others"
    case .named(let name): name
    case .unknown: "Unknown"
    }
  }
}

extension DeliveryRecord {
  /// The Destination's name as the Wearer knows it.
  var destinationName: String {
    switch DestinationID(destination) {
    case .reminders: "Reminders"
    case .watch: "Apple Watch"
    default: destination
    }
  }
}
