import Foundation

/// GraphQL-Abfragen und Parser für die Issues im Dashboard (status-display#76).
///
/// Abrufweg: Issues kommen über `search(type: ISSUE)`, das Board in einer eigenen Abfrage.
/// - Eigene Repos (Host-Standard „normal“): `user:@me`, ein Suchlauf für alle Repos des Accounts.
/// - Andere Repos (angeheftet, ausdrücklich eingeblendet, Repos mit PRs): `repo:`-Qualifier, auf
///   Suchanfragen von höchstens 256 Zeichen verteilt (GitHubs Grenze für die Länge einer Suche).
///   Ganze fremde Organisationen werden bewusst nicht gelesen.
/// - Das Board „Development“ liegt nur auf github.com. Eine eigene Abfrage, damit ein fehlendes
///   Recht `read:project` die Issues nicht mitreißt.
/// Gemessen am 15.12.2026 auf github.com: 104 offene Issues, Seite zu 100 Issues mit Labels,
/// Zugewiesenen und verknüpften PRs kostet 3 Punkte, Seite zu 100 Board-Karten 1 Punkt.
public enum IssueAPI {
    public static let boardHost = "github.com"
    public static let boardOwner = "dragondiver"
    public static let boardNumber = 3
    public static let pageSize = 100
    /// Seiten je Suchlauf bzw. Board; darüber hinaus gibt es eine Warnung statt stillem Abschneiden.
    public static let maxIssuePages = 5
    public static let maxBoardPages = 10
    public static let maxSearchLength = 256
    static let searchPrefix = "is:issue is:open archived:false"

    /// `closedByPullRequestsReferences` kennen nur neuere GitHub-Versionen; auf anderen Hosts als
    /// github.com bliebe sonst die ganze Abfrage an einem unbekannten Feld hängen.
    public static func issueQuery(includeLinkedPRs: Bool) -> String {
        let linked = includeLinkedPRs ? "closedByPullRequestsReferences(first: 3) { nodes { number url } }" : ""
        return """
        query($search: String!, $cursor: String) {
          search(query: $search, type: ISSUE, first: \(pageSize), after: $cursor) {
            issueCount
            pageInfo { hasNextPage endCursor }
            nodes { ... on Issue {
              number title url createdAt repository { nameWithOwner }
              labels(first: 10) { nodes { name } }
              assignees(first: 5) { nodes { login } }
              \(linked)
            } }
          }
        }
        """
    }

    public static let boardQuery = """
    query($owner: String!, $number: Int!, $cursor: String) {
      user(login: $owner) { projectV2(number: $number) { url items(first: \(pageSize), after: $cursor) {
        totalCount pageInfo { hasNextPage endCursor }
        nodes {
          content { __typename ... on Issue { url } }
          fieldValues(first: 20) { nodes {
            __typename ... on ProjectV2ItemFieldSingleSelectValue { name field { ... on ProjectV2FieldCommon { name } } }
          } }
        }
      } } }
    }
    """

    public static func issueRequestBody(search: String, cursor: String?, includeLinkedPRs: Bool) -> Data {
        var variables: [String: Any] = ["search": search]
        if let cursor { variables["cursor"] = cursor }
        return try! JSONSerialization.data(withJSONObject: [
            "query": issueQuery(includeLinkedPRs: includeLinkedPRs), "variables": variables,
        ])
    }

    public static func boardRequestBody(cursor: String?) -> Data {
        var variables: [String: Any] = ["owner": boardOwner, "number": boardNumber]
        if let cursor { variables["cursor"] = cursor }
        return try! JSONSerialization.data(withJSONObject: ["query": boardQuery, "variables": variables])
    }

    // MARK: Suchanfragen

    /// Alle eigenen Repos des angemeldeten Accounts.
    public static let ownReposSearch = "\(searchPrefix) user:@me"

