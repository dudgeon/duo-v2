// Checks for src/html-runs.js without a browser (DL-353): where an HTML file's text is, and that a page edit
// changes only the characters typed (run by test/run.sh).
import { textRuns, runChange, skeleton, elementStart, decodeRun } from "../src/html-runs.js";

let failed = 0;
const check = (ok, name, got) => { if (!ok) failed++; console.log(`${ok ? "  ✔" : "  ✘"} ${name}${ok ? "" : "\n      got: " + JSON.stringify(got)}`); };
const edit = (src, i, a, b, ins) => { const c = runChange(src, textRuns(src)[i], a, b, ins); return src.slice(0, c.from) + c.insert + src.slice(c.to); };

const page = `<!doctype html>
<html><head><title>Refunds</title><style>p{color:red}</style></head>
<body>
  <h1>Refunds, made simple</h1>
  <p>Money back in three
     working days &amp; you <b>never</b> wait.</p>
  <!-- <p>not text</p> -->
  <a class="cta" href="#a>b" title='x>y'>Start a refund</a>
  <script>document.body.append("<p>made</p>")</script>
  <template><p>inert</p></template>
  <textarea>typed</textarea>
</body></html>
`;
const runs = textRuns(page);
check(JSON.stringify(runs.map((r) => r.text)) === JSON.stringify(["Refunds, made simple", "Money back in three\n     working days & you ", "never", " wait.", "Start a refund"]),
  "text runs: titles, styles, scripts, comments, templates and text areas are not text", runs.map((r) => r.text));
check(runs.map((r) => r.parent).join(",") === "h1,p,b,p,a", "each run knows its element", runs.map((r) => r.parent));

const at = runs[1].text.indexOf("three");
const out = edit(page, 1, at, at + 5, "two");
check(out === page.replace("three", "two"), "replacing a word changes only that word", out);
const amp = runs[1].text.indexOf("&");
check(edit(page, 1, amp, amp + 1, "and") === page.replace("&amp;", "and"), "an entity is one character on the page and its whole reference in the file");
check(edit(page, 1, amp + 2, amp + 2, "yes, ") === page.replace("&amp; you", "&amp; yes, you"), "typing after an entity lands after its reference");
check(edit(page, 0, 0, 7, "A<b & c") === page.replace("<h1>Refunds", "<h1>A&lt;b &amp; c"), "typed < and & are escaped, nothing else");
check(edit(page, 4, 0, 14, "Go > now") === page.replace("Start a refund<", "Go > now<"), "a button label; > stays as typed");

// Every run edited, every other byte the same.
for (let i = 0; i < runs.length; i++) {
  const r = runs[i];
  const e = edit(page, i, r.text.length, r.text.length, "Z");
  if (e.length !== page.length + 1 || e.slice(0, r.to) + e.slice(r.to + 1) !== page) { check(false, "append to run " + i, e); }
}
check(true, "appending to every run adds one byte at its end");

const t = "<table><tr><td>a</td></tr></table><pre>\nfirst</pre><p>x < y &#x41;&nbsp;&bogus; end";
const tr = textRuns(t);
check(JSON.stringify(tr.map((r) => r.text)) === JSON.stringify(["a", "first", "x < y A &bogus; end"]), "a bare <, numeric and unknown references, and <pre>'s first newline", tr.map((r) => r.text));
const d = decodeRun("&copy2", 0, 6, (r) => r.replace("&copy", "©"));
check(d.text === "©2" && d.at.join(",") === "0,5,6", "a reference without a semicolon takes only its own characters", d);

check(skeleton(page) === skeleton(out), "a changed word leaves the skeleton alone");
check(skeleton(page) !== skeleton(page.replace("<b>never</b>", "never")), "changed markup changes it");
check(skeleton(page) !== skeleton(page.replace("color:red", "color:blue")), "changed style changes it");

check(elementStart(page, "a", 0, 1)?.from === page.indexOf('<a class="cta"'), "an element's start tag, quotes holding > and all");
check(elementStart(page, "p", 0, 2) === null, "a count that differs from the page's is refused (a script made some)");

const crlfFree = "<p>a</p>\n<p>b</p>";
check(textRuns(crlfFree).length === 2, "the white space between elements is no run");

console.log(failed ? `${failed} failed` : "html-runs: all passed");
process.exit(failed ? 1 : 0);
