// Where an HTML file's text is, so a word typed on the rendered page can be written at its own characters (DL-353).
// The page is never serialised back: Save writes the buffer, and a page edit changes only the run it is in.
//
// This is a tokenizer, not a parser: it follows the HTML standard's rules for where text ends (tags, comments,
// doctypes, raw-text elements), which is all a text run needs. A parser's fix-ups (an implied <tbody>, a closed
// <p>) move elements, never characters (F-764), so the page pairs each run with a text node by its characters.

const RAW = new Set(["script", "style", "textarea", "title", "xmp", "iframe", "noembed", "noframes", "noscript"]);
const NAMED = { amp: "&", lt: "<", gt: ">", quot: '"', apos: "'", nbsp: " ", copy: "©", mdash: "—", ndash: "–", hellip: "…" };

// A character reference decoded without a DOM (node checks); the editor page passes a decoder that knows them all.
export function plainDecode(ref) {
  const n = /^&#(x?)([0-9a-f]+);?$/i.exec(ref);
  if (n) { const c = parseInt(n[2], n[1] ? 16 : 10); return c > 0 && c <= 0x10ffff ? String.fromCodePoint(c) : ref; }
  const m = /^&([a-z0-9]+);$/i.exec(ref);
  return m && m[1] in NAMED ? NAMED[m[1]] : ref;
}

// Tokens: { from, to, tag, close, selfClosing } for tags, { from, to, comment }, { from, to, raw } for a raw-text
// element's content (script, style, textarea, title) and { from, to, text: true } for text, with `parent` the open element's name.
export function tokens(src) {
  const out = [], stack = [];
  const n = src.length;
  let i = 0, textFrom = 0, templates = 0;
  const flush = (to) => {
    if (to > textFrom) out.push({ from: textFrom, to, text: true, parent: stack[stack.length - 1] || "", inert: templates > 0 });
  };
  while (i < n) {
    if (src[i] !== "<") { i++; continue; }
    const next = src[i + 1] || "";
    if (src.startsWith("<!--", i)) {
      flush(i);
      const end = src.indexOf("-->", i + 4);
      const to = end < 0 ? n : end + 3;
      out.push({ from: i, to, comment: true });
      i = textFrom = to;
    } else if (next === "!" || next === "?") {
      flush(i);
      const end = src.indexOf(">", i + 2);
      i = textFrom = end < 0 ? n : end + 1;
    } else if (/[a-zA-Z]/.test(next) || (next === "/" && /[a-zA-Z]/.test(src[i + 2] || ""))) {
      flush(i);
      const close = next === "/";
      let j = i + (close ? 2 : 1);
      const nameFrom = j;
      while (j < n && !/[\s/>]/.test(src[j])) j++;
      const tag = src.slice(nameFrom, j).toLowerCase();
      let quote = "";
      for (; j < n; j++) {
        const c = src[j];
        if (quote) { if (c === quote) quote = ""; }
        else if ((c === '"' || c === "'") && /=\s*$/.test(src.slice(Math.max(i, j - 8), j))) quote = c;
        else if (c === ">") break;
      }
      const to = Math.min(j + 1, n);
      const selfClosing = src[j - 1] === "/";
      out.push({ from: i, to, tag, close, selfClosing, inert: templates > 0 });
      i = textFrom = to;
      if (close) {
        const at = stack.lastIndexOf(tag);
        if (at >= 0) stack.length = at;
        if (tag === "template" && templates) templates--;
      } else if (RAW.has(tag)) {
        const re = new RegExp("</" + tag + "(?=[\\s/>])", "ig");
        re.lastIndex = i;
        const m = re.exec(src);
        const end = m ? m.index : n;
        if (end > i) out.push({ from: i, to: end, raw: true });
        i = textFrom = end;
        stack.push(tag);
      } else if (!VOID.has(tag) && !selfClosing) {
        stack.push(tag);
        if (tag === "template") templates++;
      }
    } else { i++; }
  }
  flush(n);
  return out;
}
const VOID = new Set(["area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr", "param"]);

// A run's text as the DOM has it, and for each of its characters (UTF-16 units) where it starts in the source:
// `at[k]` for k = 0…length, so a decoded range [a, b) is the source range [at[a], at[b]).
export function decodeRun(src, from, to, decode = plainDecode, dropLeadingNewline = false) {
  let text = "";
  const at = [];
  let i = from;
  if (dropLeadingNewline && src[i] === "\n") i++;
  const re = /&(#[xX]?[0-9a-fA-F]+;?|[a-zA-Z][a-zA-Z0-9]*;?)/y;
  while (i < to) {
    if (src[i] === "&") {
      re.lastIndex = i;
      const m = re.exec(src);
      if (m && i + m[0].length <= to) {
        let ref = m[0], d = decode(ref), len = ref.length;
        // A reference without its semicolon ("&copy c"): the decoder gives the character and what it didn't take.
        let k = 0;
        while (k < d.length - 1 && k < len - 1 && d[d.length - 1 - k] === ref[len - 1 - k]) k++;
        if (d !== ref && k > 0) { d = d.slice(0, d.length - k); len -= k; }
        if (d !== ref) {
          for (let u = 0; u < d.length; u++) at.push(i);
          text += d;
          i += len;
          continue;
        }
      }
    }
    at.push(i);
    text += src[i];
    i++;
  }
  at.push(to);
  return { text, at };
}

// The runs a page can be typed into: text outside raw-text elements and <template>, not only white space.
export function textRuns(src, decode = plainDecode) {
  const out = [];
  let prev = null;
  for (const t of tokens(src)) {
    if (t.text && !t.inert) {
      const d = decodeRun(src, t.from, t.to, decode, !!prev && prev.tag === "pre" && !prev.close);
      if (d.text.trim() !== "") out.push({ from: t.from, to: t.to, parent: t.parent, text: d.text });
    }
    prev = t;
  }
  return out;
}

// The file with its text taken out: the same before and after means only words changed, so the page can be
// patched in place rather than drawn again.
export function skeleton(src) {
  return tokens(src).filter((t) => !t.text).map((t) => src.slice(t.from, t.to)).join("\u0000");
}

// Typed text as the file writes it: only what would otherwise become markup is escaped.
export const escapeText = (s) => s.replace(/&/g, "&amp;").replace(/</g, "&lt;");

// The source change for replacing decoded characters [a, b) of a run (`run.from`…`run.to` as it is now).
export function runChange(src, run, a, b, insert, decode = plainDecode) {
  const d = decodeRun(src, run.from, run.to, decode, run.parent === "pre" && src[run.from] === "\n");
  const x = Math.max(0, Math.min(a, d.text.length)), y = Math.max(x, Math.min(b, d.text.length));
  return { from: d.at[x], to: d.at[y], insert: escapeText(insert) };
}

// Where the nth element named `tag` starts (a comment goes on its own line just before it), or null. `count`
// is how many the page has: when it differs, a script made or removed some and the position can't be trusted.
export function elementStart(src, tag, index, count) {
  const all = tokens(src).filter((t) => t.tag === tag && !t.close && !t.inert);
  if (count != null && all.length !== count) return null;
  return all[index] || null;
}
