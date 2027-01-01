import DestinationKit
import NoteKit
import SwiftUI

/// Share, for a ready Note: a menu of the Note, its transcript, or both, each
/// opening the share sheet; at once for a Note that is only its transcript.
struct ShareNoteMenu: View {
  let note: Note

  var body: some View {
    if note.isTranscriptOnly {
      ShareLink(item: ShareText.format(note, .transcript), subject: Text(note.wearerTitle()))
    } else {
      Menu("Share", systemImage: "square.and.arrow.up") {
        ForEach(ShareContent.allCases, id: \.self) { content in
          ShareLink(item: ShareText.format(note, content), subject: Text(note.wearerTitle())) {
            Text(content.wearerName)
          }
        }
      }
    }
  }
}

/// Copy, with the same choice as Share.
struct CopyNoteMenu: View {
  let note: Note

  var body: some View {
    if note.isTranscriptOnly {
      Button("Copy", systemImage: "doc.on.doc") { NoteActions.copy(note, .transcript) }
    } else {
      Menu("Copy", systemImage: "doc.on.doc") {
        ForEach(ShareContent.allCases, id: \.self) { content in
          Button {
            NoteActions.copy(note, content)
          } label: {
            Text(content.wearerName)
          }
        }
      }
    }
  }
}

extension ShareContent {
  fileprivate var wearerName: LocalizedStringResource {
    switch self {
    case .note: LocalizedStringResource("Note")
    case .transcript: LocalizedStringResource("Transcript")
    case .noteAndTranscript: LocalizedStringResource("Note and Transcript")
    }
  }
}
