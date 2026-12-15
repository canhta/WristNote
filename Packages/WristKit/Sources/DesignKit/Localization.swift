import Foundation

/// A string of this module's `table`, in the language of `locale`.
func localized(_ key: String.LocalizationValue, table: String, in locale: Locale) -> String {
  String(
    localized: LocalizedStringResource(
      key, table: table, locale: locale, bundle: .atURL(Bundle.module.bundleURL)))
}
