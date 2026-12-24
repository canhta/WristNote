import DesignKit
import SwiftUI

/// Credits the work of others inside the app, as their licences ask
/// (ADR-0014). The notices are legal text, in the language they were given in.
struct AcknowledgementsView: View {
  var body: some View {
    List(Self.works) { work in
      Section {
        VStack(alignment: .leading, spacing: Spacing.xs) {
          Text(verbatim: work.name)
            .font(.headline)
            .accessibilityAddTraits(.isHeader)
          Text(verbatim: work.notice).font(.footnote)
        }
        ForEach(work.pages) { page in
          Link(destination: page.url) {
            Label {
              Text(verbatim: page.name)
            } icon: {
              Image(systemName: "safari")
            }
          }
          .accessibilityLabel(Text(verbatim: "\(work.name), \(page.name)"))
        }
        if let license = work.license {
          NavigationLink {
            LicenseView(name: license.name, file: license.file)
          } label: {
            Text(verbatim: license.name)
          }
          .accessibilityLabel(Text(verbatim: "\(work.name), \(license.name)"))
        }
      }
    }
    .sheetTitle(Text("Acknowledgements"))
  }

  private struct Work: Identifiable {
    let name: String
    let notice: String
    var pages: [Page] = []
    /// A licence that must come with the app: the file in `Licenses`.
    var license: (name: String, file: String)?
    var id: String { name }
  }

  private struct Page: Identifiable {
    let name: String
    let url: URL
    var id: URL { url }

    init?(_ name: String, _ address: String) {
      guard let url = URL(string: address) else { return nil }
      self.name = name
      self.url = url
    }
  }

  private static let works = [
    Work(
      name: "pyannote Community-1",
      notice:
        "By pyannote, with WeSpeaker and BUT Speech@FIT. Modified: converted to Core ML by Fluid Inference.",
      pages: [
        Page(
          "Hugging Face", "https://huggingface.co/pyannote/speaker-diarization-community-1"),
        Page("CC BY 4.0", "https://creativecommons.org/licenses/by/4.0/"),
      ].compactMap(\.self)),
    Work(
      name: "FluidAudio", notice: "By Fluid Inference.",
      pages: [Page("GitHub", "https://github.com/FluidInference/FluidAudio")].compactMap(\.self),
      license: ("Apache License 2.0", "FluidAudio")),
    Work(
      name: "VBx", notice: "By BUT Speech@FIT. Modified: ported to Swift in FluidAudio.",
      pages: [Page("GitHub", "https://github.com/BUTSpeechFIT/VBx")].compactMap(\.self),
      license: ("Apache License 2.0", "VBx")),
    Work(
      name: "fastcluster", notice: "By Daniel Müllner and Google Inc.",
      license: ("BSD License", "fastcluster")),
  ]
}

/// One licence in full, readable without a connection.
private struct LicenseView: View {
  let name: String
  let file: String

  var body: some View {
    ScrollView {
      Text(verbatim: text)
        .font(.footnote)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
    }
    .sheetTitle(Text(verbatim: name))
  }

  private var text: String {
    Bundle.main.url(forResource: file, withExtension: "txt")
      .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? name
  }
}
