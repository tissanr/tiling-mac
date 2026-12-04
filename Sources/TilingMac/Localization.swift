import Foundation

/// The interface is in English, and in German when German is the user's first language.
let usesGerman = Locale.preferredLanguages.first?.lowercased().hasPrefix("de") ?? false

func tr(_ english: String, _ german: String) -> String {
    usesGerman ? german : english
}
