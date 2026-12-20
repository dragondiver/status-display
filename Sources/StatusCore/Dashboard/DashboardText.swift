import Foundation

/// Texte für Liste und Detailspalte des Dashboard-Fensters (status-display#24). Reine Funktionen,
/// damit Formulierungen und Grenzfälle (fehlende Felder) ohne UI testbar sind.
public enum DashboardText {
    /// Leerzustand des Agenten-Abschnitts der Seitenleiste, grau statt Sammel-Eintrag mit 0
    /// (Entscheidung Florian, 28.09.2026, status-display#39).
    public static var noActiveAgents: String { L10n.t("Keine aktiven Agenten") }

    /// Kurzes Alter für die Liste: „12 min“, „3 h“, „2 T“.
    public static func shortAge(from start: Date, now: Date) -> String {
        let minutes = max(0, Int(now.timeIntervalSince(start) / 60))
        if minutes < 60 { return "\(minutes) min" }
        if minutes < 24 * 60 { return "\(minutes / 60) h" }
        return L10n.f("%lld T", minutes / (24 * 60))
    }

    /// Ausgeschriebenes Alter für die Details: „gerade eben“, „vor 5 Minuten“, „vor 1 Stunde“,
    /// „vor 2 Tagen“.
    public static func longAge(from start: Date, now: Date) -> String {
        let minutes = max(0, Int(now.timeIntervalSince(start) / 60))
        if minutes < 1 { return L10n.t("gerade eben") }
        if minutes < 60 { return minutes == 1 ? L10n.t("vor 1 Minute") : L10n.f("vor %lld Minuten", minutes) }
        let hours = minutes / 60
        if hours < 24 { return hours == 1 ? L10n.t("vor 1 Stunde") : L10n.f("vor %lld Stunden", hours) }
        let days = hours / 24
        return days == 1 ? L10n.t("vor 1 Tag") : L10n.f("vor %lld Tagen", days)
    }

    /// „Warum bei dir“.
    public static func reason(_ pr: PullRequest, isMine: Bool) -> String {
        if isMine { return L10n.t("dein PR") }
        if pr.needsMyReview && pr.hasExtraRequestForMe { return L10n.t("ausdrücklich als Reviewer angefragt") }
        if pr.needsMyReview { return L10n.t("als Code-Owner angefragt, noch niemand hat reviewt") }
        return L10n.t("als Code-Owner angefragt, schon von anderen reviewt")
    }

    /// „Autor“: Anzeigename, sonst Login, sonst „unbekannt“, dazu das Alter, falls bekannt.
    public static func author(_ pr: PullRequest, now: Date) -> String {
        let who = pr.authorName ?? pr.authorLogin ?? L10n.t("unbekannt")
        guard let created = pr.createdAt else { return who }
        return "\(who) · \(longAge(from: created, now: now))"
    }

    /// „Reviews“: je Reviewer der letzte Zustand, z. B. „alice hat freigegeben · bob hat Änderungen
    /// angefordert“.
    public static func reviews(_ pr: PullRequest) -> String {
        let relevant = pr.reviews.filter { $0.state != .pending }
        guard !relevant.isEmpty else { return L10n.t("noch keine Reviews") }
        return relevant.map { review in
            switch review.state {
            case .approved: return L10n.f("%@ hat freigegeben", review.login)
            case .changesRequested: return L10n.f("%@ hat Änderungen angefordert", review.login)
            case .commented: return L10n.f("%@ hat kommentiert", review.login)
            case .dismissed: return L10n.f("%@ (Review verworfen)", review.login)
            case .pending: return L10n.f("%@ (Entwurf)", review.login)
            }
        }.joined(separator: " · ")
    }

    /// „CI“: „8 von 8 grün“, „2 rot · 5 grün · 1 offen“, „keine Checks“, oder nur der Gesamtzustand,
    /// wenn die Einzelzählung fehlt. Bei Drafts erscheint nirgends Rot (Entscheidung Florian,
    /// 18.10.2026, status-display#49): dort heißt es „fehlgeschlagen“ statt „rot“, also z. B.
    /// „2 fehlgeschlagen · 5 grün“ bzw. ohne Einzelzählung nur „fehlgeschlagen“.
    public static func checks(_ pr: PullRequest) -> String {
        let failedWord = pr.isDraft ? L10n.t("fehlgeschlagen") : L10n.t("rot")
        guard let c = pr.checks else { return pr.ciFailing ? failedWord : L10n.t("keine Angaben") }
        if c.total == 0 { return L10n.t("keine Checks") }
        if c.failed == 0 && c.other == 0 { return L10n.f("%lld von %lld grün", c.passed, c.total) }
        var parts: [String] = []
        if c.failed > 0 {
            parts.append(pr.isDraft ? L10n.f("%lld fehlgeschlagen", c.failed) : L10n.f("%lld rot", c.failed))
        }
        if c.passed > 0 { parts.append(L10n.f("%lld grün", c.passed)) }
        if c.other > 0 { parts.append(L10n.f("%lld offen", c.other)) }
        return parts.joined(separator: " · ")
    }

    /// Zustand des CI-Symbols im Detailbereich. Rot nie bei Drafts (wie das Etikett `ciFailing`
    /// und die Board-Zahl, status-display#31); ein Draft mit roten Checks bekommt auch kein Grün.
    public enum CISymbol: Equatable { case failed, passed, none }

    public static func ciSymbol(_ pr: PullRequest) -> CISymbol {
        let red = (pr.checks?.failed ?? 0) > 0 || pr.ciFailing
        if red { return pr.isDraft ? .none : .failed }
        if let c = pr.checks, c.total > 0, c.other == 0 { return .passed }
        return .none
    }

    /// „Änderungen“: „5 Dateien · +7 −7“ – fehlende Teile entfallen, ganz ohne Angaben „unbekannt“.
    public static func size(_ pr: PullRequest) -> String {
        var parts: [String] = []
        if let files = pr.changedFiles { parts.append(files == 1 ? L10n.t("1 Datei") : L10n.f("%lld Dateien", files)) }
        if let add = pr.additions, let del = pr.deletions { parts.append("+\(add) −\(del)") }
        return parts.isEmpty ? L10n.t("unbekannt") : parts.joined(separator: " · ")
    }

    /// „Merge“: nur bei bekanntem Zustand ein Text, sonst nil (GitHub rechnet noch).
    public static func merge(_ pr: PullRequest) -> String? {
        switch pr.mergeable {
        case .conflicting: return L10n.t("Merge-Konflikt")
        case .mergeable: return L10n.t("konfliktfrei")
        case .unknown, nil: return nil
        }
    }
}
