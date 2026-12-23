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
    // The glyph always leads. A heading that misses one line by a little
    // (Commitments on a 40 mm Watch) takes the next text style down rather
    // than break its word; one that still misses, at accessibility sizes,
    // puts the glyph above it, and only then wraps, between words.
    ViewThatFits(in: .horizontal) {
      row.font(.headline).lineLimit(1)
      row.font(.subheadline.weight(.semibold)).lineLimit(1)
      stacked.font(.subheadline.weight(.semibold)).lineLimit(1)
      stacked.font(.subheadline.weight(.semibold))
    }
    .textCase(nil)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isHeader)
  }

  /// The glyph above the heading, for a heading too wide beside it.
  private var stacked: some View {
    VStack(alignment: .leading, spacing: Spacing.xxs) {
      Image(systemName: systemImage)
        .foregroundStyle(tint)
        .accessibilityHidden(true)
      title
        .foregroundStyle(Color.primary)
    }
  }

  private var row: some View {
    HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
      Image(systemName: systemImage)
        .foregroundStyle(tint)
        .frame(width: glyphWidth, alignment: .leading)
        .accessibilityHidden(true)
      // `Color.primary`, not `.primary`: a List section header resolves the
      // hierarchical `.primary` to its own secondary grey.
      title
        .foregroundStyle(Color.primary)
    }
  }
}

#if os(watchOS)
  /// Plays a moment of the Recording on the Watch: a play glyph and the time
  /// it starts, as a full-size button, since small targets on the wrist draw
  /// complaints (DESIGN.md, Components). The iPhone plays Evidence from a
  /// row's swipe and context menu instead.
  public struct EvidenceButton: View {
    let startMilliseconds: Int
    let isPlaying: Bool
    let action: () -> Void

    public init(startMilliseconds: Int, isPlaying: Bool, action: @escaping () -> Void) {
      self.startMilliseconds = startMilliseconds
      self.isPlaying = isPlaying
      self.action = action
    }

    public var body: some View {
      Button(action: action) {
        Label {
          Text(Duration.milliseconds(startMilliseconds), format: .time(pattern: .minuteSecond))
        } icon: {
          Image(systemName: isPlaying ? "stop.fill" : "play.fill")
            .contentTransition(.symbolEffect(.replace))
        }
        .labelStyle(.tight)
        .font(Typography.liveNumerals(.body))
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .accessibilityLabel(
        isPlaying
          ? Text("Stop", tableName: "DesignKit", bundle: .module)
          : Text("Play Evidence", tableName: "DesignKit", bundle: .module)
      )
      .accessibilityValue(
        Text(Duration.milliseconds(startMilliseconds), format: .time(pattern: .minuteSecond)))
    }
  }
#endif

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
    /// A sheet's or settings page's title: large, bold and left-aligned, wrapping instead of
    /// being cut short (DESIGN.md, Components: Sheets). The navigation title
    /// is the same text, for the inline title once the content scrolls; at
    /// accessibility sizes there is no inline title, which the bar's buttons
    /// would cut to a letter or two.
    public func sheetTitle(_ title: Text) -> some View {
      modifier(SheetTitle(title: title))
    }
  }

  private struct SheetTitle: ViewModifier {
    let title: Text
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func body(content: Content) -> some View {
      content
        .navigationTitle(title)
        .toolbar {
          // Takes the inline title's place. An empty navigation title would
          // drop the large one too.
          if dynamicTypeSize.isAccessibilitySize {
            ToolbarItem(placement: .principal) {
              Color.clear.frame(width: 1, height: 1).accessibilityHidden(true)
            }
          }
          ToolbarItem(placement: .largeTitle) {
            title
              .font(.largeTitle.bold())
              .fixedSize(horizontal: false, vertical: true)
              .frame(maxWidth: .infinity, alignment: .leading)
              // The bar clips to the line, which cuts Vietnamese accents (Ề) at
              // the largest sizes.
              .padding(.top, dynamicTypeSize.isAccessibilitySize ? Spacing.m : 0)
              .accessibilityAddTraits(.isHeader)
          }
        }
    }
  }
#endif
