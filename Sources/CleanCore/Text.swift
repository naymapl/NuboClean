import Foundation

/// Tekst w języku programu. Kluczem jest polski tekst, a tłumaczenia są w `Resources/en.lproj`.
/// Kompilator sam zbiera te teksty, więc `scripts/check-strings.sh` wie, czego brakuje.
public func L(_ text: String.LocalizationValue) -> String { String(localized: text) }

/// Program działa po angielsku. Zmiana języka wymaga ponownego uruchomienia.
public let isEnglish = Bundle.main.preferredLocalizations.first?.hasPrefix("en") ?? false && Bundle.main.localizations.contains("en")
