# status-display

Projektseite (Deutsch und Englisch): <https://dragondiver.github.io/status-display/projekt/>

Beiträge zum Projekt im Blog: <https://fhuber.com/#p-status-display> (Deutsch), <https://fhuber.com/en/#p-status-display> (English).

Menüleisten-App für macOS, die auf dem AJAZZ AKP02 (9,2″, 1920×462) den
eigenen Arbeitsstatus, laufende Agenten und PRs zeigt.

> **English:** macOS menu bar app that shows your work status, running coding agents
> (Claude Code, Codex, MCP clients) and pull requests on an AJAZZ AKP02 display, or in a
> window if you don't have one. UI and documentation are in German. MIT licensed.

Spec: `docs/superpowers/specs/2026-09-27-status-display-mac-app-design.md`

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

## Unterbefehle

    StatusDisplay hook claude-code|codex   # von Hooks aufgerufen, liest stdin
    StatusDisplay preview board.png        # Beispielbild rendern
    StatusDisplay preview-window fenster.png 480 110 [--ohne-agenten]  # Board-Fenster in Punktgröße, 2×
    StatusDisplay display-test             # 15 s Farbfelder aufs Panel
    StatusDisplay version

Die Hooks rufen die Binary nicht direkt auf, sondern den festen Einstieg
`~/Library/Application Support/status-display/hook`. Die App schreibt dieses kleine
Shell-Skript bei jedem Start neu (`exec '<Pfad der Binary>' hook "$@"`), damit ein Umzug
der App die Einträge in `~/.claude`/`~/.codex` nicht bricht. Den Block zum Kopieren zeigen
die Einstellungen im Reiter „Agenten“.

## Lizenz

MIT, siehe `LICENSE`. Ausgenommen ist `Sources/StatusCore/Display/AKP02Protocol.swift`:
aus [deonspengler/akp02](https://github.com/deonspengler/akp02) portiert und unter
MPL-2.0 (siehe Dateikopf). Die ESP32-Firmware liegt in `legacy-esp32/`.
