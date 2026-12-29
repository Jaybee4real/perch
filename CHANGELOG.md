# Changelog

## 2.13.0

### Changed — only servers keep their tab
- **Metro, backend, dashboard and landing-page servers are permanent**: anything with a port, any registered project, or a server-style name (`*-metro`, `*-api`, `*-web`, `*-landing`, …). Their tab stays and is always placed.
- **Everything else is temporary.** A build or script launched with port `-` writes its output and exit code to `~/.config/perch/logs/<marker>.log`, and its tab closes by itself when it ends, whether it passed or failed. Emulator tabs close once the emulator stops.

### Changed — perch and PerchBar are one product
- **PerchBar is now Perch.** The menu bar app is `/Applications/Perch.app`, carries the same version as the `perch` command, and rebuilds itself when perch is updated. The old PerchBar.app is removed on the first build.
- **`perch set login on|off`** opens Perch in the menu bar at login. The panel has the same switch, and `perch doctor` reports it.
- **`perch setup` and `install.sh` ask about it** at the end. Scripts and other non-interactive runs are never asked.

### Added — the panel stays on the laptop screen
- **Perch's panel opens on the laptop's own screen**, even when you click its icon on an external monitor. On by default; turn it off with `perch set laptop off` or the switch in the panel. If the lid is closed, it opens where you click.
- The panel scrolls when it's taller than the screen.

### Changed — long lists open in their own pane
- **The panel shows 3 running servers.** "View all" slides to the full list with search by name, port or type.
- **Start a project, Terminals, and any list of more than 3 agents or apps** open the same way instead of expanding in place. The Back button at the top left, or Esc, returns.

### Fixed — freeing a port no longer kills what's connected to it
- Restarting or stopping a server force-killed every process with a connection to its port, such as the Android emulator or a browser showing the page. Only the process listening on the port is stopped now, in launch, `stop`, `killall`, `gui stop` and `reap`.
- A server is "up" only when something listens on its port. A client left behind no longer counts.

### Fixed — the menu bar app no longer goes blank after an update
- macOS asks for access to your Documents folder again whenever the app's signature changes, and perch waits until you answer. `perch set sign "<identity>"` signs the app with your own certificate, so it asks once.
- While it waits, the panel says so, and commands no longer pile up behind the question.

### Added — the menu bar watches your internet connection
- **Connection status** in the panel: online, offline, VPN on but no internet, or sign-in needed, with the network type (Wi-Fi, Ethernet, VPN). Any problem also shows in the menu bar.
- **Alerts** when the internet drops and when it returns, with a quiet chime. Each has its own switch. A single missed check doesn't alert, and neither does the first 20 seconds after launch or wake.
- **Public IP, data used** (today and this month) **and a download speed test** on demand. The test downloads 25 MB.

### Fixed — `perch place` silently placed nothing
- 2.12.0 skipped every window yabai hadn't inspected, which is every window on a desktop that hasn't been opened, and reported "no server terminals to place".
- A window on a desktop yabai hasn't seen since it started is now placed too. perch minimizes and restores it once, which doesn't switch desktops or take focus.
- One broken Terminal window no longer hides the titles of all the others.

## 2.12.0

### Changed — terminals live only on the portrait display, 6 per desktop
- **`perch place` puts every Terminal window on the portrait display**, plain shells and untitled windows included. Nothing is left on the laptop or the landscape monitor.
- **At most 6 terminals per desktop** (`PERCH_MAX_PER_DESKTOP`). A terminal whose mapped desktop is missing or full goes to the next portrait desktop with room.
- **perch adds a desktop when every portrait desktop is full.** It clicks Mission Control's "add desktop" button on the portrait display, then places again. `perch place` never adds more than once per run; `perch-place-category nocreate` turns it off.
- **`perch tidy` now arranges too.** It closes the idle tabs, then runs `perch place`. `perch tidy --dry` shows both what would close and where each terminal would go.
- Autoplace uses the same rules on a new terminal and on a display change. Parked windows come back as soon as their monitor reconnects, even if it returned with fewer desktops.

## 2.11.1

