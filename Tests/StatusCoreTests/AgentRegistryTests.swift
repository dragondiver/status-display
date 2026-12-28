import XCTest
@testable import StatusCore

final class AgentRegistryTests: XCTestCase {
    private let time = ManualTime()
    private lazy var registry = AgentRegistry(time: time)

    private func event(_ state: String, session: String = "s1", project: String? = "telefon-ai") -> AgentEvent {
        AgentEvent(source: "claude-code", session: session, state: state, name: nil, project: project, detail: nil, url: nil)
    }

    func testValidation() {
        XCTAssertThrowsError(try AgentEvent(source: "", session: "a", state: "running").validate()) {
            XCTAssertEqual($0 as? AgentEventError, .missingField("source"))
        }
        XCTAssertThrowsError(try AgentEvent(source: "x", session: "", state: "running").validate()) {
            XCTAssertEqual($0 as? AgentEventError, .missingField("session"))
        }
        XCTAssertThrowsError(try AgentEvent(source: "x", session: "a", state: "busy").validate()) {
            XCTAssertEqual($0 as? AgentEventError, .unknownState("busy"))
        }
        XCTAssertNoThrow(try AgentEvent(source: "x", session: "a", state: "ended").validate())
    }

    func testTooLongSourceOrSessionIsRejected() {
        let long = String(repeating: "x", count: AgentText.idPartLimit + 1)
        XCTAssertThrowsError(try registry.apply(AgentEvent(source: long, session: "a", state: "running"))) {
            XCTAssertEqual($0 as? AgentEventError, .tooLong("source"))
        }
        XCTAssertThrowsError(try registry.apply(AgentEvent(source: "x", session: long, state: "running"))) {
            XCTAssertEqual($0 as? AgentEventError, .tooLong("session"))
        }
        XCTAssertTrue(registry.snapshot().isEmpty)
    }

    func testTooLongMessageNamesFieldAndLimit() {
        XCTAssertEqual(AgentEventError.tooLong("session").message, "field too long: session (max 200 characters)")
    }

    func testLongTextFieldsAreClippedNotRejected() throws {
        let long = String(repeating: "ä", count: 5000)
        try registry.apply(AgentEvent(source: "x", session: "a", state: "waiting", name: long, project: long,
                                      detail: long, url: "https://example.com/" + long, path: "/" + long))
        let a = registry.snapshot()[0]
        XCTAssertEqual(a.name.count, AgentText.nameLimit + 1)
        XCTAssertEqual(a.project?.count, AgentText.nameLimit + 1)
        XCTAssertEqual(a.detail?.count, AgentText.detailLimit + 1)
        XCTAssertNil(a.path)
        XCTAssertNil(a.url)
    }

    func testTooLongURLOrPathKeepsPreviousValueAndLogsWithoutContent() throws {
        var messages: [String] = []
        let registry = AgentRegistry(time: time, log: { messages.append($0) })
        try registry.apply(AgentEvent(source: "x", session: "a", state: "running",
                                      url: "https://example.com/alt", path: "/alt"))
        let secret = String(repeating: "geheim", count: 500)
        try registry.apply(AgentEvent(source: "x", session: "a", state: "waiting",
                                      url: "https://example.com/" + secret, path: "/" + secret))
        let a = registry.snapshot()[0]
        XCTAssertEqual(a.state, .waiting)
        XCTAssertEqual(a.url, URL(string: "https://example.com/alt"))
        XCTAssertEqual(a.path, "/alt")
        XCTAssertEqual(messages.count, 2, "eine Zeile je Feld")
        XCTAssertFalse(messages.contains { $0.contains("geheim") })
    }

