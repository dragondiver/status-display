# status-display

[English version](README.md)

Projektseite (Deutsch und Englisch): <https://dragondiver.github.io/status-display/projekt/>

Beiträge zum Projekt im Blog: <https://fhuber.com/#p-status-display> (Deutsch), <https://fhuber.com/en/#p-status-display> (English).

Menüleisten-App für macOS, die auf dem AJAZZ AKP02 (9,2″, 1920×462) den
eigenen Arbeitsstatus, laufende Agenten und PRs zeigt.

Spec: `docs/superpowers/specs/2026-09-27-status-display-mac-app-design.md`

## Ohne AJAZZ AKP02

Die App läuft auch ohne das Display. Solange kein AKP02 angeschlossen ist, zeigt sie das Board in einem normalen Fenster, dem „Board-Fenster“. Das ist die Voreinstellung („Automatisch“ unter Einstellungen → „Board-Fenster“). Man kann auch „Immer“ oder „Nie“ wählen und das Fenster im Vordergrund halten („Immer im Vordergrund“). Menüleiste und Dashboard brauchen kein AKP02.

## Sprache

Die Oberfläche gibt es auf Deutsch und auf Englisch. Sie folgt der Sprachliste von macOS: macOS nimmt die erste Sprache aus deiner Liste, die die App hat. Die App hat Deutsch und Englisch; steht keine von beiden in der Liste, ist sie englisch. Die Bezeichnungen in dieser Datei sind die deutschen. Kommentare im Code und die Doku sind deutsch. Issues und Pull Requests auf Deutsch oder Englisch sind willkommen.

Die Sprache nur für diese App setzen, ohne den ganzen Mac umzustellen: Systemeinstellungen → Allgemein → Sprache & Region → Programme, StatusDisplay hinzufügen, Sprache wählen und die App neu starten. Die Texte des lokalen Servers und des MCP-Werkzeugs (`/v1/*`, `/mcp`) sind immer englisch.

## Bauen

    swift test
    scripts/build.sh      # → build/StatusDisplay.app

Die App ist ad-hoc signiert. Auf einem anderen Mac einmal per Rechtsklick →
Öffnen starten.

## Einrichten

1. `StatusDisplay.app` nach `/Applications` kopieren, einmal per Rechtsklick → Öffnen starten.
2. Einstellungen → Allgemein: GitHub-Hosts eintragen (`github.com` und/oder GHE-Host).
   Voraussetzung: `gh auth login --hostname <host>`.
3. Einstellungen → Agenten: Blöcke für Claude Code (`~/.claude/settings.json`),
   Codex (`~/.codex/hooks.json`) und MCP-Clients kopieren und einfügen. Codex-Hooks sind
   standardmäßig aktiv; der zusätzliche `~/.codex/config.toml`-Block ist nur nötig, falls eine
   andere Konfiguration sie zuvor abgeschaltet hat.
4. Optional: „Bei Anmeldung starten“.

## Dashboard

Menü → „Dashboard öffnen“: Fenster mit drei Spalten (Seitenleiste, Liste, Details). Die Seitenleiste
hat vier Bereiche: Wartet auf dich, Code-Owner-Reviews, Deine PRs, Schon freigegeben. Darunter
stehen die Repos und im Abschnitt „Agenten“ eine Zeile je Agent. Tastatur: ⌘R aktualisieren,
⌘1–⌘4 Bereiche, Enter/Doppelklick öffnet den PR. Solange Dashboard- oder Board-Fenster offen ist,
zeigt die App ein Dock-Symbol. Designgrundlage: `PRODUCT.md` und
`docs/design/dashboard-prototypen.html` (Entwurf B).

### Issues

Neben jedem Repo stehen zwei Zahlen: offene PRs · offene Issues. Es erscheinen die Repos aus der
Repo-Auswahl ohne die ausgeblendeten, wenn sie offene PRs oder Issues haben; ein angeheftetes Repo
ohne beides fehlt hier (auf dem AKP02 bleibt es stehen). Issues aus Repos fremder Organisationen
liest die App nur, wenn das Repo angeheftet oder eingeblendet ist oder PRs hat. Ein Klick auf ein Repo zeigt
oben den Umschalter `PRs | Issues`.

Auf github.com sind die Issues nach der Spalte im Board „Development“ gruppiert (In Progress, Ready,
Review, Inbox, Backlog). Watching und Ideas stehen zugeklappt in einer Zeile. Eine Zeile zeigt
Nummer und Titel, darunter Autonomy, rechts Priority. Rechts im Detail stehen Spalte, Autonomy,
Priority, Zugewiesene und der verknüpfte PR, dazu die Knöpfe „Auf GitHub öffnen“ und „Im Board öffnen“.
Fehlt einem Issue die Karte oder die Spalte, steht er unter „ohne Spalte“.

Issues mit dem Label `question` sind orange und tragen das Etikett „Frage“. Sie stehen unter
„Wartet auf dich“ und zählen in die orange Review-Zahl, auch auf dem AKP02 und im Board-Fenster.

