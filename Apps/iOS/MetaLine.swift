import SwiftUI

/// Every "a · b · c" line on the iPhone: a row's facts, the Note's meta line,
/// a Note's status and duration, the next event's start and Template. Its
/// facts are joined by a dot on screen and read by VoiceOver as words, never
/// the dots; a due date past is red and said "Overdue", never colour alone.
///
/// It keeps to one line that truncates at its end, or, where it wraps (at
/// accessibility sizes, or `wraps`), it breaks between facts and drops the
/// dot there, so no line starts or ends with one. A fact too long for a
/// line wraps on lines of its own.
struct MetaLine: View {
  struct Part {
    let text: Text
    let spoken: Text

    init(_ text: Text, spoken: Text? = nil) {
      self.text = text
      self.spoken = spoken ?? text
    }
  }

  let parts: [Part]
  /// Wraps at every size; otherwise only at accessibility sizes.
  var wraps = false
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  init(_ parts: [Part], wraps: Bool = false) {
    self.parts = parts
    self.wraps = wraps
  }

  var body: some View {
    let wraps = wraps || dynamicTypeSize.isAccessibilitySize
    MetaFlow(wraps: wraps) {
      ForEach(parts.indices, id: \.self) { index in
        if index > 0 {
          Text(verbatim: "\u{00A0}·\u{00A0}")
            .fixedSize()
            .hiddenWhenGivenNoRoom()
            .layoutValue(key: IsSeparator.self, value: true)
            .accessibilityHidden(true)
        }
        parts[index].text
          .lineLimit(wraps ? nil : 1)
          .truncationMode(.tail)
          .hiddenWhenGivenNoRoom()
          .accessibilityLabel(parts[index].spoken)
      }
    }
    // VoiceOver reads the facts apart, never the dots.
    .accessibilityElement(children: .combine)
  }

  /// A due date, red and said "Overdue" once it has passed.
  static func due(_ text: String, isOverdue: Bool) -> Part {
    isOverdue
      ? Part(Text(text).foregroundStyle(Color.red), spoken: Text("Overdue, \(text)"))
      : Part(Text(text))
  }
}

extension View {
  /// Takes the room it is given, down to none, where it is not seen.
  fileprivate func hiddenWhenGivenNoRoom() -> some View {
    frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .leading)
      .clipped()
  }
}

private struct IsSeparator: LayoutValueKey {
  static let defaultValue = false
}

/// Lays facts out as text flows, on their first baselines. Wrapping, a fact
/// that does not fit after its dot starts the next line, and the dot before
/// it is given no room; on one line, the fact that runs out of room
/// truncates, and what follows it is given none.
private struct MetaFlow: Layout {
  let wraps: Bool

  struct Placement {
    var origin: CGPoint
    var size: CGSize
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    arrange(width: proposal.width, subviews: subviews).size
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    let arrangement = arrange(width: bounds.width, subviews: subviews)
    for (subview, placement) in zip(subviews, arrangement.placements) {
      subview.place(
        at: CGPoint(x: bounds.minX + placement.origin.x, y: bounds.minY + placement.origin.y),
        proposal: ProposedViewSize(placement.size))
    }
  }

  private func arrange(width: CGFloat?, subviews: Subviews) -> (
    placements: [Placement], size: CGSize
  ) {
    let maxWidth = width ?? .infinity
    var placements = Array(
      repeating: Placement(origin: .zero, size: .zero), count: subviews.count)
    /// The current line's subviews, each with its baseline.
    var line: [(index: Int, baseline: CGFloat)] = []
    var x: CGFloat = 0
    var y: CGFloat = 0
    var widest: CGFloat = 0
    var pendingSeparator: Int?

    func endLine() {
      guard !line.isEmpty else { return }
      let ascent = line.map(\.baseline).max() ?? 0
      let descent = line.map { placements[$0.index].size.height - $0.baseline }.max() ?? 0
      for (index, baseline) in line {
        placements[index].origin.y = y + ascent - baseline
      }
      widest = max(widest, x)
      y += ascent + descent
      line = []
      x = 0
    }

    func put(_ index: Int, size: CGSize) {
      let baseline = subviews[index].dimensions(in: ProposedViewSize(size))[
        VerticalAlignment.firstTextBaseline]
      placements[index] = Placement(origin: CGPoint(x: x, y: 0), size: size)
      line.append((index, baseline))
      x += size.width
    }

    for (index, subview) in subviews.enumerated() {
      if subview[IsSeparator.self] {
        pendingSeparator = index
        continue
      }
      let natural = subview.sizeThatFits(.unspecified)
      if !wraps {
        // One line: what fits, then the rest of the room, then nothing.
        var room = max(0, maxWidth - x)
        if let separator = pendingSeparator, !line.isEmpty {
          let dot = subviews[separator].sizeThatFits(.unspecified)
          guard room > dot.width else { break }
          put(separator, size: dot)
          room -= dot.width
        }
        pendingSeparator = nil
        guard room > 0 else { break }
        put(
          index,
          size: subview.sizeThatFits(ProposedViewSize(width: min(natural.width, room), height: nil))
        )
        continue
      }
      if let separator = pendingSeparator, !line.isEmpty {
        let dot = subviews[separator].sizeThatFits(.unspecified)
        if x + dot.width + natural.width <= maxWidth {
          put(separator, size: dot)
          put(index, size: natural)
          pendingSeparator = nil
          continue
        }
        endLine()
      }
      pendingSeparator = nil
      if natural.width <= maxWidth {
        put(index, size: natural)
      } else {
        // Too long for any line: it wraps on lines of its own.
        put(index, size: subview.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil)))
        endLine()
      }
    }
    endLine()
    return (placements, CGSize(width: widest, height: y))
  }
}
