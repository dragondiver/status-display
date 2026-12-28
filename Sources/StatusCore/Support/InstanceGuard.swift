import Foundation
import os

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
/// ein anderes Programm kann den Port danach belegen, und macOS kann die PID neu vergeben. Der Hook
/// schickt das Token deshalb nur, wenn die PID einem eigenen laufenden Prozess gehört und, sofern die
/// Datei eine Startzeit hat, dieser Prozess genau dann gestartet ist (status-display#86).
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

    /// Startzeit eines Prozesses in Mikrosekunden seit 1970, so wie der Kernel sie beim Start
    /// festgehalten hat. `nil`, wenn es den Prozess nicht gibt oder er nicht lesbar ist. Pfad,
    /// Symlink, `swift run` oder ein Update der App auf der Platte ändern den Wert nicht.
    public static func startTime(_ pid: Int32) -> Int64? {
        guard pid > 0 else { return nil }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return Int64(info.pbi_start_tvsec) * 1_000_000 + Int64(info.pbi_start_tvusec)
    }

    /// Hooks sollen das Token nie an einen Port schicken, den die App nicht (mehr) belegt. Dafür
    /// räumen App-Ende, Serverfehler und Start (`removeEndpointIfStale`) die Datei auf; nach einem
    /// Absturz bleibt sie trotzdem liegen.
    ///
    /// Der Hook sendet nur, wenn die Datei eine PID hat und der Prozess ein eigener, lebender ist.
    /// Steht eine Startzeit in der Datei, muss sie zum Prozess passen; sonst, oder wenn sie nicht
    /// lesbar ist, bleibt der Hook still und protokolliert das. Ohne Startzeit (Datei einer älteren
    /// Version) zählt wie bisher nur die lebende PID, bis die App neu startet.
    ///
    /// Ohne PID ist die Datei von einer Version vor status-display#27: Es wird nicht gesendet.
    public static func hookMaySend(endpoint: Endpoint?, probe: (Int32) -> ProcessLiveness = probe,
                                   startTime: (Int32) -> Int64? = startTime,
                                   log: (String) -> Void = logSilentHook) -> Bool {
        guard let pid = endpoint?.pid else { return false }
        guard probe(pid) == .alive else {
            log("Hook sendet nicht: PID \(pid) aus endpoint.json ist kein eigener laufender Prozess")
            return false
        }
        guard let expected = endpoint?.startedAt else { return true }
        guard startTime(pid) == expected else {
            log("Hook sendet nicht: PID \(pid) gehört nicht nachweislich zu status-display (Startzeit)")
            return false
        }
        return true
    }

    /// Ins Unified Log, nie auf stdout oder stderr: Beides gehört beim Hook dem Agenten.
    public static func logSilentHook(_ message: String) {
        Logger(subsystem: "com.fhuber.status-display", category: "hook").notice("\(message, privacy: .public)")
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
