import Foundation

/// An event's or Series' title, or what an event without one is called.
func eventTitle(_ title: String) -> String {
  title.isEmpty ? String(localized: "Untitled event") : title
}
