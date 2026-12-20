import DesignKit
import NoteKit
import PipelineKit
import SwiftUI

/// The calendar event starting within the hour, as one row: its title, when
/// it starts (and the Template its Note will be written with, when not
/// Default), and Record on Watch trailing, the row's one lime control. The
/// row's menu picks another Template for this event and says why this one
/// was chosen.
struct NextEventRow: View {
  let event: CalendarEvent
  let promptSent: Bool
  let record: () -> Void
  @Environment(TemplatesModel.self) private var templates
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  /// How soon before it starts the event shows on the Notes.
  static let lead: TimeInterval = 3_600

  var body: some View {
    let predicted = templates.predicted(for: event)
    let layout =
      dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.s))
      : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.m))
    layout {
      VStack(alignment: .leading, spacing: Spacing.xxs) {
        Text(eventTitle(event.title))
          .font(.headline)
          .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
        Label {
          starts(template: predicted.template)
        } icon: {
          Image(systemName: "calendar")
        }
        .labelStyle(.tight)
        .font(.subheadline)
        .foregroundStyle(.secondary)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .accessibilityElement(children: .combine)
      recordButton
    }
    .contextMenu {
      Section {
        Picker(
          selection: Binding(
            get: { predicted.template.id },
            set: { templates.choose($0, for: event) })
        ) {
          ForEach(templates.all) { Text($0.name).tag($0.id) }
        } label: {
          Text(template: "Template")
        }
        .pickerStyle(.inline)
      } header: {
        predicted.source.explanation
      }
    }
  }

  private var recordButton: some View {
    Button {
      record()
    } label: {
      // Icon and title drawn explicitly: as a Label in a prominent button the
      // glyph took the tint and vanished into the lime fill. Black on the
      // lime fill; once sent the button is disabled on a pale grey, so
      // secondary.
      HStack(spacing: Spacing.xs) {
        Image(systemName: "applewatch")
        if promptSent {
          Text("Sent to Your Watch")
        } else {
          Text("Record on Watch")
        }
      }
      .font(.subheadline.weight(.semibold))
      .fixedSize()
      .foregroundStyle(promptSent ? AnyShapeStyle(.secondary) : AnyShapeStyle(Palette.onAccent))
    }
    .buttonStyle(.glassProminent)
    .tint(Palette.accentFill)
    .disabled(promptSent)
  }

  /// When it starts, and the Template when it is not the usual one.
  private func starts(template: Template) -> Text {
    let when =
      event.start <= .now
      ? Text("Happening now")
      : Text(event.start, format: .relative(presentation: .named))
    guard template.id != .default else { return when }
    return Text("\(when) · \(template.name)")
  }
}

extension TemplateSource {
  /// Why a Template was predicted, heading the row's Template menu.
  fileprivate var explanation: Text {
    switch self {
    case .note: Text(template: "You chose this for this event.")
    case .oneOff: Text(template: "You chose this for this event.")
    case .series: Text(template: "The default of this event's Series.")
    case .rule: Text(template: "Picked by one of your Rules.")
    case .mode: Text(template: "Your default for Meetings.")
    case .default: Text(template: "The usual Note.")
    }
  }
}