    func testURLAndPathAtTheLimitAreTaken() throws {
        var messages: [String] = []
        let registry = AgentRegistry(time: time, log: { messages.append($0) })
        let base = "https://example.com/"
        let url = base + String(repeating: "a", count: AgentText.urlLimit - base.count)
        let path = "/" + String(repeating: "a", count: AgentText.pathLimit - 1)
        try registry.apply(AgentEvent(source: "x", session: "a", state: "running", url: url, path: path))
        XCTAssertEqual(registry.snapshot()[0].url?.absoluteString, url)
        XCTAssertEqual(registry.snapshot()[0].path, path)
        XCTAssertTrue(messages.isEmpty)
    }

    func testRegistryKeepsAtMost200AndDropsOldestLastSeen() throws {
        for i in 0..<AgentRegistry.maxItems {
            try registry.apply(AgentEvent(source: "x", session: "s\(i)", state: "waiting", name: "n\(i)"))
            time.advance(1)
        }
        XCTAssertEqual(registry.snapshot().count, AgentRegistry.maxItems)
        // s0 meldet sich erneut: nicht mehr der älteste, s1 ist es jetzt.
        try registry.apply(AgentEvent(source: "x", session: "s0", state: "waiting", name: "n0"))
        time.advance(1)
        try registry.apply(AgentEvent(source: "x", session: "neu", state: "waiting", name: "neu"))
        let ids = Set(registry.snapshot().map(\.id))
        XCTAssertEqual(ids.count, AgentRegistry.maxItems)
        XCTAssertTrue(ids.contains("x:neu"))
        XCTAssertTrue(ids.contains("x:s0"))
        XCTAssertFalse(ids.contains("x:s1"))
    }

    func testRunningEntryUsesProjectAsName() throws {
        try registry.apply(event("running"))
        let a = registry.snapshot()
        XCTAssertEqual(a.count, 1)
        XCTAssertEqual(a[0].id, "claude-code:s1")
        XCTAssertEqual(a[0].name, "telefon-ai")
        XCTAssertEqual(a[0].state, .running)
    }

    func testSameStateKeepsSinceButRefreshesLastSeen() throws {
        try registry.apply(event("running"))
        let start = time.now
        time.advance(100)
        try registry.apply(event("running"))
        let a = registry.snapshot()[0]
        XCTAssertEqual(a.since, start)
        XCTAssertEqual(a.lastSeen, time.now)
    }

    func testStateChangeResetsSince() throws {
        try registry.apply(event("running"))
        time.advance(100)
        try registry.apply(event("waiting"))
        XCTAssertEqual(registry.snapshot()[0].since, time.now)
    }

    func testEndedRemoves() throws {
        try registry.apply(event("running"))
        try registry.apply(event("ended"))
        XCTAssertTrue(registry.snapshot().isEmpty)
    }

    func testDoneDisappearsAfterTenMinutes() throws {
        try registry.apply(event("done"))
        time.advance(599)
        XCTAssertEqual(registry.snapshot().count, 1)
        time.advance(2)
        XCTAssertTrue(registry.snapshot().isEmpty)
    }

    func testRunningBecomesStaleThenRemoved() throws {
        try registry.apply(event("running"))
        time.advance(1801)
        XCTAssertTrue(registry.snapshot()[0].isStale)
        time.advance(14_400)
        XCTAssertTrue(registry.snapshot().isEmpty)
    }

    func testWaitingAndErrorStayUntilDismissed() throws {
        try registry.apply(event("waiting", session: "a"))
        try registry.apply(event("error", session: "b"))
        time.advance(100_000)
        let a = registry.snapshot()
        XCTAssertEqual(a.count, 2)
        XCTAssertFalse(a.contains { $0.isStale })
        registry.dismiss(id: "claude-code:a")
        XCTAssertEqual(registry.snapshot().map(\.id), ["claude-code:b"])
    }

    func testSortOrderWaitingErrorRunningStaleDone() throws {
        try registry.apply(event("running", session: "stale"))
        time.advance(1801)
        try registry.apply(event("done", session: "done"))
        try registry.apply(event("running", session: "run"))
        try registry.apply(event("error", session: "err"))
        try registry.apply(event("waiting", session: "wait2"))
        time.advance(1)
        try registry.apply(event("waiting", session: "wait1b"))
        XCTAssertEqual(registry.snapshot().map(\.id).map { $0.replacingOccurrences(of: "claude-code:", with: "") },
                       ["wait2", "wait1b", "err", "run", "stale", "done"])
    }

