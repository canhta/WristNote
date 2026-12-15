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
