import XCTest
@testable import StatusCore

/// Englische Texte der Kernlogik (status-display#79): `L10n.bundle` zeigt auf `en.lproj`, der Rest
/// der Tests läuft ohne Übersetzung und sieht unverändert Deutsch.
final class EnglishTextTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_790_000_000)
    private let gh = "github.com"

    override func setUp() {
        let lproj = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Resources/en.lproj")
        L10n.bundle = Bundle(path: lproj.path)!
        L10n.localeOverride = Locale(identifier: "en_DE")
    }

    override func tearDown() {
        L10n.bundle = .main
        L10n.localeOverride = nil
    }

    private func agent(_ state: AgentState, stale: Bool = false, since: Date? = nil, lastSeen: Date? = nil) -> AgentActivity {
        AgentActivity(id: UUID().uuidString, source: "x", name: "n", state: state,
                      since: since ?? t0, lastSeen: lastSeen ?? t0, isStale: stale)
    }

    private func pr(_ n: Int, repo: String = "acme/api", draft: Bool = false, codeOwner: Bool = false,
                    foreign: Bool = false, extra: Bool = false, failing: Bool = false, files: Int? = nil,
                    checks: CheckSummary? = nil, mergeable: Mergeable? = nil) -> PullRequest {
        PullRequest(number: n, title: "PR \(n)", repository: repo,
                    url: URL(string: "https://github.com/\(repo)/pull/\(n)")!, ciFailing: failing, isDraft: draft,
                    hasCodeOwnerRequestForMe: codeOwner, hasExtraRequestForMe: extra,
                    hasForeignApprovalOrChangesRequested: foreign, createdAt: t0.addingTimeInterval(-86_400),
                    additions: 7, deletions: 7, changedFiles: files, mergeable: mergeable, checks: checks)
    }

    func testBundleIsSwitchedAndOtherLanguageFallsBackToTheKey() {
        XCTAssertEqual(L10n.t("Beenden"), "Quit")
        XCTAssertEqual(L10n.t("Text ohne Übersetzung"), "Text ohne Übersetzung")
    }

    func testBoardText() {
        XCTAssertEqual(BoardText.since(t0, now: t0.addingTimeInterval(47 * 60 + 30)), "for 47 min")
        XCTAssertEqual(BoardText.since(t0, now: t0.addingTimeInterval(125 * 60)), "for 2:05 h")
        XCTAssertEqual(BoardText.agentLabel(agent(.running), now: t0), "running")
        XCTAssertEqual(BoardText.agentLabel(agent(.waiting), now: t0.addingTimeInterval(4 * 60)), "waiting 4 min")
        XCTAssertEqual(BoardText.agentLabel(agent(.error), now: t0), "error")
        XCTAssertEqual(BoardText.agentLabel(agent(.done), now: t0), "done")
        XCTAssertEqual(BoardText.agentLabel(agent(.running, stale: true), now: t0.addingTimeInterval(3 * 3600 + 5 * 60)),
                       "stale for 3:05 h")
    }

    func testBoardTextHiddenHintAndMeetingCountdown() {
        XCTAssertEqual(BoardText.visiblePRRows([], hiddenReviewCount: 2).hiddenHint, "Hidden · 2 to review")
        let utc = TimeZone(identifier: "UTC")!
        let start = t0.addingTimeInterval(5 * 60 - 30)
        let m = MeetingInfo(title: "x", startDate: start, endDate: start.addingTimeInterval(1800))
        XCTAssertEqual(BoardText.meetingCountdown(m, now: t0, timeZone: utc), "In 5 min")
        XCTAssertEqual(BoardText.meetingCountdown(m, now: start.addingTimeInterval(1), timeZone: utc), "Now")
        XCTAssertEqual(BoardText.clock(t0, timeZone: utc).count, 5, "Uhr bleibt HH:mm")
    }

    func testDashboardTextAges() {
        XCTAssertEqual(DashboardText.shortAge(from: t0, now: t0.addingTimeInterval(2 * 86_400 + 5)), "2 d")
        XCTAssertEqual(DashboardText.longAge(from: t0, now: t0.addingTimeInterval(20)), "just now")
        XCTAssertEqual(DashboardText.longAge(from: t0, now: t0.addingTimeInterval(60)), "1 minute ago")
        XCTAssertEqual(DashboardText.longAge(from: t0, now: t0.addingTimeInterval(5 * 60)), "5 minutes ago")
        XCTAssertEqual(DashboardText.longAge(from: t0, now: t0.addingTimeInterval(3600)), "1 hour ago")
        XCTAssertEqual(DashboardText.longAge(from: t0, now: t0.addingTimeInterval(3 * 3600)), "3 hours ago")
        XCTAssertEqual(DashboardText.longAge(from: t0, now: t0.addingTimeInterval(86_400)), "1 day ago")
        XCTAssertEqual(DashboardText.longAge(from: t0, now: t0.addingTimeInterval(2 * 86_400)), "2 days ago")
        XCTAssertEqual(DashboardText.noActiveAgents, "No active agents")
    }

    func testDashboardTextPullRequestDetails() {
        XCTAssertEqual(DashboardText.reason(pr(1, extra: true), isMine: false), "explicitly requested as reviewer")
        XCTAssertEqual(DashboardText.reason(pr(1, codeOwner: true), isMine: false),
                       "requested as code owner, nobody has reviewed yet")
        XCTAssertEqual(DashboardText.reason(pr(1, codeOwner: true, foreign: true), isMine: false),
                       "requested as code owner, already reviewed by others")
        XCTAssertEqual(DashboardText.reason(pr(1), isMine: true), "your PR")
        XCTAssertEqual(DashboardText.size(pr(1, files: 1)), "1 file · +7 −7")
        XCTAssertEqual(DashboardText.size(pr(1, files: 5)), "5 files · +7 −7")
        XCTAssertEqual(DashboardText.merge(pr(1, mergeable: .conflicting)), "Merge conflict")
        XCTAssertEqual(DashboardText.merge(pr(1, mergeable: .mergeable)), "no conflicts")
        XCTAssertEqual(DashboardText.author(pr(1), now: t0), "unknown · 1 day ago")
    }

    func testChecksAndReviews() {
        let mixed = CheckSummary(total: 8, passed: 5, failed: 2)
        XCTAssertEqual(DashboardText.checks(pr(1, checks: mixed)), "2 failing · 5 passing · 1 pending")
        XCTAssertEqual(DashboardText.checks(pr(1, draft: true, checks: mixed)), "2 failed · 5 passing · 1 pending")
        XCTAssertEqual(DashboardText.checks(pr(1, checks: CheckSummary(total: 8, passed: 8, failed: 0))), "8 of 8 passing")
        XCTAssertEqual(DashboardText.checks(pr(1, checks: CheckSummary(total: 0, passed: 0, failed: 0))), "no checks")
        XCTAssertEqual(DashboardText.checks(pr(1, failing: true)), "failing")
        XCTAssertEqual(DashboardText.checks(pr(1, draft: true, failing: true)), "failed")
        XCTAssertEqual(DashboardText.checks(pr(1)), "no data")
        XCTAssertEqual(DashboardText.reviews(pr(1)), "no reviews yet")
    }

    func testTagAndSectionTitles() {
        XCTAssertEqual(DashboardSection.waiting.title, "Waiting for you")
        XCTAssertEqual(DashboardSection.approved.title, "Already approved")
        XCTAssertEqual(DashboardTag.ciFailing.label, "CI failing")
        XCTAssertEqual(DashboardTag.changesRequested.label, "Changes requested")
        XCTAssertEqual(DashboardTag.agentStale.label, "stale")
        XCTAssertEqual(DashboardTag.agentWaiting.label, "waiting")
    }

    private func build(review: [PullRequest] = [], mine: [PullRequest] = [], agents: [AgentActivity] = [],
                       hidden: [String] = []) -> Dashboard {
        var a = PRAggregator()
        a.record(PRSnapshot(host: gh, toReview: review, mine: mine, fetchedAt: t0))
        return Dashboard.build(prs: a, agents: agents, now: t0, hosts: [gh], hidden: hidden)
    }

    func testDashboardSummaryPlural() {
        let running = AgentActivity(id: "r", source: "c", name: "r", state: .running, since: t0, lastSeen: t0)
        let d = build(review: [pr(1, codeOwner: true), pr(2, codeOwner: true), pr(3, codeOwner: true, foreign: true),
                               pr(4, codeOwner: true, foreign: true)],
                      mine: [pr(10), pr(11)], agents: [running, AgentActivity(id: "s", source: "c", name: "s",
                                                                              state: .running, since: t0, lastSeen: t0)])
        XCTAssertEqual(d.emptyTitle, "Nothing is waiting for you.")
        XCTAssertEqual(d.summary, "2 code owner reviews open · 2 of your PRs open · 2 agents running · "
                                  + "2 reviews already done by others")
    }

    func testDashboardSummarySingular() {
        let running = AgentActivity(id: "r", source: "c", name: "r", state: .running, since: t0, lastSeen: t0)
        let d = build(review: [pr(1, codeOwner: true), pr(3, codeOwner: true, foreign: true)], mine: [pr(10)],
                      agents: [running])
        XCTAssertEqual(d.summary, "1 code owner review open · 1 of your PRs open · 1 agent running · "
                                  + "1 review already done by others")
    }

    func testDashboardSummaryEmptyAndHidden() {
        XCTAssertEqual(build().summary, "No open PRs, no running agents.")
        XCTAssertEqual(build(review: [pr(1, repo: "acme/secret", codeOwner: true)],
                             hidden: ["github.com/acme/secret"]).summary, "1 in hidden repos")
        XCTAssertEqual(Dashboard.build(prs: PRAggregator(), agents: [], now: t0, hosts: [gh]).emptyTitle,
                       "No data from GitHub yet.")
    }

    func testStatusMenuBuilder() {
        XCTAssertEqual(StatusMenuBuilder.durationChoices.map(\.title),
                       ["Indefinitely", "30 Minutes", "1 Hour", "2 Hours", "Until End of Day"])
        XCTAssertEqual(StatusMenuBuilder.durationChoices.map(\.untilEndOfDay), [false, false, false, false, true])
        let names = StatusMenuBuilder.entries(presets: StatusPreset.defaults).map(\.presetName)
        XCTAssertEqual(names, ["Deep Focus", "In Meeting", "Easy Coding", "Available", "Pause"])
    }

    func testDefaultStatusNameIsOnlyTranslatedForDisplayAndNeverStored() {
        let available = StatusPreset.defaults.first { $0.id == StatusPreset.availableID }!
        XCTAssertEqual(available.name, "Verfügbar")
        XCTAssertEqual(available.displayName, "Available")
        XCTAssertEqual(StatusPreset(id: StatusPreset.availableID, name: "Frei", colorHex: "#000000").displayName, "Frei")
        XCTAssertEqual(StatusPreset(id: "other", name: "Verfügbar", colorHex: "#000000").displayName, "Verfügbar")
        XCTAssertEqual(StatusPreset.storedName(displayed: "Available", id: StatusPreset.availableID), "Verfügbar")
        XCTAssertEqual(StatusPreset.storedName(displayed: "Free", id: StatusPreset.availableID), "Free")

        let suite = "test.sd79.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = StatusStore(defaults: defaults)
        store.set("deep-focus")
        let saved = try? JSONDecoder().decode([StatusPreset].self, from: defaults.data(forKey: "status.presets") ?? Data())
        XCTAssertEqual(saved?.first { $0.id == StatusPreset.availableID }?.name, "Verfügbar",
                       "Der Vorgabe-Name darf nie übersetzt gespeichert werden")
    }

    func testIssuePlaceholdersAreDisplayedTranslatedButStayGermanAsKeys() {
        XCTAssertEqual(IssueListing.noColumnTitle, "ohne Spalte")
        XCTAssertEqual(IssueListing.displayTitle(IssueListing.noColumnTitle), "no column")
        XCTAssertEqual(IssueListing.displayTitle(IssueListing.noLabelTitle), "no label")
        XCTAssertEqual(IssueListing.displayTitle("In Progress"), "In Progress")
    }

    func testNumbersGetNoThousandsSeparator() {
        XCTAssertEqual(GitHubError.http(8080).message, "HTTP 8080")
        XCTAssertEqual(GitHubError.http(1_234_567).message, "HTTP 1234567")
        XCTAssertEqual(L10n.f("Port %lld: %@", 47615, "busy"), "Port 47615: busy")
        XCTAssertEqual(L10n.f("%lld Dateien", 12_345), "12345 files")
    }

    func testErrorMessagesAndGitText() {
        XCTAssertEqual(GitHubError.ghNotFound.message, "gh not found – set the path in Settings")
        XCTAssertEqual(GitHubError.notLoggedIn("ghe.x.de").message, "gh not signed in: gh auth login --hostname ghe.x.de")
        XCTAssertEqual(GitHubError.missingScope("read:project").message,
                       "Token lacks scope read:project: gh auth refresh -s read:project")
        XCTAssertEqual(GitBranch.unknown("git nicht gefunden").text, "unknown (git nicht gefunden)")
        XCTAssertEqual(GitBranch.read(path: "/x", candidates: ["/nonexistent/git"]).text, "unknown (git not found)")
    }

    func testHookTextAndServerTextsStayEnglishInBothLanguages() throws {
        let payload = #"{"hook_event_name":"PermissionRequest","session_id":"s","cwd":"/a/b","tool_name":"Bash"}"#
        let event = try HookEventMapper.event(source: "codex", payload: Data(payload.utf8))
        XCTAssertEqual(event?.detail, "waiting for approval: Bash")
        XCTAssertEqual(AgentEventError.missingField("x").message, "missing field: x")
    }

    func testDateLocaleFollowsTheAppLanguageNotTheRegion() {
        L10n.localeOverride = nil
        XCTAssertEqual(L10n.language, "en")
        XCTAssertEqual(L10n.locale.language.languageCode?.identifier, "en")
    }
}