### Fixed — launching a server no longer pulls you to its desktop
- **Starting or restarting a server no longer brings Terminal to the front or raises its window.** perch updates the server's tab in place on its own desktop, so you stay on the desktop you were working on. Previously it activated Terminal, and with macOS's "switch to a Space with open windows" on, that carried you to the server's desktop every launch.

## 2.11.0

### Added — `perch services`
- **`perch services`** lists background LaunchAgents next to your dev servers: status (running / idle / not loaded), schedule (interval, calendar, keepalive) and the last line of its log. `start`, `stop`, `restart` and `log <name> [lines]` act on one by short name.
- Agents are discovered from `~/Library/LaunchAgents` by label prefix (`PERCH_SERVICE_PREFIXES`), so a new one shows up without editing perch.

### Added — full-display app pins
- **`perch apps add "App" <d:s> full`** sizes the pinned app to fill its display on every place, without native fullscreen, so it keeps the menu bar and stays switchable. `perch apps list` shows the size.

### Fixed — native-fullscreen apps no longer loop
- Placement now **skips native-fullscreen windows**. Moving one makes macOS report a space change, which re-fired autoplace, which moved it again: a loop that stole focus and the pointer every few seconds.

### Changed — simulators and emulators are opt-in
- **Devices are only arranged when `spaces.conf` has a `devices|<d:s>` line.** Without one, perch leaves every simulator and emulator window exactly where you put it; it used to fall back to the `other` desktop.
- When `devices` is set: iOS simulators take the bottom row first, an emulator's toolbar moves with its emulator, every window sits on the row's bottom edge, a slight overflow overlaps neighbours instead of wrapping, and perch never resizes a device window.

### Changed — `perch autoplace`
- Bare **`perch autoplace` arranges now, then shows status**, instead of only printing status.

## 2.10.0

### Added — `perch tidy`
- **`perch tidy`** closes every Terminal tab sitting at an idle prompt and keeps anything still running. `perch tidy --dry` lists without closing. A tab counts as idle when Terminal reports no process in it, so a live server is never touched; a dead perch tab (server exited, shell back at a prompt) is closed and perch recreates it on next launch.
- Two passes on purpose: **Terminal silently refuses to close a tab whose shell is alive** — it reports success and closes nothing. Pass 1 exits the idle shells, pass 2 closes the windows left with nothing running.

## 2.9.0

### Fixed — autoplace ignored titles, and `*-api` servers were never placed
- **`perch autoplace` now groups by category instead of spreading.** It ran `perch place empty` (a balanced spread that ignores titles) while `perch autoplace status` claimed it grouped terminals by type. It now runs `perch place`.
- **A tab titled `<marker> - port:N` is treated as a server**, registered or not, so unregistered dev servers land on their category's desktop instead of being skipped.
- **`marker_of()` strips the ` - port:N` suffix before matching.** The server test anchors `-api$` to end-of-string, so `"jakstoc-api - port:8003"` never matched and every `*-api` server was silently skipped — `*backend*` only worked because it matches anywhere in the string.

### Added — `perch-cd-idle`
- Each autoplace pass cd's any Terminal tab **sitting at an idle prompt** to its registered project folder. Busy tabs are never touched, so a running server is never typed into, and a tab already in the right folder is left alone — repeat passes are silent.

### Added — backend logs
- **Backends now tee to `~/.config/perch/logs/<marker>.log`**, like Metro already did. A backend that dies leaves its tab at a prompt with the crash reason scrolled away; now there is a record. Logs over 20 MB are trimmed to their last 2000 lines at launch.

### Packaging
- `install.sh` symlinks `perch-place-category`, `perch-place-empty`, `perch-autoplace` and `perch-cd-idle` alongside `perch`. They were never tracked, so a fresh install got a `perch place` that silently did nothing.

## 2.8.0

