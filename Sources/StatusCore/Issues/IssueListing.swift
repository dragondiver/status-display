import Foundation

public struct IssueGroup: Equatable, Identifiable {
    public let title: String
    public let issues: [RepoIssue]
    public var id: String { title }
}

/// Die Issue-Liste eines Repos, gruppiert (status-display#76).
///
/// - `.board`: nach Spalte im Board „Development“. Reihenfolge `boardOrder`; Spalten, die dort
///   nicht stehen (z. B. „Done“), kommen danach in der Reihenfolge ihres Auftretens (alphabetisch).
///   „Watching“ und „Ideas“ stehen in `collapsed` und zeigt die Oberfläche zugeklappt in einer
///   Zeile. Issues ohne Karte oder ohne Spalte stehen unter „ohne Spalte“, nie fallen sie weg.
/// - `.label`: ohne Board (GHE) oder wenn es nicht lesbar war. Jeder Issue steht unter genau einem
///   Label, dem alphabetisch ersten; ohne Label unter „ohne Label“.
/// Innerhalb einer Gruppe: Priority (High, Medium, Low, keine), dann Nummer.
public struct IssueListing: Equatable {
    public enum Mode: Equatable { case board, label }

    public static let boardOrder = ["In Progress", "Ready", "Review", "Inbox", "Backlog"]
    public static let collapsedColumns = ["Watching", "Ideas"]
    public static let noColumnTitle = "ohne Spalte"
    public static let noLabelTitle = "ohne Label"

    /// Überschrift für die Oberfläche. `noColumnTitle`/`noLabelTitle` sind zugleich Gruppen-Schlüssel
    /// (Sortierung, `IssueGroup.id`) und bleiben deutsch; nur die Anzeige wird übersetzt.
    public static func displayTitle(_ title: String) -> String {
        if title == noColumnTitle { return L10n.t("ohne Spalte") }
        if title == noLabelTitle { return L10n.t("ohne Label") }
        return title
    }

    public let mode: Mode
    public let groups: [IssueGroup]
    public let collapsed: [IssueGroup]

    public var total: Int { (groups + collapsed).reduce(0) { $0 + $1.issues.count } }

    /// Die zugeklappte Zeile: „Watching 3 · Ideas 5“.
    public var collapsedSummary: String {
        collapsed.map { "\($0.title) \($0.issues.count)" }.joined(separator: " · ")
    }

    public static func build(_ issues: [RepoIssue], useBoard: Bool) -> IssueListing {
        useBoard ? boardListing(issues) : labelListing(issues)
    }

    private static func boardListing(_ issues: [RepoIssue]) -> IssueListing {
        var byColumn: [String: [RepoIssue]] = [:]
        for issue in issues {
            byColumn[issue.board?.status ?? noColumnTitle, default: []].append(issue)
        }
        let known = Set(boardOrder + collapsedColumns + [noColumnTitle])
        let others = byColumn.keys.filter { !known.contains($0) }.sorted()
        func group(_ title: String) -> IssueGroup? {
            byColumn[title].map { IssueGroup(title: title, issues: $0.sorted(by: precedes)) }
        }
        let groups = (boardOrder + others + [noColumnTitle]).compactMap(group)
        return IssueListing(mode: .board, groups: groups, collapsed: collapsedColumns.compactMap(group))
    }

    private static func labelListing(_ issues: [RepoIssue]) -> IssueListing {
        var byLabel: [String: [RepoIssue]] = [:]
        for issue in issues {
            let label = issue.labels.min { $0.lowercased() < $1.lowercased() } ?? noLabelTitle
            byLabel[label, default: []].append(issue)
        }
        let titles = byLabel.keys.filter { $0 != noLabelTitle }.sorted { $0.lowercased() < $1.lowercased() }
        let groups = (titles + [noLabelTitle]).compactMap { title in
            byLabel[title].map { IssueGroup(title: title, issues: $0.sorted(by: precedes)) }
        }
        return IssueListing(mode: .label, groups: groups, collapsed: [])
    }

    private static func priorityRank(_ issue: RepoIssue) -> Int {
        switch issue.board?.priority {
        case "High": return 0
        case "Medium": return 1
        case "Low": return 2
        default: return 3
        }
    }

    private static func precedes(_ l: RepoIssue, _ r: RepoIssue) -> Bool {
        let (lp, rp) = (priorityRank(l), priorityRank(r))
        return lp != rp ? lp < rp : l.number < r.number
    }
}
