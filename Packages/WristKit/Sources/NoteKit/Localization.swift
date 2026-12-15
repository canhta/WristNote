import Foundation

/// A string of this module's `table`, in the language of `locale`.
func localized(_ key: String.LocalizationValue, table: String, in locale: Locale) -> String {
  String(
    localized: LocalizedStringResource(
      key, table: table, locale: locale, bundle: .atURL(Bundle.module.bundleURL)))
}

/// The same for a key made at run time, which no catalogue scan sees: the
/// tables that are read this way say so in `StringCatalogTests`.
func localized(key: String, table: String, in locale: Locale) -> String {
  localized(String.LocalizationValue(key), table: table, in: locale)
}
