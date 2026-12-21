import Foundation

/// Reine Entscheidungsfunktion für status-display#27: darf diese Instanz `endpoint.json`
/// entfernen? Nur wenn der Inhalt nachweislich von ihr selbst stammt (gleiche PID). Eine Datei
/// ohne PID (von einer Version vor #27 geschrieben) oder mit einer fremden PID gehört nicht
/// beweisbar dieser Instanz und bleibt unangetastet – sonst kann eine zweite, z. B. wegen
/// belegtem Port gescheiterte Instanz die Datei der erfolgreich laufenden löschen.
public enum EndpointOwnership {
    public static func mayRemove(endpoint: Endpoint?, ownPid: Int32) -> Bool {
        guard let pid = endpoint?.pid else { return false }
        return pid == ownPid
    }
}

/// Ergebnis von `kill(pid, 0)`: lebt der Prozess, gibt es ihn nicht mehr, oder gehört er einem
/// anderen Benutzer (EPERM)?
public enum ProcessLiveness: Equatable {
    case alive, dead, foreign
}

/// Reine Entscheidungen für status-display#83: `endpoint.json` überlebt einen Absturz der App, und
/// ein anderes Programm kann den Port danach belegen. Der Hook schickt das Token deshalb nur an
/// eine Datei, deren PID nachweislich in einem eigenen laufenden Prozess steckt.
public enum EndpointLiveness {
    /// Übersetzt Rückgabewert und `errno` von `kill(pid, 0)`. Alles außer Erfolg und ESRCH
    /// (EPERM und Unbekanntes) gilt als fremd, nie als „läuft“.
    public static func liveness(killResult: Int32, errnoValue: Int32) -> ProcessLiveness {
        if killResult == 0 { return .alive }
        return errnoValue == ESRCH ? .dead : .foreign
    }

    /// Echte Abfrage. PID ≤ 0 würde bei `kill` eine Prozessgruppe meinen und ist nie gültig.
    public static func probe(_ pid: Int32) -> ProcessLiveness {
        guard pid > 0 else { return .dead }
        let result = kill(pid, 0)
        return liveness(killResult: result, errnoValue: errno)
    }

    /// Der Hook sendet nur, wenn die Datei eine PID hat und der Prozess eigener, lebender ist.
    public static func hookMaySend(endpoint: Endpoint?, probe: (Int32) -> ProcessLiveness = probe) -> Bool {
        guard let pid = endpoint?.pid else { return false }
        return probe(pid) == .alive
    }

    /// Beim Start löschbar ist nur eine Datei, deren PID nachweislich tot ist. Ohne PID oder mit
    /// lebender (auch fremder) PID bleibt sie (Regel aus #27).
    public static func mayRemoveStale(endpoint: Endpoint?, probe: (Int32) -> ProcessLiveness = probe) -> Bool {
        guard let pid = endpoint?.pid else { return false }
        return probe(pid) == .dead
    }
}

/// Reine Entscheidungsfunktion für status-display#27: soll sich diese Instanz beenden, weil unter
/// derselben Bundle-ID schon eine andere läuft? `runningPids` sind alle PIDs, die
/// `NSRunningApplication.runningApplications(withBundleIdentifier:)` für die eigene Bundle-ID
/// meldet (das kann die eigene PID mit einschließen, je nach Aufrufzeitpunkt) – `ownPid` wird
/// herausgefiltert. Eine aus dem Build-Ordner gestartete Kopie hat dieselbe Bundle-ID und zählt
/// absichtlich als „schon eine Instanz“.
public enum SingleInstance {
    public static func shouldQuit(runningPids: [Int32], ownPid: Int32) -> Bool {
        runningPids.contains { $0 != ownPid }
    }
}
