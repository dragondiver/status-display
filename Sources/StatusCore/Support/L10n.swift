import Foundation

/// Übersetzung der Oberfläche (status-display#79). Die deutschen Texte stehen im Code und sind die
/// Schlüssel; `Resources/en.lproj/Localizable.strings` übersetzt sie. Ohne passende Datei im Bundle
/// (Tests, `swift run`) bleibt der Schlüssel stehen, also der deutsche Text.
///
/// Für alle Texte, die als `String` gebaut werden. SwiftUI-Literale (`Text("…")`, `Button("…")`)
/// schlagen sich selbst in `Bundle.main` nach; Texte mit Zahlen oder Namen laufen immer über
/// `f(_:_:)`, damit der Schlüssel das Format trägt (`%lld`, `%@`) und keine Tausendertrennzeichen
/// in Issue-Nummern oder Ports geraten.
public enum L10n {
    /// Bundle mit den Übersetzungstabellen. Tests setzen hier ein `.lproj`-Verzeichnis.
    nonisolated(unsafe) public static var bundle: Bundle = .main
    /// Nur für Tests: feste Locale statt der aus dem Bundle.
    nonisolated(unsafe) public static var localeOverride: Locale?

    /// Übersetzt einen Text ohne Platzhalter.
    public static func t(_ key: String) -> String {
        bundle.localizedString(forKey: key, value: nil, table: nil)
    }

    /// Übersetzt ein Format und setzt die Werte ein. Ganzzahlen als `%lld` (Wert als `Int`),
    /// Text als `%@`.
    public static func f(_ key: String, _ args: CVarArg...) -> String {
        String(format: t(key), locale: nil, arguments: args)
    }

    /// Sprache, die die App tatsächlich zeigt (`de` oder `en`), nicht die Region.
    public static var language: String {
        bundle.preferredLocalizations.first ?? "en"
    }

    /// Locale für Datumsangaben: Sprache der App, Region des Systems (24-Stunden-Zeit in
    /// Deutschland auch bei englischer Oberfläche).
    public static var locale: Locale {
        if let localeOverride { return localeOverride }
        let region = Locale.current.region?.identifier
        return Locale(identifier: region.map { "\(language)_\($0)" } ?? language)
    }
}

extension L10n {
    /// Uhrzeit in der Sprache der App („14:05“ bzw. „2:05 PM“, je nach Region).
    public static func time(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(locale))
    }

    /// Datum und Uhrzeit, kurz.
    public static func dateTime(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(locale))
    }
}
