#if DEBUG
  import Foundation

  /// Runs the Shortcuts actions in the app process and prints what they
  /// return, for simulator checks without the Shortcuts app:
  ///
  ///     xcrun simctl launch --console <device> com.canhta.wristnote \
  ///       -performShortcut get-latest-note,get-notes-in-series
  enum FixtureShortcuts {
    static func run(_ names: [String]) async {
      for name in names {
        do {
          switch name {
          case "get-latest-note":
            let note = try await GetLatestNoteIntent().perform().value
            print("get-latest-note:", describe(note))
          case "get-notes-in-series":
            let intent = GetNotesInSeriesIntent()
            guard let series = try await SeriesEntityQuery().suggestedEntities().first else {
              print("get-notes-in-series: no Series")
              continue
            }
            intent.series = series
            let notes = try await intent.perform().value ?? []
            print("get-notes-in-series \(series.id):", notes.map(describe))
          default:
            print("unknown shortcut \(name)")
          }
        } catch {
          print("\(name) failed: \(error)")
        }
      }
    }

    /// IDs and counts only: Note content stays out of logs.
    private static func describe(_ note: NoteEntity?) -> String {
      guard let note else { return "nil" }
      return
        "id=\(note.id) | inSeries=\(note.seriesTitle != nil) | commitments=\(note.commitments.count) | textLength=\(note.text.count)"
    }
  }
#endif
