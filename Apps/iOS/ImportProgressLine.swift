import DesignKit
import SwiftUI

/// The file being imported, above the bottom bar (DESIGN.md, iPhone Notes):
/// one leading column with the voice ring filling as a long file is read (a
/// spinner for a short one), "Importing" over the file name, and Cancel.
/// At accessibility sizes Cancel goes under the text.
struct ImportProgressLine: View {
  let name: String
  /// 0 to 1 for a long file; nil while nothing measurable is known.
  let fraction: Double?
  let cancel: () -> Void
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @ScaledMetric(relativeTo: .subheadline) private var glyph: CGFloat = 28

  /// "40%", or nothing for a short file.
  private var percent: String {
    fraction?.formatted(.percent.precision(.fractionLength(0))) ?? ""
  }

  var body: some View {
    let layout =
      dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.m))
      : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.m))
    layout {
      HStack(alignment: .center, spacing: Spacing.m) {
        Group {
          if let fraction {
            VoiceRing(.progress(fraction), tint: Palette.accent)
          } else {
            ProgressView()
          }
        }
        .frame(width: glyph, height: glyph)
        VStack(alignment: .leading, spacing: Spacing.xxs) {
          Text("Importing")
            .font(.subheadline.weight(.semibold))
          Text(verbatim: name)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .accessibilityElement(children: .combine)
      .accessibilityValue(percent)
      Button("Cancel", role: .cancel, action: cancel)
        .buttonStyle(.bordered)
        .tint(Palette.accent)
    }
    .padding(Spacing.l)
    .glassEffect(.regular, in: .rect(cornerRadius: Radius.card))
  }
}
