import Foundation

/// Hält je Host den letzten erfolgreichen Issue-Abruf und den letzten Fehler (status-display#76).
/// Ein Fehler lässt den alten Stand stehen, wie beim `PRAggregator`; er steht zusätzlich in der
/// Fußzeile des Dashboards.
public struct IssueAggregator: Equatable {
    public private(set) var snapshots: [String: IssueSnapshot] = [:]
    public private(set) var errors: [String: GitHubError] = [:]

    public init() {}

    public mutating func record(_ snapshot: IssueSnapshot) {
        snapshots[snapshot.host] = snapshot
        errors[snapshot.host] = nil
    }

    public mutating func record(_ error: GitHubError, host: String) { errors[host] = error }

    public mutating func retain(hosts: [String]) {
        let keep = Set(hosts)
        snapshots = snapshots.filter { keep.contains($0.key) }
        errors = errors.filter { keep.contains($0.key) }
    }

    /// Alle Issues aller Hosts, nach `repoKey` und Nummer sortiert.
    public var allIssues: [RepoIssue] {
        snapshots.values.flatMap(\.issues).sorted {
            $0.repoKey != $1.repoKey ? $0.repoKey < $1.repoKey : $0.number < $1.number
        }
    }

    /// Offene Fragen (Label `question`) je Repo (`host/owner/name`), für die orange Zahl auf dem
    /// AKP02 und im Board-Fenster.
    public func questionCounts() -> [String: Int] {
        var counts: [String: Int] = [:]
        for issue in allIssues where issue.isQuestion { counts[issue.repoKey, default: 0] += 1 }
        return counts
    }

    /// Link zum Board eines Hosts, falls gelesen.
    public func boardURL(host: String) -> URL? {
        if case .loaded(let url)? = snapshots[host]?.board { return url }
        return nil
    }

    /// Wird das Board dieses Hosts zum Gruppieren benutzt? Sonst nach Label.
    public func usesBoard(host: String) -> Bool {
        if case .loaded? = snapshots[host]?.board { return true }
        return false
    }

    /// Zeilen für die Fußzeile des Dashboards, je Host: Abruffehler, fehlendes Recht, Teilfehler.
    /// GHE ohne Board ist der Normalfall und steht hier nicht.
    public func footerLines(hosts: [String]) -> [String] {
        var lines: [String] = []
        for host in hosts {
            if let error = errors[host] { lines.append(L10n.f("%@: Issues: %@", host, error.message)) }
            guard let snapshot = snapshots[host] else { continue }
            switch snapshot.board {
            case .missingScope:
                lines.append(L10n.f("%@: %@ (Board-Spalten fehlen)", host, GitHubError.missingScope("read:project").message))
            case .failed(let message):
                lines.append(L10n.f("%@: Board: %@", host, message))
            case .loaded, .notApplicable:
                break
            }
            for warning in snapshot.warnings { lines.append(L10n.f("%@: Issues, Hinweis: %@", host, warning)) }
        }
        return lines
    }
}
