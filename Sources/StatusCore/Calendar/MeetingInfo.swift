import Foundation

public struct MeetingInfo: Equatable {
    public var title: String
    public var startDate: Date
    public var endDate: Date
    /// Nur Links mit erlaubtem Schema (`isOpenableJoinURL`); alles andere bleibt `nil`, die Ansicht
    /// zeigt den Termin dann als Text. Der Filter sitzt hier, damit jede Ansicht ihn bekommt.
    public var joinURL: URL? { didSet { joinURL = joinURL.flatMap(Self.openable) } }

    /// Schemata, die ein Kalendereintrag öffnen darf (status-display#84): Ein Termin kann eine
    /// beliebige URL tragen, `file:` oder ein eigenes Schema würde damit eine App starten.
    public static let allowedSchemes: Set<String> = ["http", "https", "msteams"]

    public static func isOpenableJoinURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return allowedSchemes.contains(scheme)
    }

    private static func openable(_ url: URL) -> URL? { isOpenableJoinURL(url) ? url : nil }

    public init(title: String, startDate: Date, endDate: Date, joinURL: URL? = nil) {
        self.title = title
        self.startDate = startDate
        self.endDate = endDate
        self.joinURL = joinURL.flatMap(Self.openable)
    }
}

public protocol MeetingProvider {
    func nextMeeting(now: Date) -> MeetingInfo?
}
