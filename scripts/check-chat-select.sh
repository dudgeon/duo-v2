#!/bin/bash
# One selection across a chat's blocks and turns (F-768): a mouse drag, made of real NSEvents sent to the text views,
# from one block to another in the chat fixtures; each run prints what Copy would put on the pasteboard (the pasteboard is
# left alone) and captures the selection, in the background (never shown, F-227). The window isn't key in a background
# run, so the selection draws in the unemphasized grey.
#
#   scripts/check-chat-select.sh             build, then every drag; exits 1 if a copy isn't what's expected
#   NO_BUILD=1 scripts/check-chat-select.sh  reuse build/Duo.app
#
# Writes build/ui/select-<name>.png and .log.
set -euo pipefail
export DUO_ISOLATED=1
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
[ -n "${NO_BUILD:-}" ] || scripts/bundle.sh >/dev/null
out="$root/build/ui"
mkdir -p "$out"
fail=0

drag() {   # drag <name> <state> <then> <expected copy, as Python's repr>
  local name="$1" state="$2" then="$3" want="$4" sup i
  sup="$(mktemp -d /tmp/duo-ui.XXXXXX)"
  rm -f "$out/select-$name.png"
  open -g -W -n --env DUO_ISOLATED=1 --env "DUO_SUPPORT_DIR=$sup" --stdout /dev/null --stderr "$out/select-$name.log" "$root/build/Duo.app" \
    --args --state "$state" --then "wait:1,chat-screen:idle,$then,wait:1" --capture "$out/select-$name.png" &
  local pid=$!
  for ((i = 0; i < 120; i++)); do kill -0 "$pid" 2>/dev/null || break; sleep 0.25; done
  if kill -0 "$pid" 2>/dev/null; then kill "$pid"; echo "$name: no capture after 30 s" >&2; fail=1; return; fi
  wait "$pid" || { echo "$name: capture failed (see build/ui/select-$name.log)" >&2; fail=1; return; }
  chmod -R u+w "$sup" 2>/dev/null; rm -rf "$sup"
  local got; got="$(grep '^chat-drag: copied=' "$out/select-$name.log" | tail -1 | sed 's/^chat-drag: copied=//')"
  grep '^chat-drag: space' "$out/select-$name.log" | tail -1
  if python3 -c 'import sys, json; sys.exit(0 if json.loads(sys.argv[1]) == eval(sys.argv[2]) else 1)' "$got" "$want"; then
    echo "$name: ok → build/ui/select-$name.png"
  else
    echo "$name: FAIL"; echo "  got:  $got"; echo "  want: $want"; fail=1
  fi
}

# Across your message and Claude's reply: a paragraph, a heading, a table, a numbered list and into a code block.
drag turns chat-text "chat-drag:two refund|USD" \
  "'two refund flows in a table, with a short recommendation.\n\nRefund flows compared\n\nBoth flows are in docs/refunds/flows.md:42. The main difference is who confirms the refund.\n\n| Flow | Confirms | Median time |\n| --- | --- | --- |\n| Self-serve | Buyer | 2 min |\n| Assisted | Support agent | 3.4 h |\n\n1. Keep self-serve as the default.\n2. Route orders over \$500 to assisted.\n\n\`\`\`\nrefund.threshold = 500   // USD\n\`\`\`'"
# Within one paragraph: as it is.
drag inside chat-text "chat-drag:main difference|who confirms" "'main difference is who confirms'"
# A list's items, then a shift-click that extends into the paragraph after the code.
drag list chat-text "chat-drag:Keep self|assisted.|shift:Stripe refunds" \
  "'1. Keep self-serve as the default.\n2. Route orders over \$500 to assisted.\n\n\`\`\`\nrefund.threshold = 500   // USD\nrefund.route     = \"assisted\"\n\`\`\`\n\nSee the Stripe refunds'"
exit $fail