    func testInvalidEventThrowsAndChangesNothing() {
        XCTAssertThrowsError(try registry.apply(event("busy")))
        XCTAssertTrue(registry.snapshot().isEmpty)
    }

    // MARK: Pfad und Prompt (status-display#52)

    private func hook(_ state: String, path: String? = nil, prompt: String? = nil) -> AgentEvent {
        AgentEvent(source: "claude-code", session: "s1", state: state, name: "beispiel", project: "beispiel",
                   path: path, prompt: prompt)
    }

    func testPathAndPromptSurviveLaterEventsWithoutThem() throws {
        try registry.apply(hook("running", path: "/Users/kollegin-a/Development/beispiel",
                                prompt: "Bitte die Tests ergänzen.\nDanach den Build prüfen."))
        try registry.apply(hook("running", path: "/Users/kollegin-a/Development/beispiel"))   // PostToolUse
        try registry.apply(hook("waiting"))                                                   // Notification
        try registry.apply(hook("done"))                                                      // Stop
        let a = registry.snapshot()[0]
        XCTAssertEqual(a.path, "/Users/kollegin-a/Development/beispiel")
        XCTAssertEqual(a.prompt, "Bitte die Tests ergänzen.\nDanach den Build prüfen.")
        XCTAssertEqual(a.state, .done)
    }

    func testNewPathReplacesOldAndKeepsPrompt() throws {
        try registry.apply(hook("running", path: "/Users/kollegin-a/Development/beispiel", prompt: "Worktree anlegen"))
        try registry.apply(hook("running", path: "/private/tmp/beispiel-1"))
        let a = registry.snapshot()[0]
        XCTAssertEqual(a.path, "/private/tmp/beispiel-1")
        XCTAssertEqual(a.prompt, "Worktree anlegen")
    }

    func testNewPromptReplacesOldAndEmptyOneDoesNot() throws {
        try registry.apply(hook("running", prompt: "erster Auftrag"))
        try registry.apply(hook("running", prompt: "zweiter Auftrag"))
        XCTAssertEqual(registry.snapshot()[0].prompt, "zweiter Auftrag")
        try registry.apply(hook("running", path: "", prompt: " \n"))
        XCTAssertEqual(registry.snapshot()[0].prompt, "zweiter Auftrag")
        XCTAssertNil(registry.snapshot()[0].path)
    }

    func testPromptFromEventsEndpointIsShortened() throws {
        // Direkt an /v1/events gemeldet, also nicht schon vom Hook gekürzt.
        try registry.apply(hook("running", prompt: String(repeating: "x", count: 1_000)))
        XCTAssertEqual(registry.snapshot()[0].prompt, String(repeating: "x", count: 300) + "…")
    }

    func testRelativePathIsRejected() {
        XCTAssertThrowsError(try registry.apply(hook("running", path: "Development/beispiel"))) {
            XCTAssertEqual($0 as? AgentEventError, .relativePath("Development/beispiel"))
        }
        XCTAssertTrue(registry.snapshot().isEmpty)
    }

    func testURLAcceptsOnlyHTTPAndHTTPS() throws {
        func url(_ u: String) throws -> URL? {
            try registry.apply(AgentEvent(source: "x", session: u, state: "running", name: nil, project: nil,
                                          detail: nil, url: u))
            return registry.snapshot().first { $0.id == "x:\(u)" }?.url
        }
        XCTAssertNil(try url("file:///Applications/Calculator.app"))
        XCTAssertNil(try url("x-foo://bar"))
        XCTAssertEqual(try url("https://github.com/a/b/pull/1"), URL(string: "https://github.com/a/b/pull/1"))
        XCTAssertEqual(try url("HTTP://example.com"), URL(string: "HTTP://example.com"))
    }
}
