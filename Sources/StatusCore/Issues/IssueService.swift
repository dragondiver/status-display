import Foundation

/// Schickt eine GraphQL-Anfrage und liefert den Antworttext. Austauschbar, damit der Ablauf in
/// `IssueService` ohne Netz geprüft werden kann.
public protocol GraphQLTransport {
    func post(host: String, token: String, body: Data) async throws -> Data
}

public struct URLSessionTransport: GraphQLTransport {
    private let session: URLSession
    public init(session: URLSession = .shared) { self.session = session }

    public func post(host: String, token: String, body: Data) async throws -> Data {
        var request = URLRequest(url: GitHubAPI.graphqlURL(host: host), timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw GitHubError.http(0)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw GitHubError.http(status) }
        return data
    }
}

/// Ruft die offenen Issues eines Hosts samt Board-Spalten ab (status-display#76).
public struct IssueService {
    private let tokens: TokenProviding
    private let transport: GraphQLTransport

    public init(tokens: TokenProviding, transport: GraphQLTransport = URLSessionTransport()) {
        self.tokens = tokens
        self.transport = transport
    }

    /// - Parameters:
    ///   - includeOwnRepos: alle Repos des Accounts lesen (Host-Standard „normal“).
    ///   - repos: weitere Repos (`owner/name`), siehe `IssueAPI.explicitRepos`.
    /// Ein Fehler beim Issue-Abruf wirft; ein Fehler beim Board nicht – er steht dann in
    /// `IssueSnapshot.board`, und die Issues kommen trotzdem.
    public func fetch(host: String, includeOwnRepos: Bool, repos: [String],
                      now: Date = Date()) async throws -> IssueSnapshot {
        guard host == "github.com" || URL(string: "https://\(host)/api/graphql") != nil else {
            throw GitHubError.graphql(L10n.t("ungültiger Host"))
        }
        let tokens = self.tokens
        let token = try await Task.detached { try tokens.token(for: host) }.value
        let includeLinked = host == IssueAPI.boardHost

        var searches = IssueAPI.repoSearches(repos)
        if includeOwnRepos { searches.insert(IssueAPI.ownReposSearch, at: 0) }

        var byURL: [String: RepoIssue] = [:]
        var order: [String] = []
        var warnings: [String] = []
        for search in searches {
            var cursor: String?
            var pages = 0
            while true {
                pages += 1
                let body = IssueAPI.issueRequestBody(search: search, cursor: cursor, includeLinkedPRs: includeLinked)
                let page = try IssueAPI.parseIssues(try await transport.post(host: host, token: token, body: body),
                                                    host: host)
                for issue in page.issues where byURL[issue.id] == nil {
                    byURL[issue.id] = issue
                    order.append(issue.id)
                }
                if let w = page.warning, !warnings.contains(w) { warnings.append(w) }
                guard page.hasNextPage, let next = page.endCursor else { break }
                if pages >= IssueAPI.maxIssuePages {
                    warnings.append(L10n.f("mehr als %lld Issues in einer Suche, Liste unvollständig", pages * IssueAPI.pageSize))
                    break
                }
                cursor = next
            }
        }
        var issues = order.compactMap { byURL[$0] }

        var board = BoardAvailability.notApplicable
        if host == IssueAPI.boardHost {
            do {
                let result = try await fetchBoard(host: host, token: token)
                issues = IssueAPI.merge(issues, cards: result.cards)
                board = .loaded(url: result.url)
                if result.truncated {
                    warnings.append(L10n.f("Board hat mehr als %lld Karten, Spalten unvollständig",
                                           IssueAPI.maxBoardPages * IssueAPI.pageSize))
                }
            } catch GitHubError.missingScope {
                board = .missingScope
            } catch let error as GitHubError {
                board = .failed(error.message)
            } catch {
                board = .failed(GitHubError.http(0).message)
            }
        }
        return IssueSnapshot(host: host, issues: issues, board: board, fetchedAt: now, warnings: warnings)
    }

    private func fetchBoard(host: String, token: String) async throws
        -> (cards: [String: BoardCard], url: URL?, truncated: Bool) {
        var cards: [String: BoardCard] = [:]
        var url: URL?
        var cursor: String?
        var pages = 0
        while true {
            pages += 1
            let page = try IssueAPI.parseBoard(
                try await transport.post(host: host, token: token, body: IssueAPI.boardRequestBody(cursor: cursor)))
            cards.merge(page.cards) { _, new in new }
            url = url ?? page.boardURL
            guard page.hasNextPage, let next = page.endCursor else { return (cards, url, false) }
            if pages >= IssueAPI.maxBoardPages { return (cards, url, true) }
            cursor = next
        }
    }
}
