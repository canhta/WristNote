import SwiftUI

/// Hides Note content while the Watch is dimmed on wrist down. WristNote
/// stays on screen in Always On while it records, and anyone nearby can read
/// a dimmed screen (HIG, Always On: "Hide sensitive information").
private struct HiddenInAlwaysOn: ViewModifier {
  @Environment(\.isLuminanceReduced) private var isLuminanceReduced

  func body(content: Content) -> some View {
    content.redacted(reason: isLuminanceReduced ? .privacy : [])
  }
}

extension View {
  /// Redacts this view's text while the display is dimmed in Always On.
  func hiddenInAlwaysOn() -> some View {
    modifier(HiddenInAlwaysOn())
  }
}
