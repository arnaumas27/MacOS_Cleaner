import Foundation

// Traduccions. La clau de cada text és la versió catalana; les traduccions són a
// Resources/<idioma>.lproj/Localizable.strings (es generen amb Tools/strings.py a partir de Localization/strings.txt).
// macOS tria l'idioma del sistema; si no n'hi ha traducció, fa servir l'anglès (CFBundleDevelopmentRegion = en).
//
// - Als literals de SwiftUI (Text("…"), Button("…"), Label("…", …), Section("…"), .help("…")) la traducció és automàtica.
// - Per als textos que es construeixen en codi o porten valors, cal L("… %@ …", valor) (o %ld per a enters).
// - Per a singular/plural, P("%ld element", "%ld elements", n).

/// Text traduït.
func L(_ key: String) -> String {
    Bundle.main.localizedString(forKey: key, value: key, table: nil)
}

/// Text traduït amb valors (%@ per a textos, %ld per a enters; en les traduccions es pot fer servir %1$@, %2$@…).
func L(_ key: String, _ args: CVarArg...) -> String {
    String(format: L(key), locale: AppLocale.current, arguments: args)
}

/// Singular o plural segons `n` (`n` és el primer valor del format).
func P(_ one: String, _ other: String, _ n: Int, _ args: CVarArg...) -> String {
    String(format: L(n == 1 ? one : other), locale: AppLocale.current, arguments: [n] + args)
}

enum AppLocale {
    /// Idioma de la interfície (el que macOS ha triat per a l'app) amb la regió del sistema,
    /// perquè les dates i els números quedin en el mateix idioma que els textos.
    static let current: Locale = {
        let language = Bundle.main.preferredLocalizations.first ?? "en"
        let region = Locale.current.region?.identifier ?? ""
        return Locale(identifier: region.isEmpty ? language : "\(language)_\(region)")
    }()
}
