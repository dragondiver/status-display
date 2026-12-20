import AppKit
import StatusCore
import SwiftUI

struct MenuContent: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Text(verbatim: "\(model.status.preset.displayName) · \(BoardText.since(model.status.since, now: Date()))")
        if let m = model.nextMeeting {
            let label = "\(BoardText.meetingCountdown(m, now: Date())) · \(m.title)"
            if let url = m.joinURL {
                Button(label) { NSWorkspace.shared.open(url) }
            } else {
                Text(label).foregroundStyle(.secondary)
            }
        }
        StatusMenuItems(model: model)

        Divider()
        Section("Agenten") {
            if model.agents.isEmpty { Text("keine") }
            ForEach(model.agents) { agent in
                Menu(String("\(agent.name) – \(BoardText.agentLabel(agent, now: Date()))")) {
                    if let detail = agent.detail { Text(detail) }
                    Text(verbatim: L10n.f("Quelle: %@", agent.source))
                    if let url = agent.url { Button("Öffnen") { NSWorkspace.shared.open(url) } }
                    Button("Entfernen") { model.dismissAgent(agent.id) }
                }
            }
        }

        Divider()
        Section("PRs") {
            let zone = model.prs.zone(now: Date(), hosts: model.settings.hosts,
                                      pinned: model.settings.pinnedRepos, hidden: model.settings.hiddenRepos,
                                      shown: model.settings.shownRepos, hostDefaults: model.settings.hostDefaults)
            if zone.rows.isEmpty && zone.hiddenReviews.isEmpty { Text("keine") }
            ForEach(zone.rows) { row in
                repoMenu(row)
            }
            if !zone.hiddenReviews.isEmpty {
                hiddenReviewsMenu(zone.hiddenReviews)
            }
            ForEach(model.settings.hosts, id: \.self) { host in
                if let warning = model.prs.snapshots[host]?.warning { Text(verbatim: L10n.f("%@: Hinweis: %@", host, warning)) }
                if let error = model.prs.errors[host] { Text(verbatim: "\(host): \(error.message)") }
            }
            Button("Aktualisieren") { Task { await model.refreshAll() } }
        }

        Divider()
        if let code = model.hidOpenError {
            Text(verbatim: L10n.f("HID-Zugriff fehlgeschlagen (IOReturn %@)", String(format: "0x%08X", UInt32(bitPattern: code))))
        } else {
            Text(verbatim: model.displayState == .connected ? L10n.t("Display verbunden") : L10n.t("Display nicht gefunden"))
        }
        if case .failed(let message) = model.serverState { Text(verbatim: L10n.f("Server: %@", message)) }
        Button("Dashboard öffnen") { model.showDashboard() }
        Button("Board-Fenster anzeigen") { model.showBoardWindow() }
        SettingsOpener()
        Button("Beenden") { NSApp.terminate(nil) }
    }

    @ViewBuilder
    private func repoMenu(_ row: PRRow) -> some View {
        Menu(repoTitle(row)) {
            let pulls = pullRequests(forRepoKey: row.repoKey)
            if pulls.isEmpty && row.approvedReviews.isEmpty { Text(row.questions > 0 ? L10n.t("keine PRs") : L10n.t("keine")) }
            ForEach(pulls) { pr in
                Button(prLabel(pr)) {
                    NSWorkspace.shared.open(pr.url)
                }
            }
            if !row.approvedReviews.isEmpty {
                approvedReviewsMenu(row.approvedReviews)
            }
        }
    }

    private func repoTitle(_ row: PRRow) -> String {
        var title = (row.ciFailing ? "● " : "") + row.repository + " – "
            + L10n.f("%lld zu reviewen · %lld offen", row.toReview, row.mine)
        if row.questions > 0 {
            title += " · " + (row.questions == 1 ? L10n.t("1 Frage") : L10n.f("%lld Fragen", row.questions))
        }
        return title
    }

    /// Zeilenbeschriftung für einen PR im Menü: roter Punkt bei roter CI (nie bei Drafts,
    /// status-display#49), „Extra · “ bei einer
    /// ausdrücklichen Zusatzanfrage an mich (Entscheidung Florian, 28.09.2026, status-display#21),
    /// „Draft · “ bei einem Entwurf, dann `#Nummer Titel`.
    private func prLabel(_ pr: PullRequest) -> String {
        (pr.ciFailing && !pr.isDraft ? "● " : "") + (pr.hasExtraRequestForMe ? L10n.t("Extra") + " · " : "")
            + (pr.isDraft ? L10n.t("Draft") + " · " : "") + "#\(pr.number) \(pr.title)"
    }

    /// Review-Requests, für die `needsMyReview == false` ist (Code-Owner-Anfrage, die schon durch
    /// einen fremden Review erledigt ist): zählen nicht mehr als „zu reviewen“, bleiben aber
    /// sichtbar (Entscheidung Florian, 28.09.2026, status-display#21).
    @ViewBuilder
    private func approvedReviewsMenu(_ reviews: [PullRequest]) -> some View {
        Menu(L10n.f("Schon freigegeben · %lld", reviews.count)) {
            ForEach(reviews) { pr in
                Button(String("#\(pr.number) \(pr.title)")) {
                    NSWorkspace.shared.open(pr.url)
                }
            }
        }
        .foregroundStyle(.secondary)
    }

    /// Unauffällige, aufklappbare Hinweiszeile für Review-Requests in ausgeblendeten Repos
    /// (Entscheidung Florian, 28.09.2026, status-display#19). Eigene offene PRs zählen hier nicht,
    /// `PRAggregator.zone` liefert sie deshalb gar nicht erst in `hiddenReviews`.
    @ViewBuilder
    private func hiddenReviewsMenu(_ reviews: [PullRequest]) -> some View {
        Menu(L10n.f("Ausgeblendet · %lld zu reviewen", reviews.count)) {
            ForEach(reviews) { pr in
                Button((pr.ciFailing && !pr.isDraft ? "● " : "") + (pr.hasExtraRequestForMe ? L10n.t("Extra") + " · " : "")
                       + "\(pr.repository) #\(pr.number) \(pr.title)") {
                    NSWorkspace.shared.open(pr.url)
                }
            }
        }
        .foregroundStyle(.secondary)
    }

    /// Alle eigenen PRs und noch offenen Review-Requests (kein `APPROVED`) für ein Repo
    /// (`host/owner/name`), über alle Hosts, ohne Duplikate (falls dieselbe PR in beiden Suchen
    /// auftaucht). Freigegebene Review-Requests fehlen hier bewusst – die liefert `PRRow.approvedReviews`.
    private func pullRequests(forRepoKey repoKey: String) -> [PullRequest] {
        var seen = Set<String>()
        return model.prs.snapshots.values
            .flatMap { snap in
                (snap.toReview.filter(\.needsMyReview) + snap.mine)
                    .filter { "\(snap.host)/\($0.repository)" == repoKey }
            }
            .filter { seen.insert($0.id).inserted }
    }
}
