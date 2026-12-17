#!/bin/bash
# The comparison loop (handoff §0.2) for every target state, in one command.
#
#   scripts/check-ui.sh                    build, capture every state, compare each with its target
#   scripts/check-ui.sh overview project   only these states
#   NO_BUILD=1 scripts/check-ui.sh         reuse build/Duo.app
#   WINDOW=1280x800 scripts/check-ui.sh …  at another window size (DB-25)
#
# Writes build/ui/<state>.png (the app) and build/ui/<state>-compare.png (TARGET | BUILD | DIFFERENCE).
set -euo pipefail
export DUO_ISOLATED=1   # every duo2 here reaches only the test instance; refuses, never the user's Duo (F-529)
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
[ -n "${NO_BUILD:-}" ] || scripts/bundle.sh >/dev/null
out="${UI_OUT:-$root/build/ui}"
mkdir -p "$out"
out="$(cd "$out" && pwd)"   # absolute: `open` starts the app in /, so a relative UI_OUT never got its capture
states=("$@")
[ ${#states[@]} -gt 0 ] || states=(overview flow-zoom-1 project flow-zoom-2 flow-zoom-3 flow-zoom-4)
extra=()
[ -z "${WINDOW:-}" ] || extra+=(--window "$WINDOW")
# Background by default (F-227): drawn, never shown. DUO_TEST_FOREGROUND=1 shows each window: Geoff's OK first.
fg=()
if [ "${DUO_TEST_FOREGROUND:-}" = 1 ]; then
  fg=(--env DUO_TEST_FOREGROUND=1)
  echo "⚠ DUO_TEST_FOREGROUND=1: this run shows a Duo window, about 5 s for each of ${#states[@]} state(s) (Geoff's OK first)" >&2
fi
# The chat feed's proof mode (DUO_FEED=proof: cards drawn in pieces, C-85) reaches the app too; `open` passes no environment.
# DUO_APPEARANCE=dark|light|system draws the run in that appearance (DL-224); UI_OUT writes elsewhere than build/ui.
for v in DUO_FEED DUO_FEED_PIECE DUO_APPEARANCE DUO_REDUCE_MOTION DUO_CHAT_SPAN; do
  if [ -n "${!v:-}" ]; then fg+=(--env "$v=${!v}"); fi
done

# Run the app with a watchdog: a launch that never captures (findings F-8) fails instead of hanging.
capture() {
  local s="$1" i
  # Launched through LaunchServices: once the bundle has been opened with `open`, executing its
  # binary directly can leave the app without a window (findings F-19).
  # Isolated (F-529): each state its own short support folder and DUO_ISOLATED=1, never the user's Duo.
  local sup; sup="$(mktemp -d /tmp/duo-ui.XXXXXX)"
  open -g -W -n ${fg[@]+"${fg[@]}"} --env DUO_ISOLATED=1 --env "DUO_SUPPORT_DIR=$sup" --stdout /dev/null --stderr "$out/$s.log" "$root/build/Duo.app" --args --state "$s" --capture "$out/$s.png" ${extra[@]+"${extra[@]}"} &
  local pid=$!
  for ((i = 0; i < 120; i++)); do kill -0 "$pid" 2>/dev/null || break; sleep 0.25; done
  if kill -0 "$pid" 2>/dev/null; then
    kill "$pid"; echo "$s: no capture after 30 s (see build/ui/$s.log)" >&2; return 1
  fi
  wait "$pid" || { echo "$s: capture failed (see build/ui/$s.log)" >&2; return 1; }
  chmod -R u+w "$sup" 2>/dev/null; rm -rf "$sup"
}

for s in "${states[@]}"; do
  rm -f "$out/$s.png"
  capture "$s"
  [ -n "${NO_COMPARE:-}" ] && continue   # check-chat.sh crops and compares its own
  bash docs/design/build-handoff/tools/compare.sh "$s" "$out/$s.png" "$out/$s-compare.png" --content-only >/dev/null
  echo "$s  →  build/ui/$s-compare.png"
done
