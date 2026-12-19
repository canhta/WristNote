import NoteKit
import SwiftUI

/// A glyph and its word, `xs` apart, on the first line's baseline: the glyph
/// never floats away from its word, and a word that wraps wraps under itself
/// (DESIGN.md, Spacing and shape). Labels stacked one under another pass the
/// same `glyphWidth` (a `ScaledMetric`), so their words start on one line.
public struct TightLabelStyle: LabelStyle {
  let glyphWidth: CGFloat?

  public init(glyphWidth: CGFloat? = nil) {
    self.glyphWidth = glyphWidth
  }

  public func makeBody(configuration: Configuration) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
      if let glyphWidth {
        configuration.icon
          .frame(width: glyphWidth)
      } else {
        configuration.icon
      }
      configuration.title
    }
  }
}

extension LabelStyle where Self == TightLabelStyle {
  /// Glyph, `xs`, word (DESIGN.md, Spacing and shape).
  public static var tight: TightLabelStyle { TightLabelStyle() }
}

/// Where a Note stands while it is not ready: its glyph and word in its tone,
/// never colour alone and never in a capsule (DESIGN.md, Components).
public struct StatusLabel: View {
  let status: StatusIndicator

  public init(_ status: StatusIndicator) {
    self.status = status
  }

  public var body: some View {
    Label(status.title, systemImage: status.systemImage)
      .labelStyle(.tight)
      .foregroundStyle(status.tone.style)
  }
}

/// A section of a Note headed by the kind of thing in it: the kind's glyph in
/// its colour, then the heading in the primary colour (DESIGN.md, Layout).
/// The glyph sits in a column of one width, so every heading's word starts on
/// the same line.
public struct KindHeader: View {
  let title: Text
  let systemImage: String
  let tint: AnyShapeStyle
  @ScaledMetric(relativeTo: .headline) private var glyphWidth: CGFloat = 22

  public init(_ title: Text, systemImage: String, tint: some ShapeStyle) {
    self.title = title
    self.systemImage = systemImage
    self.tint = AnyShapeStyle(tint)
  }

  public var body: some View {
    // The glyph sits beside the heading while the heading fits on one line;
    // otherwise above it, so a long word (a narrow Watch at a large text
    // size) keeps the full width and is never broken.
    ViewThatFits(in: .horizontal) {
      HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
        glyph
        heading.lineLimit(1)
      }
      VStack(alignment: .leading, spacing: Spacing.xs) {
        glyph
        heading
      }
    }
    .font(.headline)
    .textCase(nil)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isHeader)
  }

  private var glyph: some View {
    Image(systemName: systemImage)
      .foregroundStyle(tint)
      .frame(width: glyphWidth, alignment: .leading)
      .accessibilityHidden(true)
  }

  // `Color.primary`, not `.primary`: a List section header resolves the
  // hierarchical `.primary` to its own secondary grey.
  private var heading: some View {
    title.foregroundStyle(Color.primary)
  }
}

/// Plays a moment of the Recording: a play glyph and the time it starts. On
/// the iPhone it is quiet secondary text with no fill and the HIG's 44 pt tap
/// area, so it never competes with Commitments' ink; on the Watch it is a
/// full-size button, since small targets on the wrist draw complaints
/// (DESIGN.md, Components).
public struct EvidenceButton: View {
  let startMilliseconds: Int
  let isPlaying: Bool
  let action: () -> Void

  public init(startMilliseconds: Int, isPlaying: Bool, action: @escaping () -> Void) {
    self.startMilliseconds = startMilliseconds
    self.isPlaying = isPlaying
    self.action = action
  }

  private var label: some View {
    Label {
      Text(Duration.milliseconds(startMilliseconds), format: .time(pattern: .minuteSecond))
    } icon: {
      Image(systemName: isPlaying ? "stop.fill" : "play.fill")
        .contentTransition(.symbolEffect(.replace))
    }
    .labelStyle(.tight)
  }

  public var body: some View {
    button
      .accessibilityLabel(
        isPlaying
          ? Text("Stop", tableName: "DesignKit", bundle: .module)
          : Text("Play Evidence", tableName: "DesignKit", bundle: .module)
      )
      .accessibilityValue(
        Text(Duration.milliseconds(startMilliseconds), format: .time(pattern: .minuteSecond)))
  }

  #if os(watchOS)
    private var button: some View {
      Button(action: action) {
        label
          .font(Typography.liveNumerals(.body))
          .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
  #else
    private var button: some View {
      Button(action: action) {
        label
          .font(Typography.liveNumerals(.subheadline))
          .foregroundStyle(.secondary)
          .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
          .contentShape(.rect)
      }
      .buttonStyle(.plain)
    }
  #endif
}

/// Something went wrong and the Wearer can act on it: orange with a warning
/// glyph, never red, which means only that the microphone is on (DESIGN.md,
/// Colour).
public struct ProblemLabel: View {
  let text: Text

  public init(_ text: LocalizedStringResource) {
    self.text = Text(text)
  }

  /// For text from a string table of its own.
  public init(_ text: Text) {
    self.text = text
  }

  public var body: some View {
    Label {
      text
        .fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: "exclamationmark.triangle.fill")
    }
    .labelStyle(.tight)
    .foregroundStyle(Palette.attention)
  }
}

#if os(iOS)
  extension View {
    /// A sheet's title: large, bold and left-aligned, wrapping instead of
    /// being cut short (DESIGN.md, Components: Sheets). The navigation title
    /// is the same text, for the inline title once the content scrolls.
    public func sheetTitle(_ title: Text) -> some View {
      navigationTitle(title)
        .toolbar {
          ToolbarItem(placement: .largeTitle) {
            title
              .font(.largeTitle.bold())
              .fixedSize(horizontal: false, vertical: true)
              .frame(maxWidth: .infinity, alignment: .leading)
              .accessibilityAddTraits(.isHeader)
          }
        }
    }
  }
#endif
