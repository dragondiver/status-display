import Foundation

/// Texte zu einem Agenten, die nur das Dashboard zeigt (status-display#52). Reine Funktionen.
public enum AgentText {
    /// Höchstlänge des gemerkten Prompts in Zeichen (Entscheidung Florian, 15.10.2026: „rund 300“).
    public static let promptLimit = 300

    /// Die ersten `limit` Zeichen eines Prompts, der Rest wird zu „…“. Zeilenumbrüche im Text
    /// bleiben, nur Leerraum am Anfang und Ende fällt weg. Leer oder fehlend → nil, damit ein
    /// späteres Ereignis ohne Prompt den alten nicht löscht.
    ///
    /// Mehrfach angewandt ändert sich nichts mehr: Der Hook kürzt schon vor dem Senden (ein
    /// eingefügtes Log darf das Ereignis nicht über die Größengrenze des Servers heben), die
    /// Registry kürzt noch einmal für Meldungen, die direkt an `/v1/events` gehen.
    public static func promptExcerpt(_ prompt: String?, limit: Int = promptLimit) -> String? {
        guard let text = prompt?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return nil
        }
        guard text.count > limit else { return text }
        let head = String(text.prefix(limit)).trimmingCharacters(in: .whitespacesAndNewlines)
        return head + "…"
    }

    /// Höchstlängen der Textfelder eines `AgentEvent` in Zeichen (status-display#84). Längere
    /// Texte werden beim Anwenden gekürzt, nicht abgelehnt: Ein Agent soll wegen einer langen Zeile
    /// nicht aus der Anzeige fallen. Eine zu lange `url` oder `path` wird nicht übernommen, der alte
    /// Wert bleibt (status-display#86).
    public static let nameLimit = 100
    public static let detailLimit = 300
    public static let pathLimit = 1024
    public static let urlLimit = 2048
    /// `source` und `session` bilden die ID; gekürzt würden verschiedene Sitzungen zusammenfallen,
    /// deshalb lehnt `AgentEvent.validate()` zu lange Werte ab.
    public static let idPartLimit = 200

    /// Kürzt auf `limit` Zeichen mit „…“. Leer oder fehlend bleibt, wie es ist.
    public static func clipped(_ text: String?, limit: Int) -> String? {
        guard let text, text.count > limit else { return text }
        return String(text.prefix(limit)) + "…"
    }

    /// Home-Verzeichnis als „~“: `/Users/name/Development/beispiel` → `~/Development/beispiel`.
    /// Nur ganze Pfadteile: `/Users/name2` bleibt bei Home `/Users/name` unverändert.
    public static func abbreviatingHome(_ path: String, home: String) -> String {
        var home = home
        while home.count > 1 && home.hasSuffix("/") { home.removeLast() }
        guard !home.isEmpty, home != "/" else { return path }
        if path == home { return "~" }
        guard path.hasPrefix(home + "/") else { return path }
        return "~" + path.dropFirst(home.count)
    }
}
