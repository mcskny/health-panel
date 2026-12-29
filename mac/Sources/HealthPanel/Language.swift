import Foundation

// The app starts in English; Turkish can be chosen in the gear menu.
enum Dil {
    static var en: Bool { UserDefaults.standard.string(forKey: "language") != "tr" }
    static var yerel: Locale { Locale(identifier: en ? "en_US" : "tr_TR") }
}

/// Picks the text for the current language.
func L(_ tr: @autoclosure () -> String, _ en: @autoclosure () -> String) -> String { Dil.en ? en() : tr() }

extension String {
    /// Decimal separator for the current language ("3.5" or "3,5").
    var ondalik: String { Dil.en ? self : replacingOccurrences(of: ".", with: ",") }
}