Ohne Board (andere Hosts als github.com) sind die Issues nach Label gruppiert, Issues ohne Label
unter „ohne Label“. Das Gleiche gilt, wenn dem Token das Recht `read:project` fehlt; dann steht in der
Fußzeile `gh auth refresh -s read:project`. Fehler beim Abruf stehen ebenfalls in der Fußzeile.

Issues und Board kommen im selben Takt wie die PRs (alle 2 Minuten), ⌘R holt beides. Eigene Repos
liest die App mit einer Suche (`user:@me`), weitere Repos (angeheftet, eingeblendet, mit PRs) über
`repo:`-Suchen. Das Board „Development“ ist fest eingetragen (`IssueAPI.boardOwner`, `boardNumber`).

## Schnittstelle

Alle Anfragen gehen an `http://127.0.0.1:47615` mit
`Authorization: Bearer <~/Library/Application Support/status-display/token>`.

| Methode | Pfad | Inhalt |
|---|---|---|
| GET | `/v1/health` | ohne Token |
| POST | `/v1/events` | `{"source","session","state","name","project","detail","url","path","prompt"}`, state ∈ running, waiting, done, error, ended; `path` (absolut) und `prompt` zeigt nur das Dashboard |
| POST | `/v1/status` | `{"preset":"deep-focus","minutes":60}`, minutes optional, gültig ist (0, 1440] |
| POST | `/mcp` | MCP (Streamable HTTP), Tool `report_status` (optional `path`, absolut) |

Port (Einstellungen → Agenten) ist frei wählbar zwischen 1024 und 65535; ein GitHub-Host
wird beim Eintragen normalisiert (Schema `http(s)://` und abschließender `/` entfernt,
kleingeschrieben).

### Grenzen eines Ereignisses

| Feld | Grenze in Zeichen | Ist der Wert länger |
|---|---|---|
| `source`, `session` | 200 | Die App lehnt das Ereignis ab. `/v1/events` antwortet mit 400 `field too long`. MCP meldet einen Fehler. |
| `name`, `project` | 100 | Die App kürzt den Text und hängt `…` an. |
| `detail`, `prompt` | 300 | Die App kürzt den Text und hängt `…` an. |
| `url` | 2048 | Der alte Wert bleibt. Die App schreibt eine Zeile ins Log. |
| `path` | 1024 | Der alte Wert bleibt. Die App schreibt eine Zeile ins Log. |

Die `url` eines Agenten öffnet die App nur mit dem Schema `http` oder `https`. Sie merkt sich höchstens
200 Sitzungen. Kommt eine weitere dazu, entfernt sie die Sitzung mit der ältesten letzten Meldung.

## Kalender

Der Link zum nächsten Termin kommt aus der URL des Kalendereintrags. Die App nimmt ihn nur mit dem
Schema `http`, `https` oder `msteams`. Hat der Eintrag keine URL oder eine URL mit anderem Schema, sucht
die App einen Teams-Link in den Notizen des Eintrags. Aus den Notizen nimmt sie nur Links, die mit
`https://teams.microsoft.com/l/meetup-join/` beginnen.

## Unterbefehle

    StatusDisplay hook claude-code|codex   # von Hooks aufgerufen, liest stdin
    StatusDisplay preview board.png        # Beispielbild rendern
    StatusDisplay preview-window fenster.png 480 110 [--ohne-agenten]  # Board-Fenster in Punktgröße, 2× (auch --no-agents)
    StatusDisplay display-test             # 15 s Farbfelder aufs Panel
    StatusDisplay version

Die Sprache für einen einzelnen Aufruf (etwa die Vorschauen) setzt
`StatusDisplay -AppleLanguages "(en)" preview board.png` (oder `(de)`). Das ändert keine Einstellung.

Die Hooks rufen die Binary nicht direkt auf, sondern den festen Einstieg
`~/Library/Application Support/status-display/hook`. Die App schreibt dieses kleine
Shell-Skript bei jedem Start neu (`exec '<Pfad der Binary>' hook "$@"`), damit ein Umzug
der App die Einträge in `~/.claude`/`~/.codex` nicht bricht. Den Block zum Kopieren zeigen
die Einstellungen im Reiter „Agenten“.

Die App schreibt ihre Prozess-ID (PID) und die Startzeit ihres Prozesses nach
`~/Library/Application Support/status-display/endpoint.json`. Der Hook sendet das Token nur, wenn die
PID zu einem laufenden Prozess deines Benutzers mit dieser Startzeit gehört. Sonst sendet der Hook
nichts und schreibt eine Zeile ins macOS-Log (Subsystem `com.fhuber.status-display`). Fehlt
`endpoint.json` (zum Beispiel nachdem du die App beendet hast) oder steht keine PID darin, sendet der
Hook nichts und schreibt keine Zeile. Eine ältere Version der App schreibt keine Startzeit. Für ihre
Datei reicht ein laufender Prozess mit dieser PID, bis du die neue Version startest.

## Lizenz

MIT, siehe `LICENSE`. Ausgenommen ist `Sources/StatusCore/Display/AKP02Protocol.swift`:
aus [deonspengler/akp02](https://github.com/deonspengler/akp02) portiert und unter
MPL-2.0 (siehe Dateikopf). Die ESP32-Firmware liegt in `legacy-esp32/`.
