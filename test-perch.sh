#!/usr/bin/env bash
# Self-check for perch's name-resolution + suggestion logic.
# Run: bash test-perch.sh
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export PERCH_CONFIG="$TMP/projects.conf"
export PERCH_FAVORITES="$TMP/favorites"
mkdir -p "$TMP/example-mobile" "$TMP/example-web" "$TMP/shop-mobile"
cat > "$PERCH_CONFIG" <<EOF
example-metro|8092|$TMP/example-mobile|yarn start
example-web|3211|$TMP/example-web|npm run dev
shop-metro|8082|$TMP/shop-mobile|yarn start
EOF

# shellcheck source=/dev/null
source "$HERE/perch"
set +e   # perch enables `set -e`; turn it off so failed assertions don't abort

fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 — want '$3', got '$2'"; fail=1; fi; }

check "exact name passes through"      "$(resolve_project example-metro)"                 "example-metro"
check "folder name -> registered name" "$(resolve_project example-mobile)"                "example-metro"
check "unknown resolves to nothing"    "$(resolve_project nope 2>/dev/null || echo NONE)" "NONE"
check "closest fixes a command typo"   "$(closest palce | head -1)"                       "place"
check "closest fixes a project typo"   "$(closest example-wbe | head -1)"                 "example-web"

kind() { if is_permanent "$1" "$2"; then echo permanent; else echo temporary; fi; }
check "a port means a server"          "$(kind preview 4102)"                             "permanent"
check "a registered project is kept"   "$(kind example-web -)"                            "permanent"
check "a server-style name is kept"    "$(kind other-landing-page -)"                     "permanent"
check "an android build is temporary"  "$(kind example-android-build -)"                  "temporary"
check "an admin build is temporary"    "$(kind example-admin-build -)"                    "temporary"
check "an emulator is temporary"       "$(kind emu-Pixel_6 -)"                            "temporary"

HOME="$TMP/home"
launchctl() { :; }
check "login is off by default"        "$(cmd_set login)"                                 "off"
bar_login_on
check "login turns on"                 "$(cmd_set login)"                                 "on"
check "setup stays quiet once it's on" "$(ask_login </dev/null)"                          ""
cmd_set login off >/dev/null
check "login turns off"                "$(cmd_set login)"                                 "off"
check "a script is told, not asked"    "$(ask_login </dev/null | grep -c 'perch set login on')" "1"

SETTINGS="$TMP/settings"
check "the panel stays on the laptop"  "$(cmd_set laptop)"                                "on"
cmd_set laptop off >/dev/null
check "the laptop lock turns off"      "$(cmd_set laptop)"                                "off"

PORT_TEST=47613
python3 -c "
import socket, time
server = socket.socket(); server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
server.bind(('127.0.0.1', $PORT_TEST)); server.listen()
held = server.accept(); time.sleep(60)" & server_pid=$!
python3 -c "
import socket, time
for _ in range(50):
    try: client = socket.create_connection(('127.0.0.1', $PORT_TEST)); break
    except OSError: time.sleep(0.1)
time.sleep(60)" & client_pid=$!
for _ in $(seq 50); do [ "$(lsof -nP -ti tcp:$PORT_TEST | sort -u | wc -l | tr -d ' ')" = "2" ] && break; sleep 0.1; done
alive() { if kill -0 "$1" 2>/dev/null; then echo alive; else echo dead; fi; }
check "only the server counts as listening" "$(listening_pids $PORT_TEST)"                "$server_pid"
free_port $PORT_TEST >/dev/null; wait "$server_pid" 2>/dev/null
check "freeing a port stops the server" "$(alive "$server_pid")"                          "dead"
check "a connected client survives"    "$(alive "$client_pid")"                           "alive"
check "a leftover client isn't 'up'"   "$(is_listening $PORT_TEST && echo up || echo down)" "down"
kill "$client_pid" 2>/dev/null; wait "$client_pid" 2>/dev/null

[ "$fail" = "0" ] && { echo "ALL PASS"; exit 0; } || { echo "SOME FAILED"; exit 1; }