    /// Verteilt `repos` (`owner/name`) auf Suchanfragen, jede höchstens `maxSearchLength` lang.
    public static func repoSearches(_ repos: [String]) -> [String] {
        var searches: [String] = []
        var current = searchPrefix
        var hasRepo = false
        for repo in repos {
            let part = " repo:\(repo)"
            if hasRepo, current.count + part.count > maxSearchLength {
                searches.append(current)
                current = searchPrefix
                hasRepo = false
            }
            current += part
            hasRepo = true
        }
        if hasRepo { searches.append(current) }
        return searches
    }

    /// Repos außerhalb des eigenen Accounts, deren Issues abgerufen werden: angeheftet, ausdrücklich
    /// eingeblendet (nur Hosts mit Standard „ausgeblendet“ brauchen das), oder mit PRs im Snapshot –
    /// jeweils ohne ausgeblendete. `owner/name`, sortiert, ohne Doppelte.
    public static func explicitRepos(host: String, pinned: [String], shown: [String], hidden: [String],
                                     hostDefaults: [String: RepoDefault], prSnapshot: PRSnapshot?) -> [String] {
        var keys = Set(pinned + shown)
        if let snapshot = prSnapshot {
            for pr in snapshot.toReview + snapshot.mine where !pr.repository.isEmpty {
                keys.insert("\(host)/\(pr.repository)")
            }
        }
        let repos = keys.filter { key in
            !PRAggregator.isHidden(repoKey: key, pinned: pinned, hidden: hidden, shown: shown,
                                   hostDefaults: hostDefaults)
        }.compactMap { RepoSelection.repository(forKey: $0, host: host) }
        return Array(Set(repos)).sorted()
    }

    // MARK: Parser

    public struct IssuePage: Equatable {
        public let issues: [RepoIssue]
        public let issueCount: Int
        public let hasNextPage: Bool
        public let endCursor: String?
        /// Erste Fehlermeldung einer Teilantwort.
        public let warning: String?
    }

    public struct BoardPage: Equatable {
        /// Issue-URL → Kartenwerte
        public let cards: [String: BoardCard]
        public let boardURL: URL?
        public let hasNextPage: Bool
        public let endCursor: String?
    }

    public static func parseIssues(_ data: Data, host: String) throws -> IssuePage {
        guard let response = try? JSONDecoder().decode(IssueResponse.self, from: data) else {
            throw GitHubError.decoding
        }
        guard let search = response.data?.search else {
            throw GitHubError.graphql(response.errors?.first?.message ?? L10n.t("keine Daten"))
        }
        let issues = search.nodes.compactMap { node -> RepoIssue? in
            guard let n = node, let number = n.number, let title = n.title,
                  let urlString = n.url, let url = URL(string: urlString),
                  let repository = n.repository?.nameWithOwner else { return nil }
            let linked = n.closedByPullRequestsReferences?.nodes?.compactMap { ref -> LinkedPR? in
                guard let ref, let number = ref.number, let s = ref.url, let url = URL(string: s) else { return nil }
                return LinkedPR(number: number, url: url)
            }.first
            return RepoIssue(host: host, repository: repository, number: number, title: title, url: url,
                             createdAt: n.createdAt.flatMap(GitHubAPI.parseDate),
                             labels: n.labels?.nodes?.compactMap { $0?.name } ?? [],
                             assignees: n.assignees?.nodes?.compactMap { $0?.login } ?? [],
                             linkedPR: linked)
        }
        return IssuePage(issues: issues, issueCount: search.issueCount ?? issues.count,
                         hasNextPage: search.pageInfo?.hasNextPage ?? false,
                         endCursor: search.pageInfo?.endCursor, warning: response.errors?.first?.message)
    }

