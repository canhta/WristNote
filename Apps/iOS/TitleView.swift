import SwiftUI

struct TitleView: View {
  var body: some View {
    VStack(spacing: 12) {
      Image(systemName: "applewatch.radiowaves.left.and.right")
        .font(.system(size: 56))
        .foregroundStyle(.tint)
      Text("WristNote")
        .font(.largeTitle.bold())
    }
  }
}

#Preview {
  TitleView()
}
