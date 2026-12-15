import Foundation

/// Werte einer Karte im Board „Development“ (status-display#76). Jedes Feld kann fehlen; die
/// Karte bleibt trotzdem erhalten.
public struct BoardCard: Equatable {
    /// Spalte („Status“ im Board).
    public let status: String?
    public let priority: String?
    public let autonomy: String?

    public init(status: String? = nil, priority: String? = nil, autonomy: String? = nil) {
        self.status = status; self.priority = priority; self.autonomy = autonomy
    }
}

/// Ein PR, der den Issue beim Mergen schließt (`closedByPullRequestsReferences`).
public struct LinkedPR: Equatable {
    public let number: Int
    public let url: URL

    public init(number: Int, url: URL) { self.number = number; self.url = url }
}

/// Ein offenes GitHub-Issue für das Dashboard (status-display#76).
public struct RepoIssue: Identifiable, Equatable {
    public let host: String
    /// `owner/name`
    public let repository: String
    public let number: Int
    public let title: String
    public let url: URL
    public let createdAt: Date?
    public let labels: [String]
    public let assignees: [String]
    public let linkedPR: LinkedPR?
    /// `nil`: der Issue steht nicht im Board oder es gibt kein Board (GHE, fehlendes Recht).
    public let board: BoardCard?
    public var id: String { url.absoluteString }
    /// `host/owner/name`, wie in den Repo-Einstellungen.
    public var repoKey: String { "\(host)/\(repository)" }

    /// Issues mit dem Label `question` warten auf eine Antwort von mir (Entscheidung Florian,
    /// 15.12.2026, status-display#76).
    public var isQuestion: Bool { labels.contains { $0.lowercased() == "question" } }

    public init(host: String, repository: String, number: Int, title: String, url: URL, createdAt: Date? = nil,
                labels: [String] = [], assignees: [String] = [], linkedPR: LinkedPR? = nil,
                board: BoardCard? = nil) {
        self.host = host; self.repository = repository; self.number = number; self.title = title
        self.url = url; self.createdAt = createdAt; self.labels = labels; self.assignees = assignees
        self.linkedPR = linkedPR; self.board = board
    }

    func with(board: BoardCard?) -> RepoIssue {
        RepoIssue(host: host, repository: repository, number: number, title: title, url: url,
                  createdAt: createdAt, labels: labels, assignees: assignees, linkedPR: linkedPR, board: board)
    }
}

/// Was der Abruf über das Board ergeben hat. Alles außer `.loaded` heißt: Issues nach Label
/// gruppieren (status-display#76).
public enum BoardAvailability: Equatable {
    /// Board gelesen; `url` führt auf die Board-Seite.
    case loaded(url: URL?)
    /// Dieser Host hat kein Board (nur github.com).
    case notApplicable
    /// Dem Token fehlt `read:project`.
    case missingScope
    /// Abruf fehlgeschlagen (Meldung für die Fußzeile).
    case failed(String)
}

public struct IssueSnapshot: Equatable {
    public let host: String
    public let issues: [RepoIssue]
    public let board: BoardAvailability
    public let fetchedAt: Date
    /// Unvollständige Antwort (Teilfehler, Seitenlimit) – steht in der Fußzeile.
    public let warnings: [String]

    public init(host: String, issues: [RepoIssue], board: BoardAvailability, fetchedAt: Date,
                warnings: [String] = []) {
        self.host = host; self.issues = issues; self.board = board; self.fetchedAt = fetchedAt
        self.warnings = warnings
    }
}