    /// Wirft `GitHubError.missingScope("read:project")`, wenn dem Token das Recht fehlt.
    public static func parseBoard(_ data: Data) throws -> BoardPage {
        guard let response = try? JSONDecoder().decode(BoardResponse.self, from: data) else {
            throw GitHubError.decoding
        }
        if let errors = response.errors, errors.contains(where: isScopeError) {
            throw GitHubError.missingScope("read:project")
        }
        guard let project = response.data?.user?.projectV2 else {
            throw GitHubError.graphql(response.errors?.first?.message ?? L10n.t("Board nicht gefunden"))
        }
        var cards: [String: BoardCard] = [:]
        for item in project.items.nodes.compactMap({ $0 }) {
            // Karten mit PRs, Entwürfen oder ohne Zugriff haben keine Issue-URL und fallen weg;
            // nur Issues stehen in der Liste.
            guard item.content?.typename == "Issue", let url = item.content?.url else { continue }
            var status: String?, priority: String?, autonomy: String?
            for value in item.fieldValues?.nodes?.compactMap({ $0 }) ?? [] {
                guard value.typename == "ProjectV2ItemFieldSingleSelectValue", let name = value.name else { continue }
                switch value.field?.name {
                case "Status": status = name
                case "Priority": priority = name
                case "Autonomy": autonomy = name
                default: break
                }
            }
            cards[url] = BoardCard(status: status, priority: priority, autonomy: autonomy)
        }
        return BoardPage(cards: cards, boardURL: project.url.flatMap { URL(string: $0) },
                         hasNextPage: project.items.pageInfo?.hasNextPage ?? false,
                         endCursor: project.items.pageInfo?.endCursor)
    }

    private static func isScopeError(_ error: GQLError) -> Bool {
        if error.type == "INSUFFICIENT_SCOPES" { return true }
        let m = error.message.lowercased()
        return m.contains("read:project") || m.contains("required scopes")
    }

    /// Hängt die Boardwerte an die Issues. Ein Issue ohne Karte behält `board == nil`.
    public static func merge(_ issues: [RepoIssue], cards: [String: BoardCard]) -> [RepoIssue] {
        issues.map { cards[$0.url.absoluteString].map($0.with(board:)) ?? $0 }
    }

    private struct GQLError: Decodable { let message: String; let type: String? }
    private struct IssueResponse: Decodable { let data: IssueData?; let errors: [GQLError]? }
    private struct IssueData: Decodable { let search: Search? }
    private struct Search: Decodable {
        let issueCount: Int?; let pageInfo: PageInfo?; let nodes: [Node?]
    }
    private struct PageInfo: Decodable { let hasNextPage: Bool?; let endCursor: String? }
    private struct Node: Decodable {
        let number: Int?; let title: String?; let url: String?; let createdAt: String?
        let repository: Repo?
        let labels: Labels?; let assignees: Assignees?
        let closedByPullRequestsReferences: Refs?
    }
    private struct Repo: Decodable { let nameWithOwner: String? }
    private struct Labels: Decodable { let nodes: [Label?]? }
    private struct Label: Decodable { let name: String? }
    private struct Assignees: Decodable { let nodes: [Assignee?]? }
    private struct Assignee: Decodable { let login: String? }
    private struct Refs: Decodable { let nodes: [Ref?]? }
    private struct Ref: Decodable { let number: Int?; let url: String? }

    private struct BoardResponse: Decodable { let data: BoardData?; let errors: [GQLError]? }
    private struct BoardData: Decodable { let user: BoardUser? }
    private struct BoardUser: Decodable { let projectV2: Project? }
    private struct Project: Decodable { let url: String?; let items: Items }
    private struct Items: Decodable { let pageInfo: PageInfo?; let nodes: [Item?] }
    private struct Item: Decodable { let content: Content?; let fieldValues: FieldValues? }
    private struct Content: Decodable {
        let typename: String?; let url: String?
        enum CodingKeys: String, CodingKey { case typename = "__typename", url }
    }
    private struct FieldValues: Decodable { let nodes: [FieldValue?]? }
    private struct FieldValue: Decodable {
        let typename: String?; let name: String?; let field: Field?
        enum CodingKeys: String, CodingKey { case typename = "__typename", name, field }
    }
    private struct Field: Decodable { let name: String? }
}
