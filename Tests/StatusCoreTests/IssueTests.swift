import XCTest
@testable import StatusCore

final class IssueTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_790_000_000)
    private let gh = "github.com"

    // MARK: Feste Antworten

    private let issuePage = """
    {"data":{"search":{"issueCount":3,"pageInfo":{"hasNextPage":true,"endCursor":"C1"},"nodes":[
      {"number":5,"title":"Frage zur Pinbelegung","url":"https://github.com/o/rundfunk/issues/5","createdAt":"2026-12-01T10:00:00Z",
       "repository":{"nameWithOwner":"o/rundfunk"},
       "labels":{"nodes":[{"name":"question"},{"name":"hardware"}]},
       "assignees":{"nodes":[{"login":"florian"}]},
       "closedByPullRequestsReferences":{"nodes":[{"number":9,"url":"https://github.com/o/rundfunk/pull/9"}]}},
      {"number":6,"title":"Ohne alles","url":"https://github.com/o/rundfunk/issues/6","repository":{"nameWithOwner":"o/rundfunk"}},
      {},
      null,
      {"number":7,"title":"Kein Repo","url":"https://github.com/o/x/issues/7"}
    ]}}}
    """

    private func boardJSON(items: String, next: Bool = false, errors: String? = nil) -> Data {
        let err = errors.map { ",\"errors\":\($0)" } ?? ""
        return Data("""
        {"data":{"user":{"projectV2":{"url":"https://github.com/users/dragondiver/projects/3","items":{
          "totalCount":3,"pageInfo":{"hasNextPage":\(next),"endCursor":"B1"},"nodes":[\(items)]}}}}\(err)}
        """.utf8)
    }

    private func card(_ url: String, status: String?, priority: String? = nil, autonomy: String? = nil) -> String {
        func value(_ field: String, _ v: String?) -> String? {
            v.map { "{\"__typename\":\"ProjectV2ItemFieldSingleSelectValue\",\"name\":\"\($0)\",\"field\":{\"name\":\"\(field)\"}}" }
        }
        let values = ["{\"__typename\":\"ProjectV2ItemFieldTextValue\"}", value("Status", status),
                      value("Priority", priority), value("Autonomy", autonomy)].compactMap { $0 }
        return "{\"content\":{\"__typename\":\"Issue\",\"url\":\"\(url)\"},\"fieldValues\":{\"nodes\":[\(values.joined(separator: ","))]}}"
    }

    private func issue(_ n: Int, repo: String = "o/rundfunk", labels: [String] = [], status: String? = nil,
                       priority: String? = nil, autonomy: String? = nil, onBoard: Bool = true) -> RepoIssue {
        let board = onBoard ? BoardCard(status: status, priority: priority, autonomy: autonomy) : nil
        return RepoIssue(host: gh, repository: repo, number: n, title: "Issue \(n)",
                         url: URL(string: "https://github.com/\(repo)/issues/\(n)")!, labels: labels, board: board)
    }

    // MARK: Parser

    func testParseIssuesReadsFieldsAndDropsBrokenNodes() throws {
        let page = try IssueAPI.parseIssues(Data(issuePage.utf8), host: gh)
        XCTAssertEqual(page.issues.map(\.number), [5, 6])
        XCTAssertTrue(page.hasNextPage)
        XCTAssertEqual(page.endCursor, "C1")
        XCTAssertEqual(page.issueCount, 3)
        let first = page.issues[0]
        XCTAssertEqual(first.repository, "o/rundfunk")
        XCTAssertEqual(first.labels, ["question", "hardware"])
        XCTAssertEqual(first.assignees, ["florian"])
        XCTAssertEqual(first.linkedPR?.number, 9)
        XCTAssertNotNil(first.createdAt)
        XCTAssertTrue(first.isQuestion)
        XCTAssertEqual(first.repoKey, "github.com/o/rundfunk")
        XCTAssertFalse(page.issues[1].isQuestion)
        XCTAssertNil(page.issues[1].linkedPR)
    }

    func testParseIssuesWithoutDataThrows() {
        XCTAssertThrowsError(try IssueAPI.parseIssues(Data(#"{"errors":[{"message":"Bad"}]}"#.utf8), host: gh)) {
            XCTAssertEqual($0 as? GitHubError, .graphql("Bad"))
        }
        XCTAssertThrowsError(try IssueAPI.parseIssues(Data("kaputt".utf8), host: gh)) {
            XCTAssertEqual($0 as? GitHubError, .decoding)
        }
    }

    func testParseBoardMapsFieldsAndIgnoresPullRequests() throws {
        let items = [
            card("https://github.com/o/a/issues/1", status: "In Progress", priority: "High", autonomy: "Autonomous"),
            card("https://github.com/o/a/issues/2", status: "Ready"),
            "{\"content\":{\"__typename\":\"PullRequest\"},\"fieldValues\":{\"nodes\":[]}}",
            "{\"content\":null,\"fieldValues\":{\"nodes\":[]}}",
            card("https://github.com/o/a/issues/3", status: nil),
        ].joined(separator: ",")
        let page = try IssueAPI.parseBoard(boardJSON(items: items, next: true))
        XCTAssertEqual(page.cards["https://github.com/o/a/issues/1"],
                       BoardCard(status: "In Progress", priority: "High", autonomy: "Autonomous"))
        XCTAssertEqual(page.cards["https://github.com/o/a/issues/2"], BoardCard(status: "Ready"))
        XCTAssertEqual(page.cards["https://github.com/o/a/issues/3"], BoardCard())
        XCTAssertEqual(page.cards.count, 3)
        XCTAssertTrue(page.hasNextPage)
        XCTAssertEqual(page.boardURL?.absoluteString, "https://github.com/users/dragondiver/projects/3")
    }

    func testParseBoardMissingScopeIsDetected() {
        let json = #"""
        {"data":{"user":{"projectV2":null}},"errors":[{"type":"INSUFFICIENT_SCOPES","path":["user","projectV2"],
        "message":"Your token has not been granted the required scopes to execute this query. The 'projectV2' field requires one of the following scopes: ['read:project']"}]}
        """#
        XCTAssertThrowsError(try IssueAPI.parseBoard(Data(json.utf8))) {
            XCTAssertEqual($0 as? GitHubError, .missingScope("read:project"))
        }
        XCTAssertEqual(GitHubError.missingScope("read:project").message,
                       "Token ohne Recht read:project: gh auth refresh -s read:project")
    }

    func testParseBoardWithoutProjectIsLoudError() {
        let json = #"{"data":{"user":{"projectV2":null}}}"#
        XCTAssertThrowsError(try IssueAPI.parseBoard(Data(json.utf8))) {
            XCTAssertEqual($0 as? GitHubError, .graphql("Board nicht gefunden"))
        }
    }

    func testMergeKeepsIssuesWithoutCard() {
        let issues = [issue(1, onBoard: false), issue(2, onBoard: false)]
        let merged = IssueAPI.merge(issues, cards: ["https://github.com/o/rundfunk/issues/1":
                                                      BoardCard(status: "Ready", priority: "Low", autonomy: "Supervised")])
        XCTAssertEqual(merged.count, 2)
        XCTAssertEqual(merged[0].board?.status, "Ready")
        XCTAssertEqual(merged[0].board?.autonomy, "Supervised")
        XCTAssertNil(merged[1].board)
    }

    // MARK: Suchanfragen

    func testRepoSearchesRespectLengthLimit() {
        let repos = (0..<40).map { "dragondiver/repository-number-\($0)" }
        let searches = IssueAPI.repoSearches(repos)
        XCTAssertGreaterThan(searches.count, 1)
        XCTAssertTrue(searches.allSatisfy { $0.count <= IssueAPI.maxSearchLength })
        let covered = searches.flatMap { $0.split(separator: " ").filter { $0.hasPrefix("repo:") } }
        XCTAssertEqual(covered.count, 40)
        XCTAssertTrue(IssueAPI.repoSearches([]).isEmpty)
    }

    func testExplicitReposUseSelectionAndPRRepos() {
        let snap = PRSnapshot(host: "ghe.example.com", toReview: [
            PullRequest(number: 1, title: "t", repository: "team/api", url: URL(string: "https://ghe.example.com/team/api/pull/1")!, ciFailing: false),
            PullRequest(number: 2, title: "t", repository: "team/web", url: URL(string: "https://ghe.example.com/team/web/pull/2")!, ciFailing: false),
        ], mine: [], fetchedAt: t0)
        let repos = IssueAPI.explicitRepos(host: "ghe.example.com",
                                           pinned: ["ghe.example.com/team/docs"],
                                           shown: ["ghe.example.com/team/web", "github.com/o/other"],
                                           hidden: ["ghe.example.com/team/api"],
                                           hostDefaults: ["ghe.example.com": .hidden], prSnapshot: snap)
        // api ist ausgeblendet, other gehört zu einem anderen Host.
        XCTAssertEqual(repos, ["team/docs", "team/web"])
    }

    // MARK: Gruppierung

    func testBoardGroupingOrderCollapsedAndFallback() {
        let issues = [
            issue(1, status: "Backlog"), issue(2, status: "In Progress"), issue(3, status: "Watching"),
            issue(4, status: "Ideas"), issue(5, status: "Ideas"), issue(6, status: "Ready"),
            issue(7, onBoard: false), issue(8, status: nil), issue(9, status: "Done"),
            issue(10, status: "Inbox"), issue(11, status: "Review"),
        ]
        let l = IssueListing.build(issues, useBoard: true)
        XCTAssertEqual(l.mode, .board)
        XCTAssertEqual(l.groups.map(\.title),
                       ["In Progress", "Ready", "Review", "Inbox", "Backlog", "Done", "ohne Spalte"])
        XCTAssertEqual(l.collapsed.map(\.title), ["Watching", "Ideas"])
        XCTAssertEqual(l.collapsedSummary, "Watching 1 · Ideas 2")
        XCTAssertEqual(l.groups.last?.issues.map(\.number), [7, 8])
        XCTAssertEqual(l.total, issues.count)
    }

    func testBoardGroupSortsByPriorityThenNumber() {
        let l = IssueListing.build([issue(3, status: "Ready", priority: "Low"),
                                    issue(2, status: "Ready", priority: "High"),
                                    issue(1, status: "Ready"),
                                    issue(4, status: "Ready", priority: "High")], useBoard: true)
        XCTAssertEqual(l.groups[0].issues.map(\.number), [2, 4, 3, 1])
    }

    func testLabelGroupingFallbackKeepsEveryIssue() {
        let issues = [issue(1, labels: ["enhancement"], onBoard: false), issue(2, labels: ["bug", "enhancement"], onBoard: false),
                      issue(3, onBoard: false), issue(4, labels: ["bug"], onBoard: false)]
        let l = IssueListing.build(issues, useBoard: false)
        XCTAssertEqual(l.mode, .label)
        XCTAssertEqual(l.groups.map(\.title), ["bug", "enhancement", "ohne Label"])
        XCTAssertTrue(l.collapsed.isEmpty)
        XCTAssertEqual(l.total, 4)
        XCTAssertEqual(l.groups.last?.title, "ohne Label")
        XCTAssertEqual(l.groups.last?.issues.map(\.number), [3])
    }

    // MARK: Aggregator

    private func snapshot(_ issues: [RepoIssue], board: BoardAvailability = .notApplicable, host: String? = nil,
                          warnings: [String] = []) -> IssueSnapshot {
        IssueSnapshot(host: host ?? gh, issues: issues, board: board, fetchedAt: t0, warnings: warnings)
    }

    func testQuestionCountsPerRepo() {
        var a = IssueAggregator()
        a.record(snapshot([issue(1, labels: ["question"]), issue(2, labels: ["Question"]), issue(3),
                           issue(4, repo: "o/other", labels: ["question"])]))
        XCTAssertEqual(a.questionCounts(), ["github.com/o/rundfunk": 2, "github.com/o/other": 1])
    }

    func testFooterLinesAreLoud() {
        var a = IssueAggregator()
        a.record(snapshot([], board: .missingScope))
        a.record(snapshot([], board: .notApplicable, host: "ghe.example.com"))
        a.record(.http(500), host: "ghe.example.com")
        let lines = a.footerLines(hosts: [gh, "ghe.example.com"])
        XCTAssertEqual(lines.count, 2)
        XCTAssertTrue(lines[0].contains("gh auth refresh -s read:project"))
        XCTAssertEqual(lines[1], "ghe.example.com: Issues: HTTP 500")
        XCTAssertTrue(a.errors["ghe.example.com"] != nil)

        var b = IssueAggregator()
        b.record(snapshot([], board: .failed("HTTP 502"), warnings: ["zu viel"]))
        XCTAssertEqual(b.footerLines(hosts: [gh]), ["github.com: Board: HTTP 502", "github.com: Issues, Hinweis: zu viel"])
        XCTAssertTrue(IssueAggregator().footerLines(hosts: [gh]).isEmpty)
    }

    // MARK: Dashboard

    private func build(issues: [RepoIssue], board: BoardAvailability = .loaded(url: URL(string: "https://github.com/users/dragondiver/projects/3")),
                       prs: [PullRequest] = [], hidden: [String] = []) -> Dashboard {
        var p = PRAggregator()
        p.record(PRSnapshot(host: gh, toReview: [], mine: prs, fetchedAt: t0))
        var i = IssueAggregator()
        i.record(snapshot(issues, board: board))
        return Dashboard.build(prs: p, agents: [], now: t0, hosts: [gh], hidden: hidden, issues: i)
    }

    private func pr(_ n: Int, repo: String) -> PullRequest {
        PullRequest(number: n, title: "PR", repository: repo, url: URL(string: "https://github.com/\(repo)/pull/\(n)")!,
                    ciFailing: false, createdAt: t0)
    }

    func testQuestionsAreWaitingAndOrange() {
        let d = build(issues: [issue(1, labels: ["question"]), issue(2)])
        XCTAssertEqual(d.count(.waiting), 1)
        let item = d.waiting[0]
        XCTAssertEqual(item.tags, [.question])
        XCTAssertEqual(DashboardTag.question.label, "Frage")
        XCTAssertTrue(item.isWaitingForMe)
        XCTAssertEqual(item.markKind, .waiting)
        XCTAssertEqual(item.repoKey, "github.com/o/rundfunk")
    }

    func testReposShowPRAndIssueCounts() {
        let d = build(issues: [issue(1), issue(2, labels: ["question"]), issue(3, repo: "o/only-issues")],
                      prs: [pr(10, repo: "o/withprs")])
        XCTAssertEqual(d.repos.map(\.name), ["rundfunk", "withprs", "only-issues"])
        let by = Dictionary(uniqueKeysWithValues: d.repos.map { ($0.name, $0) })
        XCTAssertEqual(by["withprs"]?.count, 1)
        XCTAssertEqual(by["withprs"]?.issueCount, 0)
        XCTAssertEqual(by["rundfunk"]?.count, 0)
        XCTAssertEqual(by["rundfunk"]?.issueCount, 2)
        XCTAssertEqual(by["rundfunk"]?.hasWaiting, true)
        XCTAssertEqual(by["only-issues"]?.hasWaiting, false)
        // Fragen stehen nicht in der PR-Liste eines Repos.
        XCTAssertTrue(d.items(inRepo: "github.com/o/rundfunk").isEmpty)
    }

    func testPinnedEmptyRepoIsNotInSidebarButStaysOnDisplay() {
        var p = PRAggregator()
        p.record(PRSnapshot(host: gh, toReview: [], mine: [pr(10, repo: "o/withprs")], fetchedAt: t0))
        let pinned = ["github.com/o/empty"]
        let d = Dashboard.build(prs: p, agents: [], now: t0, hosts: [gh], pinned: pinned)
        XCTAssertEqual(d.repos.map(\.name), ["withprs"])
        let zone = p.zone(now: t0, hosts: [gh], pinned: pinned)
        XCTAssertTrue(zone.rows.contains { $0.repository == "empty" })
    }

    func testServiceWarnsWhenBoardHasTooManyPages() async throws {
        let more = boardJSON(items: card("https://github.com/o/a/issues/1", status: "Ready"), next: true)
        let fake = FakeTransport(issues: [onePage(1, next: false)]) { _ in .success(more) }
        let snap = try await IssueService(tokens: StaticTokens(), transport: fake)
            .fetch(host: gh, includeOwnRepos: true, repos: [], now: t0)
        XCTAssertEqual(fake.boardCalls, IssueAPI.maxBoardPages)
        XCTAssertTrue(snap.warnings.contains { $0.contains("Board hat mehr als") })
    }

    func testHiddenReposHaveNoIssuesNorQuestions() {
        let d = build(issues: [issue(1, labels: ["question"]), issue(2, repo: "o/shown")],
                      hidden: ["github.com/o/rundfunk"])
        XCTAssertEqual(d.repos.map(\.name), ["shown"])
        XCTAssertEqual(d.count(.waiting), 0)
        XCTAssertEqual(d.issues.map(\.number), [2])
    }

    func testIssueListingUsesBoardOnlyForBoardHosts() {
        let issues = [issue(1, labels: ["bug"], status: "Ready", priority: "High", autonomy: "Autonomous")]
        let withBoard = build(issues: issues)
        XCTAssertEqual(withBoard.issueListing(inRepo: "github.com/o/rundfunk").mode, .board)
        XCTAssertEqual(withBoard.boardURLs[gh]?.absoluteString, "https://github.com/users/dragondiver/projects/3")
        let noScope = build(issues: issues, board: .missingScope)
        let listing = noScope.issueListing(inRepo: "github.com/o/rundfunk")
        XCTAssertEqual(listing.mode, .label)
        XCTAssertEqual(listing.groups.map(\.title), ["bug"])
        XCTAssertTrue(noScope.issueFooterLines.contains { $0.contains("gh auth refresh -s read:project") })
        XCTAssertNil(noScope.boardURLs[gh])
    }

    // MARK: Anzeige (AKP02 / Board-Fenster)

    func testQuestionsCountInOrangeReviewNumberOnDisplay() {
        var p = PRAggregator()
        p.record(PRSnapshot(host: gh, toReview: [], mine: [pr(10, repo: "o/withprs")], fetchedAt: t0))
        let zone = p.zone(now: t0, hosts: [gh], questions: ["github.com/o/withprs": 2, "github.com/o/onlyq": 1])
        let rows = Dictionary(uniqueKeysWithValues: zone.rows.map { ($0.repository, $0) })
        XCTAssertEqual(rows["withprs"]?.reviewNumber, 2)
        XCTAssertEqual(rows["withprs"]?.hasExtraReview, true)
        XCTAssertEqual(rows["onlyq"]?.reviewNumber, 1)
        XCTAssertEqual(rows["onlyq"]?.hasExtraReview, true)
        // Reviews bleiben getrennt.
        XCTAssertEqual(rows["withprs"]?.toReview, 0)
        XCTAssertEqual(zone.rows.first?.reviewNumber ?? 0 > 0, true)
        // Ohne Fragen bleibt alles wie zuvor.
        let plain = p.zone(now: t0, hosts: [gh])
        XCTAssertEqual(plain.rows.first?.hasExtraReview, false)
        XCTAssertEqual(plain.rows.first?.reviewNumber, 0)
    }

    func testHiddenRepoQuestionsDoNotAppearOnDisplay() {
        var p = PRAggregator()
        p.record(PRSnapshot(host: gh, toReview: [], mine: [], fetchedAt: t0))
        let zone = p.zone(now: t0, hosts: [gh], hidden: ["github.com/o/secret"],
                          questions: ["github.com/o/secret": 1])
        XCTAssertTrue(zone.rows.isEmpty)
    }

    // MARK: Ablauf des Service (ohne Netz)

    private struct StaticTokens: TokenProviding { func token(for host: String) throws -> String { "t" } }

    private final class FakeTransport: GraphQLTransport, @unchecked Sendable {
        var issueBodies: [Data] = []
        var boardCalls = 0
        let issueResponses: [Data]
        let boardResponse: (Int) -> Result<Data, GitHubError>
        init(issues: [Data], board: @escaping (Int) -> Result<Data, GitHubError>) {
            issueResponses = issues; boardResponse = board
        }
        func post(host: String, token: String, body: Data) async throws -> Data {
            let text = String(decoding: body, as: UTF8.self)
            if text.contains("projectV2") {
                boardCalls += 1
                return try boardResponse(boardCalls).get()
            }
            issueBodies.append(body)
            return issueResponses[min(issueBodies.count - 1, issueResponses.count - 1)]
        }
    }

    private func onePage(_ n: Int, next: Bool) -> Data {
        Data("""
        {"data":{"search":{"issueCount":\(n),"pageInfo":{"hasNextPage":\(next),"endCursor":"c\(n)"},"nodes":[
        {"number":\(n),"title":"I\(n)","url":"https://github.com/o/a/issues/\(n)","repository":{"nameWithOwner":"o/a"}}]}}}
        """.utf8)
    }

    func testServicePagesMergesBoardAndKeepsIssuesWhenScopeMissing() async throws {
        let fake = FakeTransport(issues: [onePage(1, next: true), onePage(2, next: false)]) { _ in
            .success(self.boardJSON(items: self.card("https://github.com/o/a/issues/1", status: "Ready", priority: "High")))
        }
        let service = IssueService(tokens: StaticTokens(), transport: fake)
        let snap = try await service.fetch(host: gh, includeOwnRepos: true, repos: [], now: t0)
        XCTAssertEqual(snap.issues.map(\.number), [1, 2])
        XCTAssertEqual(snap.issues[0].board?.status, "Ready")
        XCTAssertNil(snap.issues[1].board)
        XCTAssertEqual(snap.board, .loaded(url: URL(string: "https://github.com/users/dragondiver/projects/3")))
        XCTAssertEqual(fake.issueBodies.count, 2)
        XCTAssertTrue(String(decoding: fake.issueBodies[0], as: UTF8.self).contains("user:@me"))

        let scopeJSON = Data(#"{"data":{"user":{"projectV2":null}},"errors":[{"type":"INSUFFICIENT_SCOPES","message":"read:project"}]}"#.utf8)
        let noScope = FakeTransport(issues: [onePage(1, next: false)]) { _ in .success(scopeJSON) }
        let s2 = try await IssueService(tokens: StaticTokens(), transport: noScope)
            .fetch(host: gh, includeOwnRepos: true, repos: [], now: t0)
        XCTAssertEqual(s2.issues.count, 1)
        XCTAssertEqual(s2.board, .missingScope)
    }

    func testServiceOnOtherHostHasNoBoardAndNoLinkedPRField() async throws {
        let fake = FakeTransport(issues: [onePage(1, next: false)]) { _ in .failure(.http(500)) }
        let snap = try await IssueService(tokens: StaticTokens(), transport: fake)
            .fetch(host: "ghe.example.com", includeOwnRepos: false, repos: ["team/api"], now: t0)
        XCTAssertEqual(snap.board, .notApplicable)
        XCTAssertEqual(fake.boardCalls, 0)
        let body = String(decoding: fake.issueBodies[0], as: UTF8.self)
        XCTAssertFalse(body.contains("closedByPullRequestsReferences"))
        let json = try JSONSerialization.jsonObject(with: fake.issueBodies[0]) as? [String: Any]
        let search = (json?["variables"] as? [String: Any])?["search"] as? String
        XCTAssertEqual(search, "is:issue is:open archived:false repo:team/api")
    }

    func testServiceWarnsWhenPageLimitIsHit() async throws {
        let fake = FakeTransport(issues: [onePage(1, next: true)]) { _ in .failure(.http(500)) }
        let snap = try await IssueService(tokens: StaticTokens(), transport: fake)
            .fetch(host: gh, includeOwnRepos: true, repos: [], now: t0)
        XCTAssertEqual(fake.issueBodies.count, IssueAPI.maxIssuePages)
        XCTAssertTrue(snap.warnings.contains { $0.contains("unvollständig") })
        // Board-Fehler ist laut, die Issues bleiben.
        XCTAssertEqual(snap.board, .failed("HTTP 500"))
        XCTAssertEqual(snap.issues.count, 1)
    }
}
