import SwiftUI

struct TitleView: View {
  var body: some View {
    VStack(spacing: 8) {
      Image(systemName: "waveform")
        .font(.title)
        .foregroundStyle(.tint)
      Text("WristNote")
        .font(.headline)
    }
  }
}

#Preview {
  TitleView()
}
