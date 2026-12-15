import NoteKit
import SwiftUI

/// A Note's Mode as a small tinted tile: the Mode glyph in ink on a 15 % ink
/// fill (DESIGN.md, Spacing and shape). It grows with Dynamic Type.
public struct ModeTile: View {
  let mode: Mode
  @ScaledMetric(relativeTo: .headline) private var scaledSize: CGFloat = 36
  /// Grows with Dynamic Type, up to twice its size.
  private var size: CGFloat { min(scaledSize, 72) }

  public init(mode: Mode) {
    self.mode = mode
  }

  public var body: some View {
    Image(systemName: mode.systemImage)
      .font(.body.weight(.semibold))
      .foregroundStyle(Palette.accent)
      .frame(width: size, height: size)
      .background(Palette.accent.opacity(0.15), in: .rect(cornerRadius: Radius.tile))
      .accessibilityHidden(true)
  }
}

/// A status pill: glyph, word and tone, never colour alone.
public struct StatusPillLabel: View {
  let pill: StatusPill
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  public init(_ pill: StatusPill) {
    self.pill = pill
  }

  public var body: some View {
    Label(pill.title, systemImage: pill.systemImage)
      .font(.caption.bold())
      .foregroundStyle(pill.tone.style)
      .padding(.horizontal, Spacing.s)
      .padding(.vertical, Spacing.xxs)
      .background(pill.tone.style.opacity(0.15), in: ChipShape.for(dynamicTypeSize))
  }
}

/// A small fact in a capsule under a title: a date, a duration, a Mode.
public struct MetaChip: View {
  let title: Text
  let systemImage: String
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  public init(_ title: Text, systemImage: String) {
    self.title = title
    self.systemImage = systemImage
  }

  public var body: some View {
    Label {
      title
    } icon: {
      Image(systemName: systemImage)
    }
    .font(.footnote)
    .foregroundStyle(.secondary)
    .padding(.horizontal, Spacing.s)
    .padding(.vertical, Spacing.xs)
    // A capsule around wrapped text reads as a blob; at accessibility sizes
    // the chip is a rounded rectangle.
    .background(.quaternary.opacity(0.6), in: ChipShape.for(dynamicTypeSize))
  }
}

/// A chip's shape: a capsule, or at accessibility sizes, where its text may
/// wrap and a capsule would read as a blob, a rounded rectangle.
enum ChipShape {
  static func `for`(_ size: DynamicTypeSize) -> AnyShape {
    size.isAccessibilitySize ? AnyShape(.rect(cornerRadius: Radius.tile)) : AnyShape(.capsule)
  }
}

/// A section of a Note headed by the kind of thing in it: the kind's glyph in
/// its colour, then the heading in the primary colour (DESIGN.md, Colour).
public struct KindHeader: View {
  let title: Text
  let systemImage: String
  let tint: AnyShapeStyle

  public init(_ title: Text, systemImage: String, tint: some ShapeStyle) {
    self.title = title
    self.systemImage = systemImage
    self.tint = AnyShapeStyle(tint)
  }

  public var body: some View {
    Label {
      // `Color.primary`, not `.primary`: a List section header resolves the
      // hierarchical `.primary` to its own secondary grey.
      title
        .foregroundStyle(Color.primary)
    } icon: {
      Image(systemName: systemImage)
        .foregroundStyle(tint)
    }
    .font(.headline)
    .textCase(nil)
    .accessibilityAddTraits(.isHeader)
  }
}

/// Plays a moment of the Recording: an ink capsule with the time it starts.
/// The capsule is small; its tap area is the HIG's 44 pt.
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
      .font(Typography.liveNumerals(.footnote))
      .foregroundStyle(Palette.accent)
      .padding(.horizontal, Spacing.s + Spacing.xxs)
      .padding(.vertical, Spacing.xs + Spacing.xxs)
      .background(Palette.accent.opacity(0.14), in: .capsule)
      .frame(minHeight: 44)
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(
      isPlaying
        ? Text("Stop", tableName: "DesignKit", bundle: .module)
        : Text("Play Evidence", tableName: "DesignKit", bundle: .module)
    )
    .accessibilityValue(
      Text(Duration.milliseconds(startMilliseconds), format: .time(pattern: .minuteSecond)))
  }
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
    .foregroundStyle(Palette.attention)
  }
}
