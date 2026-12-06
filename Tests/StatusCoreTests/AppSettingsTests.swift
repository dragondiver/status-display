import XCTest
@testable import StatusCore

final class AppSettingsTests: XCTestCase {
    /// Feste Suite pro Test (Name aus Klasse und Methode), vorher und nachher geleert.
    /// `removePersistentDomain` löscht die plist nicht, daher kein UUID-Name:
    /// So bleibt die Zahl der Dateien in ~/Library/Preferences begrenzt (#69).
    private func makeDefaults() -> UserDefaults {
        let suffix = name.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }
        let suite = "status-display-tests.\(suffix)"
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        addTeardownBlock { d.removePersistentDomain(forName: suite) }
        return d
    }

    func testDefaultsAndRoundTrip() {
        let d = makeDefaults()
        XCTAssertEqual(AppSettings.load(from: d, tokenStore: InMemoryJiraTokenStore()), AppSettings())
        var s = AppSettings()
        s.hosts = ["ghe.firma.de"]
        s.brightness = 30
        s.save(to: d, tokenStore: InMemoryJiraTokenStore())
        XCTAssertEqual(AppSettings.load(from: d, tokenStore: InMemoryJiraTokenStore()), s)
    }

    func testNormalizedHost() {
        XCTAssertEqual(AppSettings.normalizedHost("ghe.firma.de"), "ghe.firma.de")
        XCTAssertEqual(AppSettings.normalizedHost(" https://GHE.firma.de/ "), "ghe.firma.de")
        XCTAssertNil(AppSettings.normalizedHost("ghe firma.de"))
        XCTAssertNil(AppSettings.normalizedHost(""))
    }

    func testPinnedAndHiddenRoundTrip() {
        let d = makeDefaults()
        var s = AppSettings()
        s.pinnedRepos = ["github.com/florianhuber/rundfunk"]
        s.hiddenRepos = ["github.com/florianhuber/dotfiles"]
        s.save(to: d, tokenStore: InMemoryJiraTokenStore())
        XCTAssertEqual(AppSettings.load(from: d, tokenStore: InMemoryJiraTokenStore()), s)
    }

    /// Vor Issue #14 gespeicherte Einstellungen kennen `pinnedRepos`/`hiddenRepos` noch nicht:
    /// das Dekodieren darf nicht scheitern, fehlende Schlüssel werden zu leeren Listen.
    func testMissingPinnedAndHiddenKeysDecodeToEmptyDefaults() throws {
        let json = """
        {"hosts":["github.com"],"brightness":60,"port":47615,"ghPath":""}
        """
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.pinnedRepos, [])
        XCTAssertEqual(decoded.hiddenRepos, [])
        XCTAssertEqual(decoded.hosts, ["github.com"])
    }

    /// Ein leeres JSON-Objekt (Extremfall) fällt auf `AppSettings()` in allen Feldern zurück.
    /// `hostDefaults` bleibt dabei leer: für den einzigen Host `github.com` liefert
    /// `RepoSelection.hostDefault` ohnehin „normal“, ein Eintrag wäre nur unnötiger Ballast.
    func testEmptyJSONDecodesToAllDefaults() throws {
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(decoded, AppSettings())
        XCTAssertEqual(decoded.hostDefaults, [:])
    }

    // MARK: Host-Standard (Issue #19)

    func testShownAndHostDefaultsRoundTrip() {
        let d = makeDefaults()
        var s = AppSettings()
        s.hosts = ["github.com", "ghe.firma.de"]
        s.shownRepos = ["ghe.firma.de/florianhuber/rundfunk"]
        s.hostDefaults = ["ghe.firma.de": .hidden]
        s.save(to: d, tokenStore: InMemoryJiraTokenStore())
        XCTAssertEqual(AppSettings.load(from: d, tokenStore: InMemoryJiraTokenStore()), s)
    }

    /// Vor Issue #19 gespeicherte Einstellungen kennen weder `shownRepos` noch `hostDefaults`:
    /// github.com dekodiert weiterhin normal, jeder andere schon eingetragene Host wird beim
    /// Laden rückwirkend als ausgeblendet markiert (Entscheidung Florian, 28.09.2026).
    func testMissingHostDefaultsMigratesExistingNonGitHubHostsToHidden() throws {
        let json = """
        {"hosts":["github.com","ghe.firma.de","git.other.org"],"brightness":60,"port":47615,"ghPath":""}
        """
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.shownRepos, [])
        XCTAssertEqual(decoded.hostDefaults, ["ghe.firma.de": .hidden, "git.other.org": .hidden])
        XCTAssertEqual(RepoSelection.hostDefault(for: "github.com", hostDefaults: decoded.hostDefaults), .normal)
        XCTAssertEqual(RepoSelection.hostDefault(for: "ghe.firma.de", hostDefaults: decoded.hostDefaults), .hidden)
    }

    /// Migration alter Einstellungen mit nur `github.com`: kein Eintrag nötig, github.com bleibt
    /// über den Fallback normal.
    func testMissingHostDefaultsWithOnlyGitHubComStaysEmpty() throws {
        let json = """
        {"hosts":["github.com"],"brightness":60,"port":47615,"ghPath":""}
        """
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.hostDefaults, [:])
    }

    /// Ein neu hinzugefügter Host bekommt sofort den Standard „ausgeblendet“, github.com „normal“.
    func testAddHostSetsDefaultHiddenForNonGitHubHost() {
        var s = AppSettings()
        s.addHost("ghe.firma.de")
        XCTAssertEqual(s.hosts, ["github.com", "ghe.firma.de"])
        XCTAssertEqual(RepoSelection.hostDefault(for: "ghe.firma.de", hostDefaults: s.hostDefaults), .hidden)
        XCTAssertEqual(RepoSelection.hostDefault(for: "github.com", hostDefaults: s.hostDefaults), .normal)
    }

    func testAddHostIsNoOpForAlreadyConfiguredHost() {
        var s = AppSettings()
        s.addHost("github.com")
        XCTAssertEqual(s.hosts, ["github.com"], "github.com ist schon Standard-Host, kein doppelter Eintrag")
    }

    // MARK: Host-Standard umschalten (Issue #19 Nachbesserung)

    /// github.com ist ohne Eintrag normal (Fallback); Umschalten auf ausgeblendet legt den ersten
    /// expliziten Eintrag an und wirkt sich sofort auf die Zustandsauflösung aus.
    func testSetHostDefaultTogglesGitHubComFromFallbackNormalToExplicitHidden() {
        var s = AppSettings()
        XCTAssertEqual(RepoSelection.hostDefault(for: "github.com", hostDefaults: s.hostDefaults), .normal)
        s.setHostDefault(.hidden, for: "github.com")
        XCTAssertEqual(s.hostDefaults["github.com"], .hidden)
        XCTAssertEqual(RepoSelection.hostDefault(for: "github.com", hostDefaults: s.hostDefaults), .hidden)
        XCTAssertEqual(RepoSelection.state(for: "github.com/a/b", host: "github.com", pinned: [], hidden: [],
                                           shown: [], hostDefaults: s.hostDefaults), .hidden)
    }

    /// Umschalten von ausgeblendet auf normal wirkt sich auf die Zustandsauflösung aus und räumt
    /// `shownRepos` für diesen Host auf: die Einträge waren nur unter „ausgeblendet“ nötig, um
    /// einzelne Repos freizuschalten, und sollen nicht unbemerkt liegen bleiben, um bei einem
    /// späteren Zurückschalten wieder genau diese Repos freizuschalten.
    func testSetHostDefaultToNormalRemovesShownEntriesForThatHostOnly() {
        var s = AppSettings()
        s.addHost("ghe.firma.de")
        s.shownRepos = ["ghe.firma.de/a/b", "ghe.firma.de/c/d", "github.com/x/y"]
        s.setHostDefault(.normal, for: "ghe.firma.de")
        XCTAssertEqual(s.hostDefaults["ghe.firma.de"], .normal)
        XCTAssertEqual(s.shownRepos, ["github.com/x/y"], "nur die shown-Einträge des umgeschalteten Hosts verschwinden")
        XCTAssertEqual(RepoSelection.state(for: "ghe.firma.de/a/b", host: "ghe.firma.de", pinned: [], hidden: [],
                                           shown: s.shownRepos, hostDefaults: s.hostDefaults), .normal,
                       "a/b ist jetzt normal, weil der Host-Standard normal ist – nicht mehr wegen shownRepos")
    }

    /// Umschalten auf ausgeblendet fasst `shownRepos` nicht an (sie werden dort erst durch
    /// `RepoSelection.setState` gepflegt).
    func testSetHostDefaultToHiddenLeavesShownReposUntouched() {
        var s = AppSettings()
        s.shownRepos = ["ghe.firma.de/a/b"]
        s.setHostDefault(.hidden, for: "ghe.firma.de")
        XCTAssertEqual(s.shownRepos, ["ghe.firma.de/a/b"])
        XCTAssertEqual(RepoSelection.state(for: "ghe.firma.de/a/b", host: "ghe.firma.de", pinned: [], hidden: [],
                                           shown: s.shownRepos, hostDefaults: s.hostDefaults), .normal,
                       "explizit shown sticht weiterhin den ausgeblendeten Host-Standard")
    }

    // MARK: Board-Fenster (Issue #23)

    func testBoardWindowDefaults() {
        XCTAssertEqual(AppSettings().boardWindowMode, .automatic)
        XCTAssertEqual(AppSettings().boardWindowAlwaysOnTop, false)
    }

    func testBoardWindowSettingsRoundTrip() {
        let d = makeDefaults()
        var s = AppSettings()
        s.boardWindowMode = .always
        s.boardWindowAlwaysOnTop = true
        s.save(to: d, tokenStore: InMemoryJiraTokenStore())
        XCTAssertEqual(AppSettings.load(from: d, tokenStore: InMemoryJiraTokenStore()), s)
    }

    /// Vor Issue #23 gespeicherte Einstellungen kennen `boardWindowMode`/`boardWindowAlwaysOnTop`
    /// noch nicht: das Dekodieren darf nicht scheitern, fehlende Schlüssel fallen auf die Defaults
    /// zurück (automatisch, nicht immer im Vordergrund).
    func testMissingBoardWindowKeysDecodeToDefaults() throws {
        let json = """
        {"hosts":["github.com"],"brightness":60,"port":47615,"ghPath":""}
        """
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.boardWindowMode, .automatic)
        XCTAssertEqual(decoded.boardWindowAlwaysOnTop, false)
    }

    // MARK: Jira-Felder (multi-server)

    func testJiraServersDefaultToEmpty() {
        XCTAssertEqual(AppSettings().jiraServers, [])
        XCTAssertFalse(AppSettings().jiraConfigured)
    }

    func testJiraConfiguredWhenServerPresent() {
        var s = AppSettings()
        s.jiraServers = [JiraServer(domain: "x.atlassian.net", email: "a@b.com", token: "tok")]
        XCTAssertTrue(s.jiraConfigured)
    }

    func testJiraServersRoundTrip() {
        let d = makeDefaults()
        var s = AppSettings()
        s.jiraServers = [
            JiraServer(domain: "a.atlassian.net", email: "a@firma.de", token: "tok1"),
            JiraServer(domain: "b.atlassian.net", email: "b@firma.de", token: "tok2"),
        ]
        let store = InMemoryJiraTokenStore()
        s.save(to: d, tokenStore: store)
        XCTAssertEqual(AppSettings.load(from: d, tokenStore: store).jiraServers, s.jiraServers)
    }

    func testJiraServersDecodeFromOldSettingsWithoutJira() throws {
        let json = """
        {"hosts":["github.com"],"brightness":60,"port":47615,"ghPath":""}
        """
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.jiraServers, [])
        XCTAssertFalse(decoded.jiraConfigured)
    }

    // MARK: Jira-Token im Schlüsselbund (status-display#65)

    private func rawSettings(_ d: UserDefaults) -> String {
        String(decoding: d.data(forKey: "settings") ?? Data(), as: UTF8.self)
    }

    private let oldJSON = """
    {"hosts":["github.com"],"jiraServers":[{"domain":"a.atlassian.net","email":"a@firma.de","token":"geheim"}]}
    """

    func testEncodingHasNoToken() throws {
        var s = AppSettings()
        s.jiraServers = [JiraServer(domain: "a.atlassian.net", email: "a@firma.de", token: "geheim")]
        let json = String(decoding: try JSONEncoder().encode(s), as: UTF8.self)
        XCTAssertFalse(json.contains("geheim"))
        XCTAssertFalse(json.contains("token"))
    }

    func testSaveWritesTokenToStoreNotDefaults() {
        let d = makeDefaults()
        let store = InMemoryJiraTokenStore()
        var s = AppSettings()
        s.jiraServers = [JiraServer(domain: "a.atlassian.net", email: "a@firma.de", token: "geheim")]
        s.save(to: d, tokenStore: store)
        XCTAssertEqual(store.tokens, ["a.atlassian.net": "geheim"])
        XCTAssertFalse(rawSettings(d).contains("geheim"))
    }

    func testOldJSONWithTokenMigratesIntoStore() {
        let d = makeDefaults()
        d.set(Data(oldJSON.utf8), forKey: "settings")
        let store = InMemoryJiraTokenStore()
        let loaded = AppSettings.load(from: d, tokenStore: store)
        XCTAssertEqual(loaded.jiraServers.first?.token, "geheim")
        XCTAssertEqual(store.tokens["a.atlassian.net"], "geheim")
        XCTAssertFalse(rawSettings(d).contains("geheim"))
        // Zweiter Start: Token kommt aus dem Store.
        XCTAssertEqual(AppSettings.load(from: d, tokenStore: store).jiraServers.first?.token, "geheim")
    }

    func testFailedStoreWriteKeepsTokenInDefaults() {
        let d = makeDefaults()
        d.set(Data(oldJSON.utf8), forKey: "settings")
        let store = InMemoryJiraTokenStore()
        store.failWrites = true
        let loaded = AppSettings.load(from: d, tokenStore: store)
        XCTAssertEqual(loaded.jiraServers.first?.token, "geheim")
        XCTAssertTrue(rawSettings(d).contains("geheim"))
        // Später klappt das Schreiben: das nächste Laden migriert.
        store.failWrites = false
        _ = AppSettings.load(from: d, tokenStore: store)
        XCTAssertEqual(store.tokens["a.atlassian.net"], "geheim")
        XCTAssertFalse(rawSettings(d).contains("geheim"))
    }

    func testRemovedServerTokenIsDeleted() {
        let d = makeDefaults()
        let store = InMemoryJiraTokenStore()
        var s = AppSettings()
        s.jiraServers = [
            JiraServer(domain: "a.atlassian.net", email: "a@firma.de", token: "t1"),
            JiraServer(domain: "b.atlassian.net", email: "b@firma.de", token: "t2"),
        ]
        s.save(to: d, tokenStore: store)
        s.jiraServers.removeAll { $0.domain == "a.atlassian.net" }
        s.save(to: d, tokenStore: store)
        XCTAssertEqual(store.tokens, ["b.atlassian.net": "t2"])
    }

    func testUnchangedTokenCausesNoWrite() {
        let d = makeDefaults()
        let store = InMemoryJiraTokenStore()
        var s = AppSettings()
        s.jiraServers = [JiraServer(domain: "a.atlassian.net", email: "a@firma.de", token: "t1")]
        s.save(to: d, tokenStore: store)
        var next = s
        next.brightness = 20
        next.save(to: d, tokenStore: store, previous: s)
        XCTAssertEqual(store.writeCount, 1)
        var changed = next
        changed.jiraServers[0].token = "t2"
        changed.save(to: d, tokenStore: store, previous: next)
        XCTAssertEqual(store.writeCount, 2)
        XCTAssertEqual(store.tokens["a.atlassian.net"], "t2")
    }

    func testUnreadableTokenLoadsEmptyAndIsNotOverwritten() {
        let d = makeDefaults()
        let store = InMemoryJiraTokenStore()
        var s = AppSettings()
        s.jiraServers = [JiraServer(domain: "a.atlassian.net", email: "a@firma.de", token: "t1")]
        s.save(to: d, tokenStore: store)
        store.tokens = [:] // Zugriff verweigert: nicht lesbar
        var loaded = AppSettings.load(from: d, tokenStore: store)
        XCTAssertEqual(loaded.jiraServers.first?.token, "")
        loaded.brightness = 10
        loaded.save(to: d, tokenStore: store, previous: AppSettings.load(from: d, tokenStore: store))
        XCTAssertEqual(store.writeCount, 1)
    }

    func testSaveNeverReadsStore() {
        let d = makeDefaults()
        let store = InMemoryJiraTokenStore()
        var s = AppSettings()
        s.jiraServers = [JiraServer(domain: "a.atlassian.net", email: "a@firma.de", token: "t1")]
        s.save(to: d, tokenStore: store)
        s.save(to: d, tokenStore: store, previous: s)
        var other = s
        other.jiraServers.removeAll()
        other.save(to: d, tokenStore: store, previous: s)
        XCTAssertEqual(store.readCount, 0)
    }

    func testDirectSaveFailureKeepsTokenAndRetries() {
        let d = makeDefaults()
        let store = InMemoryJiraTokenStore()
        store.failWrites = true
        var s = AppSettings()
        s.jiraServers = [JiraServer(domain: "a.atlassian.net", email: "a@firma.de", token: "geheim")]
        s.save(to: d, tokenStore: store, previous: AppSettings())
        XCTAssertTrue(rawSettings(d).contains("geheim"))
        // Unverändert, Store scheitert weiterhin: Token bleibt in den Defaults.
        s.save(to: d, tokenStore: store, previous: s)
        XCTAssertTrue(rawSettings(d).contains("geheim"))
        XCTAssertTrue(store.tokens.isEmpty)
        // Store geht wieder: Token wandert in den Store und verschwindet aus den Defaults.
        store.failWrites = false
        s.save(to: d, tokenStore: store, previous: s)
        XCTAssertEqual(store.tokens["a.atlassian.net"], "geheim")
        XCTAssertFalse(rawSettings(d).contains("geheim"))
    }

    /// Store, der nur für eine Domain scheitert.
    private final class PartlyFailingStore: JiraTokenStore {
        var tokens: [String: String] = [:]
        func token(for domain: String) -> String? { tokens[domain] }
        func setToken(_ token: String, for domain: String) throws {
            if domain == "b.atlassian.net" { throw KeychainJiraTokenStore.KeychainError(status: errSecInteractionNotAllowed) }
            tokens[domain] = token
        }
        func deleteToken(for domain: String) { tokens[domain] = nil }
    }

    func testOnlyFailedServerStaysInDefaults() {
        let d = makeDefaults()
        let store = PartlyFailingStore()
        var s = AppSettings()
        s.jiraServers = [
            JiraServer(domain: "a.atlassian.net", email: "a@firma.de", token: "tokA"),
            JiraServer(domain: "b.atlassian.net", email: "b@firma.de", token: "tokB"),
        ]
        s.save(to: d, tokenStore: store)
        let raw = rawSettings(d)
        XCTAssertFalse(raw.contains("tokA"))
        XCTAssertTrue(raw.contains("tokB"))
        XCTAssertEqual(store.tokens, ["a.atlassian.net": "tokA"])
    }
}
