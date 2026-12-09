#!/bin/zsh
# F-765's proof in a real Duo: an isolated dev instance, in the background, whose Home session runs a real `claude`
# TUI against the chat-mode spike's mock API (no login, no tokens). From chat it runs a permission card, a two-question
# AskUserQuestion through its review page, /model's and /effort's cards, and /btw, logging `chat-state` after each.
#   scripts/check-chat-cli-live.sh <out>     APP=<Duo.app> (default build/Duo.app)  CLAUDE=<path> (default: on PATH)
# Isolated (CLAUDE.md): its own support folder and Claude config under /tmp, quit by SIGTERM to its pid.
set -u
export DUO_ISOLATED=1
root=${0:A:h:h}
out=${1:A}
app=${APP:-$root/build/Duo.app}
real=${CLAUDE:-$(command -v claude)}
mkdir -p $out
fx=$(mktemp -d /tmp/ccl.XXXXXX)   # a fresh folder each run: nothing to clear first
$root/Spikes/chat-mode/scratch.sh $fx >/dev/null
print -- '---\ngoal: "cli proof"\n---\n\n# Home\n' > $fx/ws/HOME.md
print -- '{"permissions":{"defaultMode":"default"}}' > $fx/cfg/settings.json
mkdir -p $fx/sup/Duo
print -- "{\"claudePath\":\"$real\",\"home\":\"$fx/ws\"}" > $fx/sup/Duo/state.json
port=$((8900 + RANDOM % 90))
(cd $root/Spikes/chat-mode && MOCK_PORT=$port MOCK_CWD=$fx/ws MOCK_LOG=$out/mock.log node mock.mjs) >/dev/null 2>&1 &
mock=$!
sleep 0.5
png=$out/end.png
then="wait:3,home,wait:2,new,wait:8,chat:on,wait:3,chat-state"
then+=",chat-send:SCENARIO:bash,wait:6,chat-state,chat-answer:1,wait:5,chat-state"
then+=",chat-send:SCENARIO:askmulti,wait:6,chat-state,chat-ask:toggle=macOS,wait:2,chat-ask:next,wait:2,chat-ask:pick=This week,wait:3,chat-state,chat-ask:submit,wait:5,chat-state"
then+=",chat-send:/model,wait:4,chat-state,key:esc,wait:3,chat-state"
then+=",chat-send:/effort,wait:4,chat-state,key:esc,wait:3,chat-state"
then+=",chat-send:/btw what is two plus two,wait:6,chat-state"
then+=",chat-send:SCENARIO:err,wait:5,chat-working"
env -u DUO_SUPPORT_DIR -u DUO_SOCKET -u DUO_TOKEN -u DUO_SIGNAL DUO_SUPPORT_DIR=$fx/sup CLAUDE_CONFIG_DIR=$fx/cfg DUO_AUTOCONFIRM=1 \
  ANTHROPIC_BASE_URL=http://127.0.0.1:$port ANTHROPIC_API_KEY=sk-ant-mock-key-0000000000000000000 DISABLE_AUTOUPDATER=1 \
  ANTHROPIC_MODEL=claude-haiku-5-5 \
  $app/Contents/MacOS/Duo --workspace $fx/ws --capture-window $png --then "$then" 2>$out/stderr.txt &
pid=$!
for i in {1..150}; do [[ -f $png ]] && break; sleep 1; done
sleep 1
kill -TERM $pid 2>/dev/null; for i in {1..15}; do kill -0 $pid 2>/dev/null || break; sleep 1; done
kill $mock 2>/dev/null
cp $fx/sup/Duo/logs/chat-fallbacks.jsonl $out/ 2>/dev/null
grep -aE "^(chat-state:|chat-answer|chat-ask|chat-working)" $out/stderr.txt
echo "fallbacks logged: $([[ -f $out/chat-fallbacks.jsonl ]] && wc -l < $out/chat-fallbacks.jsonl || echo 0)"
