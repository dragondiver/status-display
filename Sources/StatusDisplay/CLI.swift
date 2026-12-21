import AppKit
import CoreGraphics
import Foundation
import StatusCore

enum CLI {
    /// Zeigt 15 s lang vier Farbfelder auf dem Panel. Prüft Gerätezugriff ohne App.
    static func displayTest() -> Int32 {
        let ctx = PanelImage.makeContext(width: 1920, height: 462)
        let colors: [(CGFloat, CGFloat, CGFloat)] = [(0.7, 0.15, 0.24), (0.35, 0.78, 0.47), (0.94, 0.7, 0.24), (0.18, 0.43, 0.71)]
        for (i, c) in colors.enumerated() {
            ctx.setFillColor(CGColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1))
            ctx.fill(CGRect(x: i * 480, y: 0, width: 480, height: 462))
        }
        let jpeg = PanelImage.encode(landscape: ctx.makeImage()!)
        let controller = DisplayController(brightness: 60)
        let transport = AKP02Transport()
        var everConnected = false
        controller.onStateChange = { state in
            if state == .connected { everConnected = true }
            print(state == .connected ? L10n.t("Display verbunden") : L10n.t("Display getrennt"))
        }
        transport.onConnect = { controller.attach($0); controller.show(jpeg: jpeg) }
        transport.onDisconnect = { controller.detach() }
        let openResult = transport.start()
        guard openResult == kIOReturnSuccess else {
            print(L10n.f("HID-Manager konnte nicht geöffnet werden (IOReturn %@)", String(format: "%#x", openResult)))
            return 1
        }
        withExtendedLifetime(transport) {
            RunLoop.main.run(until: Date().addingTimeInterval(15))
        }
        if !everConnected { print(L10n.t("Kein AKP02 gefunden (0300:3017)")) }
        return everConnected ? 0 : 1
    }
}

extension CLI {
    /// Schreibt ein Beispiel-Board als PNG (Querformat) zur Sichtprüfung.
    static func preview(_ path: String?) -> Int32 {
        guard let path else { print(L10n.t("Aufruf: StatusDisplay preview <datei.png>")); return 2 }
        return write(PanelImage.png(BoardRenderer.render(sampleState(now: Date()))), to: path)
    }

    /// Schreibt das Board-Fenster (status-display#38) in `breite`×`höhe` Punkt bei 2× Auflösung als
    /// PNG zur Sichtprüfung – dasselbe Beispiel wie `preview`, auf Wunsch ohne Agenten.
    static func previewWindow(_ arguments: [String]) -> Int32 {
        let withoutAgents = arguments.contains("--ohne-agenten") || arguments.contains("--no-agents")
        let positional = arguments.filter { !$0.hasPrefix("--") }
        guard let path = positional.first else {
            print(L10n.t("Aufruf: StatusDisplay preview-window <datei.png> [breite] [höhe] [--ohne-agenten]"))
            return 2
        }
        let width = positional.count > 1 ? Double(positional[1]) ?? 480 : 480
        let height = positional.count > 2 ? Double(positional[2]) ?? 110 : 110
        var state = sampleState(now: Date())
        if withoutAgents { state.agents = [] }
        let image = BoardWindowRenderer.render(state, size: CGSize(width: width, height: height), scale: 2)
        return write(PanelImage.png(image), to: path)
    }

    private static func write(_ data: Data, to path: String) -> Int32 {
        do {
            try data.write(to: URL(fileURLWithPath: path))
            print(path)
            return 0
        } catch {
            print(L10n.f("Schreiben fehlgeschlagen: %@", "\(error)"))
            return 1
        }
    }

