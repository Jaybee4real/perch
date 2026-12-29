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

[ "$fail" = "0" ] && { echo "ALL PASS"; exit 0; } || { echo "SOME FAILED"; exit 1; }
