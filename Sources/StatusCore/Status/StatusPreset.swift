import Foundation

public struct StatusPreset: Codable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var colorHex: String

    public init(id: String, name: String, colorHex: String) {
        self.id = id; self.name = name; self.colorHex = colorHex
    }

    public var color: RGBColor { RGBColor(hex: colorHex) ?? RGBColor(r: 0.35, g: 0.37, b: 0.4) }

    public static let availableID = "available"
    /// Deutscher Vorgabe-Name. Er steht so in den gespeicherten Einstellungen und wird nie
    /// übersetzt gespeichert; nur `displayName` zeigt ihn je nach Sprache an (status-display#79).
    public static let availableDefaultName = "Verfügbar"

    /// Name für die Oberfläche: der unveränderte Vorgabe-Name von „Verfügbar“ erscheint in der
    /// Sprache der App, selbst gewählte Namen bleiben, wie sie sind.
    public var displayName: String {
        id == Self.availableID && name == Self.availableDefaultName ? L10n.t("Verfügbar") : name
    }

    /// Gegenstück zu `displayName` fürs Speichern: Wurde der angezeigte Vorgabe-Name nicht
    /// angefasst, bleibt der deutsche Schlüssel in den Einstellungen.
    public static func storedName(displayed: String, id: String) -> String {
        id == availableID && displayed == L10n.t("Verfügbar") ? availableDefaultName : displayed
    }
    public static let defaults: [StatusPreset] = [
        StatusPreset(id: "deep-focus", name: "Deep Focus", colorHex: "#B3263E"),
        StatusPreset(id: "in-meeting", name: "In Meeting", colorHex: "#6B3FA0"),
        StatusPreset(id: "easy-coding", name: "Easy Coding", colorHex: "#2E8B57"),
        StatusPreset(id: availableID, name: availableDefaultName, colorHex: "#5A5F66"),
        StatusPreset(id: "pause", name: "Pause", colorHex: "#2F6DB5"),
    ]
}

public struct ActiveStatus: Codable, Equatable {
    public var presetID: String
    public var since: Date
    public var until: Date?
}

public struct AutoStatus: Equatable {
    public var presetID: String
    public var source: String
    public var since: Date
}