### Added — perch Android emulators
- **`perch emu <avd>`**: start an AVD in its own perch tab (`emu-<avd>`), always with a pinned DNS server (`-dns-server 8.8.8.8,1.1.1.1`, override with `PERCH_EMU_DNS`). The emulator otherwise freezes the Mac's DNS servers at boot; after a VPN or Wi-Fi change every name lookup inside it fails and every app shows "Network Error". Pinning DNS makes that impossible.
- **`perch emu list`**: every AVD with running/stopped, its serial, whether it's **perched** or an **ORPHAN** (running outside a perch tab), and which DNS it uses.
- **`perch emu adopt [avd]`**: gracefully stop an orphan emulator (Quick Boot state kept) and relaunch it in its perch tab with pinned DNS. `perch reap` now does this for emulators too — it adopts them instead of killing them.
- **`perch emu stop <avd>`**: graceful stop that keeps Quick Boot state.

## 2.7.0

### Added — herd your coding agents (tmux-backed)
- **`perch agent <name> [dir] [command]`**: launch a coding agent (Claude Code, Codex, Cursor, opencode, aider, …) as a window in one persistent tmux session. It survives closing Terminal — reattach any time. Omit the command and perch runs the first agent CLI it finds installed. Reusing a name focuses the existing agent instead of double-starting it.
- **`perch agents`**: list every agent with a live status — **● working** (recent output), **● blocked** (a question/permission prompt is waiting on you), or **● idle** — so you never hunt for the stuck one. `--plain` for scripts, `--count` for the `▶ ⏸ ⚠` tallies.
- **`perch cockpit`**: attach the whole herd as tabs in ONE terminal, with a themed status bar (perch badge, live working/idle/blocked counts, the current agent tab highlighted). Mouse-clickable tabs; switch with the tmux keys.
- **`perch agent stop|restart <name>`**, **`perch agents stop [name] | killall`**, **`perch agents detect`** (list the agent CLIs installed on this machine).
- **Menu bar (PerchBar)**: a new **Agents** section shows each agent with its status dot, a **blocked** badge, per-agent restart/stop, and an **Open cockpit** row. When any agent is blocked, the menu bar itself shows a **⚠N** so you notice from anywhere.
- Requires `tmux` (`brew install tmux`).

### Changed
- The park toggle in the menu bar now reads **"Park windows when a monitor unplugs"** (it always covered pinned apps too, not just terminals), with a clearer subtext and a **"See how windows are organized"** link that opens the dashboard. Matching wording fixed in `perch park`/`unpark` help.

### Added — per-window park exemption (apps AND terminals)
- **`perch apps park "<name>" on|off`**: exempt a single window from parking — works for a pinned app *or* a perch terminal (by its marker). With it **off**, that window stays put when a monitor disconnects instead of being minimized with everything else. State persists in `~/.config/perch/park-exclude` and is respected by both manual and automatic park; it shows in `perch apps list` and in `perch list --plain` (a 5th `on/off` column).
- **Menu bar (PerchBar)**: a redesigned **"Keep in place"** area under the park toggle — pinned apps render as cards with their real app icons, and a **Terminals** disclosure expands to let you de-pin any open terminal. Flip one off and the card turns amber with a 📌, reading "stays in place on disconnect."

## 2.6.0

