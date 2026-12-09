#!/bin/zsh
# Direct editing of an HTML page (DL-354): captures of the page bar at rest, editing with one change, a script's text
# under the pointer, the conflict bar and the close question, on a sample page. Isolated and in the background.
#   scripts/check-html-edit.sh [out-dir]     (compare with docs/design/html-edit-handoff/screens/option-a.html, save.html)
set -u
cd ${0:A:h}/..
out=${1:-build/ui/html-edit}; mkdir -p $out; out=${out:A}
tmp=$(mktemp -d /tmp/duo-he-XXXXXX)
export DUO_CLAUDE_CONFIG_DIR=$tmp/claude; mkdir -p $DUO_CLAUDE_CONFIG_DIR
export DUO_EXTRA_ENV="DUO_APPEARANCE=${DUO_APPEARANCE:-light}"
page() {
  rm -rf $tmp/ws; mkdir -p $tmp/ws
  python3 scripts/make-demo-workspace.py $tmp/ws >/dev/null
  cat > $tmp/ws/payments/refunds-api-spec/refunds.html <<'HTML'
<!doctype html>
<html><head><meta charset="utf-8"><style>
body{margin:0;font:14px/20px -apple-system,sans-serif;color:#1c2b2b;background:#fff}
nav{background:#0f3a3a;color:#fff;padding:9px 22px;display:flex;gap:16px;font-size:13px}
main{padding:20px 22px} h1{font-size:22px;color:#0f3a3a;margin:0 0 8px} h2{font-size:15px;color:#0f3a3a;margin:18px 0 6px}
.cta{display:inline-block;background:#1f7a5a;color:#fff;font-weight:600;padding:7px 14px;border-radius:6px;text-decoration:none}
ol{padding-left:20px;margin:0} .status{margin-top:18px;background:#eef6f3;border-radius:6px;padding:9px 12px;font-size:12px}
</style></head><body>
<nav><b>Acme Pay</b><span>Pricing</span><span>Docs</span></nav>
<main>
  <h1>Refunds, made simple</h1>
  <p>Customers get their money back in three working days, and you never touch a spreadsheet.</p>
  <a class="cta" href="#start">Start a refund</a>
  <h2>How it works</h2>
  <ol><li>Pick the order.</li><li>Choose full or partial.</li><li>We email the receipt.</li></ol>
  <div class="status" id="status"></div>
</main>
<script>document.getElementById("status").innerHTML = '<span style="color:#1f7a5a">●</span> All systems normal · updated 2 min ago'</script>
</body></html>
HTML
}
f=$tmp/ws/payments/refunds-api-spec/refunds.html
open="open:refunds-api-spec,wait:2,doc:refunds.html,wait:3,right-width:460,wait:1"
type="page-edit,wait:3,page-type:p=>three=>two,wait:2"
run() {   # name actions (ONLY=<name> runs just that one)
  [[ -z ${ONLY:-} || $1 == $ONLY ]] || return 0
  page
  DUO_TIMEOUT=60 scripts/run-live.sh $tmp/ws $out/$1.png "$open,$2" $out/$1.log
}
run rest "wait:1"
run editing "$type,page-hover:h2,wait:2"
run script "page-edit,wait:3,page-hover:#status,wait:2"
run conflict "$type,disk-write:three working days=>five working days,wait:4"
run close "$type,close-doc:refunds.html,wait:2"
run picked "html-pick:a.cta,wait:2"
run composing "$type,html-pick:a.cta,wait:1,page-comment,wait:2,page-compose-text:@claude~make~this~the~green~from~the~logo~and~say~“Request~a~refund”,wait:2"
# A thread already in the file, opened.
page_plain=$functions[page]
page() { eval "$page_plain"; python3 -c 'import sys; p=sys.argv[1]; s=open(p).read(); open(p,"w").write(s.replace("  <a class=", "  <!-- {>>@geoff 2026-12-08 #c1: @claude make this the green from the logo, and say “Request a refund”<<} -->\n  <a class=", 1))' $f; }
run thread "wait:2,page-thread:c1,wait:1,page-sent:c1:Pricing~page:working,wait:2"
grep -h "page-type\|disk-write\|html edit" $out/*.log
rm -rf $tmp
