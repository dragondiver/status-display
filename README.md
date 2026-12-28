# status-display

[Deutsche Fassung](README.de.md)

Project page (German and English): <https://dragondiver.github.io/status-display/projekt/>

Blog posts about the project: <https://fhuber.com/#p-status-display> (German), <https://fhuber.com/en/#p-status-display> (English).

A menu bar app for macOS. It shows your own work status, running agents (Claude Code, Codex, MCP clients) and pull requests on an AJAZZ AKP02 (9.2″, 1920×462).

Spec (German): `docs/superpowers/specs/2026-09-27-status-display-mac-app-design.md`

## If you do not have an AJAZZ AKP02

The app also works without the display. As long as no AKP02 is connected, it shows the board in a normal window, the "Board Window". This is the default setting ("Automatic" under Settings → "Board Window"). You can also choose "Always" or "Never", and keep the window on top of other windows ("Always on top"). The menu bar item and the dashboard window need no AKP02 either.

## Language

The user interface is available in German and English. It follows the language list of macOS: macOS takes the first language in your list that the app has. The app has German and English; if neither is in your list, it is English. The labels in this file are the English ones. The code comments and the docs are German. Issues and pull requests in English or German are welcome.

To set the language for this app only, without changing the language of the whole Mac: System Settings → General → Language & Region → Applications, add StatusDisplay, pick a language, and restart the app. The texts of the local server and the MCP tool (`/v1/*`, `/mcp`) are always English.

## Build

    swift test
    scripts/build.sh      # → build/StatusDisplay.app

The app is signed ad hoc. On another Mac, start it once with a right-click → Open.

## Setup

1. Copy `StatusDisplay.app` to `/Applications` and start it once with a right-click → Open.
2. Settings → "General": enter the GitHub hosts (`github.com` and/or a GHE host).
   Requirement: `gh auth login --hostname <host>`.
3. Settings → "Agents": copy the blocks for Claude Code (`~/.claude/settings.json`),
   Codex (`~/.codex/hooks.json`) and MCP clients and paste them into the config files. Codex hooks are
   on by default. The extra `~/.codex/config.toml` block is only needed if another
   configuration turned them off before.
4. Optional: "Launch at login".

## Dashboard

Menu → "Open Dashboard": a window with three columns (sidebar, list, details). The sidebar
has four areas: "Waiting for you", "Code owner reviews", "Your PRs", "Already approved".
Below them are the repos, and in the section "Agents" one row for each agent. Keyboard: ⌘R refresh,
⌘1–⌘4 areas, Enter or double-click opens the PR. While the dashboard window or the board window is open,
the app shows a Dock icon. Design basis: `PRODUCT.md` and
`docs/design/dashboard-prototypen.html` (design B).

### Issues

Next to each repo are two numbers: open PRs · open issues. The list shows the repos from the
repo selection, without the hidden ones, if they have open PRs or issues. A pinned repo
with neither is missing here (on the AKP02 it stays). The app reads issues from repos of other organisations
only if the repo is pinned or shown, or has PRs. A click on a repo shows the switch `PRs | Issues`
at the top.

On github.com the issues are grouped by the column in the board "Development" (In Progress, Ready,
Review, Inbox, Backlog). Watching and Ideas are collapsed into one row. A row shows
the number and the title, below it Autonomy, and on the right Priority. On the right of the detail view are the column, Autonomy,
Priority, the assignees and the linked PR, and the buttons "Open on GitHub" and "Open in Project Board".
If an issue has no card or no column, it is listed under "no column".

Issues with the label `question` are orange and carry the tag "Question". They are listed under
"Waiting for you" and count in the orange review number, also on the AKP02 and in the board window.

Without a board (hosts other than github.com), the issues are grouped by label, and issues without a label
are listed under "no label". The same applies if the token lacks the `read:project` permission. The
footer then shows `gh auth refresh -s read:project`. Errors while fetching are also shown in the footer.

Issues and board come at the same interval as the PRs (every 2 minutes), and ⌘R fetches both. The app reads your own repos
with one search (`user:@me`), and further repos (pinned, shown, with PRs) with `repo:` searches. The board "Development" is hard-coded (`IssueAPI.boardOwner`, `boardNumber`).

## Interface

All requests go to `http://127.0.0.1:47615` with
`Authorization: Bearer <~/Library/Application Support/status-display/token>`.

| Method | Path | Content |
|---|---|---|
| GET | `/v1/health` | without token |
| POST | `/v1/events` | `{"source","session","state","name","project","detail","url","path","prompt"}`, state ∈ running, waiting, done, error, ended; only the dashboard shows `path` (absolute) and `prompt` |
| POST | `/v1/status` | `{"preset":"deep-focus","minutes":60}`, minutes optional, valid is (0, 1440] |
| POST | `/mcp` | MCP (Streamable HTTP), tool `report_status` (optional `path`, absolute) |

The port (Settings → "Agents") is free to choose between 1024 and 65535. A GitHub host
is normalised when you enter it (the scheme `http(s)://` and a trailing `/` are removed,
lower case).

### Limits of an event

| Field | Limit in characters | If the value is longer |
|---|---|---|
| `source`, `session` | 200 | The app rejects the event. `/v1/events` answers 400 `field too long`. MCP returns an error. |
| `name`, `project` | 100 | The app cuts the text and adds `…`. |
| `detail`, `prompt` | 300 | The app cuts the text and adds `…`. |
| `url` | 2048 | The previous value stays. The app writes a log line. |
| `path` | 1024 | The previous value stays. The app writes a log line. |

The app opens the `url` of an agent only if the scheme is `http` or `https`. It keeps at most 200
sessions. When a new session exceeds this number, the app removes the session with the oldest last event.

## Calendar

The link of the next meeting comes from the URL of the calendar event. The app uses it only if the
scheme is `http`, `https` or `msteams`. If the event has no URL or a URL with a different scheme, the
app looks for a Teams link in the notes of the event. From the notes it takes only links that start with
`https://teams.microsoft.com/l/meetup-join/`.

## Subcommands

    StatusDisplay hook claude-code|codex   # called by hooks, reads stdin
    StatusDisplay preview board.png        # render a sample image
    StatusDisplay preview-window window.png 480 110 [--no-agents]  # board window in point size, 2×
    StatusDisplay display-test             # 15 s of colour fields on the panel
    StatusDisplay version

The language for a single run (for example the previews) can be set with
`StatusDisplay -AppleLanguages "(en)" preview board.png` (or `(de)`). This does not change any setting.

The hooks do not call the binary directly. They call the fixed entry point
`~/Library/Application Support/status-display/hook`. The app rewrites this small
shell script at every start (`exec '<path of the binary>' hook "$@"`), so that moving
the app does not break the entries in `~/.claude`/`~/.codex`. Settings → "Agents" shows the block to copy.

The app writes its process ID (PID) and the start time of its process to
`~/Library/Application Support/status-display/endpoint.json`. The hook sends the token only if the
PID belongs to a running process of your user with this start time. If not, the hook sends nothing and
writes a line to the macOS log (subsystem `com.fhuber.status-display`). If `endpoint.json` is missing
(for example after you quit the app) or has no PID, the hook sends nothing and writes no line. An older
version of the app writes no start time. For its file, a running process with this PID is sufficient
until you start the new version.

## Licence

MIT, see `LICENSE`. The exception is `Sources/StatusCore/Display/AKP02Protocol.swift`:
it is ported from [deonspengler/akp02](https://github.com/deonspengler/akp02) and licensed under
MPL-2.0 (see the file header). The ESP32 firmware is in `legacy-esp32/`.
