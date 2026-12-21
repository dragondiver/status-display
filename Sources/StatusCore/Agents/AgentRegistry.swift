import Foundation

/// Hält den Zustand aller Agenten. Die Zeitregeln stehen hier, nicht beim Agenten.
/// Nur vom Main-Thread benutzen.
public final class AgentRegistry {
    public static let doneTTL: TimeInterval = 600
    public static let staleAfter: TimeInterval = 1800
    public static let removeAfter: TimeInterval = 14_400
    /// Höchstzahl gemerkter Sitzungen (status-display#84); beim 201. fällt die mit dem ältesten
    /// `lastSeen` heraus.
    public static let maxItems = 200

    private let time: TimeSource
    private var items: [String: AgentActivity] = [:]

    public init(time: TimeSource) { self.time = time }

    public func apply(_ event: AgentEvent) throws {
        try event.validate()
        let id = "\(event.source):\(event.session)"
        guard let state = AgentState(rawValue: event.state) else {
            items[id] = nil // "ended"
            return
        }
        let now = time.now
        let isNew = items[id] == nil
        var item = items[id] ?? AgentActivity(id: id, source: event.source, name: event.source,
                                              state: state, since: now, lastSeen: now)
        if item.state != state { item.since = now }
        item.state = state
        item.lastSeen = now
        // Textfelder kürzen statt ablehnen (status-display#84); gilt für Hook und MCP gleichermaßen.
        let project = AgentText.clipped(event.project, limit: AgentText.nameLimit)
        let name = AgentText.clipped(event.name, limit: AgentText.nameLimit)
        item.project = project ?? item.project
        item.name = name ?? project ?? item.project ?? item.name
        item.detail = AgentText.clipped(event.detail, limit: AgentText.detailLimit)
        if let u = event.url { item.url = u.count > AgentText.urlLimit ? nil : Self.webURL(u) }
        // Pfad und Prompt bringen nicht alle Ereignisse mit (`PostToolUse`, `Stop`, …): Fehlt
        // einer, bleibt der alte. Ein neuer Pfad (z. B. Wechsel in einen Worktree) ersetzt ihn.
        if let path = AgentText.clipped(event.path, limit: AgentText.pathLimit), !path.isEmpty { item.path = path }
        item.prompt = AgentText.promptExcerpt(event.prompt) ?? item.prompt
        items[id] = item
        if isNew, items.count > Self.maxItems {
            // Den ältesten (lastSeen) verdrängen; die gerade eingetroffene Sitzung nie.
            if let oldest = items.values.filter({ $0.id != id }).min(by: { $0.lastSeen < $1.lastSeen }) {
                items[oldest.id] = nil
            }
        }
    }

    /// Nur http(s): Das Menü öffnet die URL, `file:` oder eigene Schemata sollen keine Apps starten.
    static func webURL(_ string: String) -> URL? {
        guard let url = URL(string: string), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return nil }
        return url
    }

    public func dismiss(id: String) { items[id] = nil }

    public func snapshot() -> [AgentActivity] {
        let now = time.now
        items = items.filter { _, a in
            switch a.state {
            case .done: return now.timeIntervalSince(a.since) <= Self.doneTTL
            case .running: return now.timeIntervalSince(a.lastSeen) <= Self.removeAfter
            case .waiting, .error: return true
            }
        }
        return items.values
            .map { a -> AgentActivity in
                var a = a
                a.isStale = a.state == .running && now.timeIntervalSince(a.lastSeen) > Self.staleAfter
                return a
            }
            .sorted { l, r in
                let (lr, rr) = (rank(l), rank(r))
                return lr != rr ? lr < rr : l.since < r.since
            }
    }

    private func rank(_ a: AgentActivity) -> Int {
        switch a.state {
        case .waiting: return 0
        case .error: return 1
        case .running: return a.isStale ? 3 : 2
        case .done: return 4
        }
    }
}