### Added
- **Park on monitor disconnect**: `perch park` minimizes every terminal that is mapped to an external display but got dumped onto the main (laptop) display when that monitor disconnected, so the laptop screen stays clean. `perch unpark` restores them and re-places them. Autoplace now wires a `display_removed` yabai signal to `park`, and its `display_added` handler unparks before placing — so disconnect/reconnect is fully automatic. Uses the window's real display (not display indices), so it stays correct when yabai renumbers displays after a middle monitor drops.
- **Menu bar (toolbar) app**: `perch bar` builds and launches PerchBar, a native zero-dependency NSStatusItem app (🪶 with a running-server count). Compact top level: **Running servers ▸** (each server has Restart / Open in browser / Stop), **Start a project ▸** (all projects grouped by type), a **Park terminals when a monitor unplugs** checkmark toggle, **Open web dashboard**, plus Place all / Launch favorites / Stop all. `perch bar on/off` adds/removes it from login; `perch bar build` rebuilds from `perch-bar.swift`.
- **`perch set park on|off`**: turn the automatic park-on-monitor-unplug behavior off/on (default on). Manual `perch park` always works; only the signal-driven park respects it. `perch set <key>` with no value prints the current value.
- **Pin other apps to a display, not just terminals**: `perch apps add "Google Chrome" 2:1` maps any app to a `display:space`; `perch place` then sends that app's windows there too, and park/unpark cover them on monitor disconnect/reconnect. `perch apps list|remove` to manage the map (`~/.config/perch/apps.conf`).
- **Menu bar net speed (NetSpeed-style)**: the menu bar item now shows live ↓/↑ throughput next to the 🪶 and running-server count, sampled from the active interfaces every 1.5s.
- **App icon**: PerchBar now ships a generated icon (bird on a teal squircle) built from `perch-icon.swift` at `perch bar build` time.
- **Faster menu**: `perch list --plain` went from ~2.3s to ~0.02s (one `netstat` for all ports instead of one `lsof` per project; fork-free `categorize`), and the menu bar app caches state + refreshes in the background so the panel opens instantly.
- **`perch list --plain`**: tab-separated `name port status category` for scripts and the menu bar app.

## 2.5.4

### Added
- **Metro appends client logs**: Metro servers now tee their output — which includes the React Native app's client `console.log` — to a per-marker logfile at `~/.config/perch/logs/<marker>.log` (append, so it survives restarts). Uses a plain pipe so Metro keeps its interactive TTY (r/reload, d/devmenu still work). Only applies to metro-category servers; everything else launches unchanged.

## 2.5.3

### Added
- **Port in the tab title**: each tab is now titled `<name> - port:<port>`, so you can see which server *and* which port at a glance (port-less projects keep just the name). Tab reuse and `killall --close` matching handle both the old (`<name>`) and new (`<name> - port:<port>`) forms.
- **Restart refreshes the title**: relaunching into an existing tab now updates its title too (previously only freshly-created tabs got it).

## 2.5.2

Health checks, tab completion, URLs/QR, and dependency-aware clusters.

### Added
- **Launch shows URLs**: the confirmation line now prints the network (LAN) + localhost URLs of the started server (⌘-clickable), instead of echoing just the command.
- **Health checks**: `perch <project> --wait` launches, then blocks until the port is actually listening (or 40s). `perch list` / `perch fav list` already mark up / down / stale by port.
- **Dependency-aware clusters**: `perch <prefix>` starts the backend tier first, waits until it's healthy, THEN starts the dependents (web/admin) — no more racing a not-ready API.
- **`perch open [project]`**: open the project's localhost URL in your browser (no arg = the current terminal's project).
- **`perch url [project]`**: print the network + localhost URLs, plus a scannable QR of the network URL (needs `qrencode`) to open the dev server on your phone.
- **`perch completion [zsh|bash]`**: shell tab-completion for command + project names.

## 2.5.1

### Added
- **`perch start` / `perch restart` / `perch run` with no argument** re-run the current terminal's own server. Resolves the project from the tab's perch title (matched by tty), else the registered project matching the working directory. Ctrl+C a server, type `perch restart`, and it relaunches in place — no name needed.

## 2.5.0

Terminal-clearing command and a richer favorites listing.

### Added
- **`perch clear`** (alias `perch cls`): clear the text + scrollback of *every* Terminal tab, like Cmd+K, without stopping anything. Writes the clear escape straight to each tab's tty, so it works even in tabs running a live server (a plain `clear` can't while a process holds the shell).
- **`perch fav list` is now a table**: PROJECT, PORT, STATUS (`up` / `.` / `stale`), TYPE (category), and COMMAND, with a footer showing how many are up. Favorites stored by folder name resolve to their project; ones that no longer resolve show as `stale`.

## 2.4.0

Folder-name resolution, `start`/`restart`, "did you mean" suggestions, and automatic terminal placement.

