import SwiftUI

/// A page's one prominent action outside the Notes screen (onboarding's, the
/// consent sheet's Got it): a full-width glass capsule in the label colour,
/// since lime is Record's alone (DESIGN.md, Colour). Its words take the
/// background colour, so they read on the capsule in both appearances.
struct ProminentButton: View {
  let title: LocalizedStringKey
  let action: () -> Void

  init(_ title: LocalizedStringKey, action: @escaping () -> Void) {
    self.title = title
    self.action = action
  }

  var body: some View {
    Button(action: action) {
      Text(title)
        .foregroundStyle(Color(.systemBackground))
        .frame(maxWidth: .infinity)
    }
    .buttonStyle(.glassProminent)
    .tint(Color.primary)
    .controlSize(.large)
  }
}