    private static func sampleState(now: Date) -> BoardState {
        let agents = [
            AgentActivity(id: "1", source: "claude-code", name: "rundfunk", state: .waiting,
                          since: now.addingTimeInterval(-65 * 60), lastSeen: now),
            AgentActivity(id: "2", source: "claude-code", name: "telefon-ai", state: .running,
                          since: now.addingTimeInterval(-900), lastSeen: now),
            AgentActivity(id: "3", source: "codex", name: "heim-agent", state: .done,
                          since: now.addingTimeInterval(-60), lastSeen: now),
            AgentActivity(id: "4", source: "codex", name: "sprachkurs", state: .running,
                          since: now.addingTimeInterval(-3 * 3600), lastSeen: now.addingTimeInterval(-65 * 60),
                          isStale: true),
        ]
        let rows = [
            // hasExtraReview: true zeigt die orange Review-Zahl – eine Extra-Anfrage an mich
            // persönlich, die zählt, auch wenn eine Code-Owner-Anfrage im selben Repo schon
            // erledigt wäre (Issue #21, Verfeinerung 28.09.2026).
            PRRow(repoKey: "github.com/florianhuber/telefon-ai", repository: "telefon-ai",
                  toReview: 2, mine: 1, ciFailing: true, hasExtraReview: true),
            PRRow(repoKey: "github.com/florianhuber/rundfunk", repository: "rundfunk",
                  toReview: 1, mine: 0, ciFailing: false),
            PRRow(repoKey: "github.com/florianhuber/heim-agent", repository: "heim-agent",
                  toReview: 0, mine: 0, ciFailing: false),
            PRRow(repoKey: "github.com/florianhuber/mise-en-place", repository: "mise-en-place",
                  toReview: 0, mine: 2, ciFailing: false),
            PRRow(repoKey: "github.com/florianhuber/sprachkurs", repository: "sprachkurs",
                  toReview: 0, mine: 1, ciFailing: false),
            PRRow(repoKey: "github.com/florianhuber/status-display", repository: "status-display",
                  toReview: 0, mine: 1, ciFailing: false),
            PRRow(repoKey: "github.com/florianhuber/claude-konventionen", repository: "claude-konventionen",
                  toReview: 0, mine: 1, ciFailing: false),
        ]
        // Beispiel für die Hinweiszeile „Ausgeblendet · N zu reviewen“ (Issue #19): Review-Requests
        // aus einem ausgeblendeten Repo, z. B. per Host-Standard auf einem GHE-Host. #8 hat eine
        // Extra-Anfrage (hasExtraRequestForMe) – deshalb erscheint die Zahl in der Hinweiszeile
        // orange (Issue #21, Verfeinerung 28.09.2026).
        let hiddenReviews = [
            PullRequest(number: 12, title: "Migration abschließen", repository: "florianhuber/internal-tools",
                        url: URL(string: "https://ghe.firma.de/florianhuber/internal-tools/pull/12")!,
                        ciFailing: false, hasCodeOwnerRequestForMe: true),
            PullRequest(number: 8, title: "Log-Rotation fixen", repository: "florianhuber/internal-tools",
                        url: URL(string: "https://ghe.firma.de/florianhuber/internal-tools/pull/8")!,
                        ciFailing: false, hasExtraRequestForMe: true),
        ]
        return BoardState(statusName: "Deep Focus", statusColor: RGBColor(hex: "#B3263E")!,
                          statusSince: now.addingTimeInterval(-47 * 60), agents: agents,
                          prs: PRZone(rows: rows, ciFailingCount: 1, lastSuccess: now, isStale: false,
                                     hiddenReviews: hiddenReviews),
                          now: now)
    }
}

extension CLI {
    /// Beendet den Prozess sofort, wenn schon eine Instanz mit derselben Bundle-ID läuft – bevor
    /// die App Server, HID-Transport oder Dateien anfasst (status-display#27). Nur der App-Start
    /// (`default`-Zweig in main.swift) ruft das auf; `hook`/`preview`/`preview-window`/`display-test`/`version`
    /// bleiben davon unberührt und laufen weiter parallel zur laufenden App. Eine aus dem
    /// Build-Ordner gestartete Kopie hat dieselbe Bundle-ID und zählt absichtlich als „schon eine
    /// Instanz“.
    static func enforceSingleInstance() {
        guard let bundleID = Bundle.main.bundleIdentifier else { return }
        let ownPid = ProcessInfo.processInfo.processIdentifier
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        guard SingleInstance.shouldQuit(runningPids: running.map(\.processIdentifier), ownPid: ownPid) else { return }
        running.first { $0.processIdentifier != ownPid }?.activate()
        exit(0)
    }
}

extension CLI {
    /// Von Claude Code/Codex als Hook aufgerufen. Schreibt nie auf stdout, endet immer mit 0.
    static func hook(_ source: String?) -> Int32 {
        let payload = FileHandle.standardInput.readDataToEndOfFile()
        guard let event = (try? HookEventMapper.event(source: source ?? "claude-code", payload: payload)) ?? nil else { return 0 }
        let support = AppSupport()
        guard let token = support.readToken(), let endpoint = support.readEndpoint(),
              EndpointLiveness.hookMaySend(endpoint: endpoint) else { return 0 }
        _ = EventSender.send(event, endpoint: endpoint, token: token)
        return 0
    }
}