### Added
- **`perch start <project>` / `perch restart <project>`**: explicit verbs for the launch-in-its-tab behavior, alongside the bare `perch <project>`. All three resolve a project name, a product cluster prefix, or a folder name.
- **Folder-name resolution**: when a token isn't an exact project name or cluster, perch matches it against project directory basenames — so `perch example-mobile` finds the repo registered as `example-metro` living in `.../example-mobile`. Applies to favorites too, so a project favorited by its folder name still launches, places, and stops.
- **"Did you mean" suggestions**: an unknown project, cluster, or command now guesses the closest match (by edit distance across commands + project names) *before* the fallback hints. Mistyped `fav` subcommands get the same treatment.
- **`perch autoplace [on|off|status|now]`**: keep terminals arranged automatically — every new Terminal window or display change re-groups them by type (debounced), persisted to `~/.yabairc` so it survives a yabai restart.
- **`perch place empty`**: spread all open terminals evenly across every free desktop (empty or terminals-only, never a working desktop), ignoring categories — rescues terminals stranded among your other apps.
- **`perch place [category]`**: the default `perch place` now groups *all* open server terminals by type onto their mapped desktops, including unregistered strays.

## 2.3.0

Product clusters, prefix launch, port resolution, nested help, and dashboard project-add.

### Added
- **`perch port [name]`**: print the assigned port for a project — by name, or resolved from the current directory. Meant for a project's own start script, so `yarn dev` binds the perch port when perch is installed and the framework default otherwise: `next dev -p $(perch port 2>/dev/null || echo 3000)`.
- **Product clusters**: `perch groups` lists projects auto-grouped by product (the name up to the first `-`), with ports and live status. Each multi-project cluster shows how to start it all at once.
- **Prefix launch**: `perch <prefix>` — e.g. `perch example` (or quoted `perch 'example*'`) — starts every matching project, backend first.
- **Nested help**: `help` / `-h` / `--help` now works at every level — `perch fav add help`, `perch place help`, `perch help fav`.
- **Dashboard — Add project**: the web dashboard gained an *Add project* button that opens a native folder picker (the real absolute path, since the server is local), auto-fills the name, and registers the project.

## 2.2.1

- The project registry is now kept out of the repo entirely. `projects.conf` is
  gitignored; the repo ships `projects.conf.example` and the installer seeds from
  it. Your project names and paths live only in `~/.config/perch`, never in git.

## 2.2.0

Favorites, multi-monitor placement, a web dashboard, and portability.

### Added
- **Favorites**: `perch fav` (grouped multi-select picker), `perch fav go` (launch the set in category order), and `perch fav set|add|list|clear`.
- **`perch killall`**: stop every running registered server by port; `--close` also closes the tabs (killing each window's tty group first so Terminal does not prompt); `fav` scopes to favorites; `perch stop all` is an alias.
- **Window position memory**: each server's window rectangle (and monitor) is remembered and restored when a fresh window opens; a reused tab is left alone. Inspect with `perch bounds`.
- **Desktop placement + tiling (optional, via yabai)**: send each server to a desktop by category and tile the windows full width, stacked. `perch place [fav] [notile]`. The map lives in `~/.config/perch/spaces.conf` as `display:desktop`, resolved to a live space index at placement time so it survives macOS renumbering spaces when fullscreen apps come and go.
- **`perch setup`**: auto-detect the machine's monitors and write a sensible desktop map. Adapts to 1, 2, 3, or 4+ desktops. A missing map auto-seeds on first `place`.
- **`perch doctor`**: check osascript, python3, yabai (and whether it is responding), settings, registry, and map, with a copy-paste fix under anything that needs one.
- **`perch set`**: persistent settings for `placement` and `tile` (both default on).
- **`perch gui`**: a local web dashboard on `127.0.0.1:7620` (Python standard library, no dependencies). A Servers view (live status, one-click start/stop, favorite toggle) and a Layout view: a to-scale map of your monitors and desktops where you drag terminals between desktops and save.

### Notes
- Everything new is opt-in and degrades gracefully. Without yabai, placement is skipped and the rest works. Without python3, only the dashboard and `perch setup` are unavailable.
- Still macOS only.

## 2.0.0

- Built-in project registry (`~/.config/perch/projects.conf`); launch by name, `perch list`, `perch add`, `perch remove`, `perch stop`.
