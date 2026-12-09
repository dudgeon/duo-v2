/// The script for direct editing on a local HTML page (DL-354), injected before the page's own scripts so its
/// capture listeners run first. It never serialises the page: it pairs the DOM's text nodes with the file's text
/// runs (from the editor's buffer), takes each keystroke itself, changes the node and posts the change to Duo,
/// which writes it at that run's characters. Duo draws its outlines and underlines over the page (an overlay and
/// CSS highlights), never by styling the page's own elements.
enum HTMLEditScript {
    static let script = #"""
(() => {
  if (window.__duoEdit) return;
  const post = (m) => { try { webkit.messageHandlers.duoPage.postMessage(m); } catch (_) {} };

  let on = false, paused = false, colors = {};
  let pairs = new Map();          // text node → { run, saved, expect, parent }
  let hosts = new Map();          // element → its contenteditable attribute before
  let want = null;                // the caret Duo set last (WebKit moves one out of collapsed white space)
  let composing = null, observer = null, hovered = null, focused = null, claude = [];
  let comments = [], activeComment = null, layer = null, style = null;

  const own = (n) => !!(n && (n.nodeType === 1 ? n : n.parentElement)?.closest("[data-duo-edit],[data-duo-picker]"));
  const textNodes = (root) => {
    const out = [], w = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
    for (let n = w.nextNode(); n; n = w.nextNode()) {
      if (own(n) || n.data.trim() === "" || n.parentElement?.closest("script,style,textarea,title,noscript,iframe,template")) continue;
      out.push(n);
    }
    return out;
  };
  const tagOf = (t) => (t === "" || t === "html" || t === "head" ? "body" : t);
  const key = (parent, text) => tagOf(parent) + "\u0000" + text;

  // A run and a node pair only when the page has exactly as many of those words in that element as the file does:
  // a script that made a copy locks all of them, so an edit can never be written to the wrong place.
  function pair(runs, saved) {
    pairs = new Map();
    const byKey = new Map(), live = new Map(), was = new Map();
    runs.forEach((r, i) => { const k = key(r.parent, r.text); (byKey.get(k) || byKey.set(k, []).get(k)).push(i); });
    const nodes = textNodes(document.documentElement);
    for (const n of nodes) { const k = key(n.parentElement.localName, n.data); (live.get(k) || live.set(k, []).get(k)).push(n); }
    // What each run held at the last save: by position when the runs line up, else by whether the words existed.
    const savedTexts = saved.length === runs.length ? saved.map((r) => r.text) : null;
    for (const r of saved) was.set(r.text, true);
    for (const [k, list] of live) {
      const rs = byKey.get(k);
      if (!rs || rs.length !== list.length) continue;
      list.forEach((n, j) => {
        const i = rs[j];
        const before = savedTexts ? savedTexts[i] : (was.has(n.data) ? n.data : "");
        pairs.set(n, { run: i, saved: before, expect: n.data });
      });
    }
    return { paired: pairs.size, locked: nodes.length - pairs.size };
  }

  const changed = () => [...pairs].filter(([n, p]) => n.data !== p.saved).map(([n]) => n);
  let lastCount = -1;
  function marks() {
    if (window.CSS && CSS.highlights) {
      const ranges = (nodes) => nodes.filter((n) => n.isConnected).map((n) => {
        const r = new Range(), p = pairs.get(n);
        // The changed words only: what differs from the saved run, widened to whole words.
        let a = 0, b = n.data.length;
        if (p && p.saved) {
          const s = p.saved, d = n.data;
          while (a < d.length && a < s.length && d[a] === s[a]) a++;
          let k = 0; while (k < d.length - a && k < s.length - a && d[d.length - 1 - k] === s[s.length - 1 - k]) k++;
          b = d.length - k;
          while (a > 0 && /\S/.test(d[a - 1])) a--;
          while (b < d.length && /\S/.test(d[b])) b++;
        }
        r.setStart(n, a); r.setEnd(n, Math.max(a, b)); return r;
      });
      CSS.highlights.set("duo-changed", new Highlight(...ranges(on ? changed() : [])));
      CSS.highlights.set("duo-claude", new Highlight(...claude));
    }
    const count = on ? changed().length : 0;
    if (count !== lastCount) { lastCount = count; post({ kind: "htmlChanges", count }); }
  }

  // The overlay: outlines over the page, never styles on its elements.
  function ensure() {
    if (!layer || !layer.isConnected) {
      layer = document.createElement("div");
      layer.setAttribute("data-duo-edit", "");
      layer.style.cssText = "position:fixed;left:0;top:0;width:0;height:0;overflow:visible;pointer-events:none;z-index:2147483646";
      document.documentElement.appendChild(layer);
    }
    if (!style || !style.isConnected) {
      style = document.createElement("style");
      style.setAttribute("data-duo-edit", "");
      document.documentElement.appendChild(style);
    }
    style.textContent = `::highlight(duo-changed){text-decoration:underline dotted ${colors.changed};text-decoration-thickness:1.5px;text-underline-offset:3px}`
      + `::highlight(duo-claude){background-color:${colors.claude}}`
      + (on ? `[contenteditable="true"]{outline:none;-webkit-user-modify:read-write}` : "");
  }
  // A block holding one line of text is outlined around its words, not its width (the board's heading); anything else by its box.
  function rectOf(el) {
    const r = el.getBoundingClientRect();
    const d = getComputedStyle(el).display;
    if (d === "inline" || d === "inline-block" || d === "inline-flex" || d === "flex" || d === "grid" || d === "table") return r;
    if (el.children.length) return r;
    const range = document.createRange();
    range.selectNodeContents(el);
    const lines = [...range.getClientRects()].filter((x) => x.width > 0);
    if (lines.length !== 1) return r;
    return lines[0];
  }
  function box(el, css) {
    const r = rectOf(el);
    if (!r.width && !r.height) return null;
    const b = document.createElement("div");
    b.style.cssText = `position:fixed;box-sizing:border-box;left:${r.left - 3}px;top:${r.top - 3}px;width:${r.width + 6}px;height:${r.height + 6}px;border-radius:4px;${css}`;
    layer.appendChild(b);
    return b;
  }
  function draw() {
    if (!layer && !on && !comments.length && !pending) return;
    ensure();
    layer.textContent = "";
    for (const c of comments) {
      if (!c.el.isConnected) continue;
      box(c.el, c.id === activeComment ? `border:2px solid ${colors.commentActive}` : `border:1px solid ${colors.comment}`);
    }
    if (pending && pending.isConnected) box(pending, `border:2px solid ${colors.commentActive}`);
    if (!on || paused) return;
    if (focused && focused.isConnected) box(focused, `border:1px solid ${colors.focus}`);
    if (hovered && hovered.el !== focused && hovered.el.isConnected) {
      const b = box(hovered.el, `border:1px ${hovered.locked ? "dotted" : "dashed"} ${colors.edge}`);
      if (b && hovered.locked) {
        const tip = document.createElement("div");
        const r = hovered.el.getBoundingClientRect();
        tip.style.cssText = `position:fixed;left:${Math.max(4, r.left - 3)}px;top:${r.bottom + 6}px;max-width:calc(100vw - 8px);font:11px/14px -apple-system,system-ui,sans-serif;padding:4px 8px;background:${colors.pane};color:${colors.text};border:1px solid ${colors.rule};border-radius:5px;box-shadow:0 2px 8px rgba(0,0,0,.12)`;
        tip.textContent = "Made by the page’s script, so it can’t be edited here · ";
        const more = document.createElement("span");
        more.textContent = "Comment to ask Claude";
        more.style.color = colors.text2;
        tip.appendChild(more);
        layer.appendChild(tip);
      }
    }
  }

  const blockOf = (el) => {
    while (el && el !== document.body && getComputedStyle(el).display === "inline") el = el.parentElement;
    return el || document.body;
  };
  const order = () => [...hosts.keys()].filter((h) => h.isConnected).sort((a, b) => (a.compareDocumentPosition(b) & Node.DOCUMENT_POSITION_FOLLOWING ? -1 : 1));
  function editable(yes) {
    if (yes) {
      for (const n of pairs.keys()) {
        const h = blockOf(n.parentElement);
        if (!hosts.has(h)) { hosts.set(h, h.getAttribute("contenteditable")); h.setAttribute("contenteditable", "true"); }
      }
    } else {
      for (const [h, before] of hosts) { if (before === null) h.removeAttribute("contenteditable"); else h.setAttribute("contenteditable", before); }
      hosts = new Map();
    }
  }

  // The element under the pointer: editable when it holds paired text, locked when its text has no run.
  function targetOf(el) {
    if (!el || el.nodeType !== 1 || own(el) || el === document.documentElement || el === document.body) return null;
    const block = blockOf(el);
    const nodes = textNodes(el);
    if (!nodes.length) return null;
    if (nodes.some((n) => pairs.has(n))) return block === document.body ? null : { el: block, locked: false };
    return { el: block === document.body ? el : block, locked: true };
  }

  // ----- typing -----
  const firstText = (n) => (n.nodeType === 3 ? n : textNodes(n)[0]);
  const lastText = (n) => (n.nodeType === 3 ? n : textNodes(n).pop());
  function point(node, offset) {
    if (node.nodeType === 3) return { node, offset };
    const after = node.childNodes[offset], before = node.childNodes[offset - 1];
    const a = after && firstText(after), b = before && lastText(before);
    if (b && pairs.has(b)) return { node: b, offset: b.data.length };
    if (a) return { node: a, offset: 0 };
    if (b) return { node: b, offset: b.data.length };
    return null;
  }
  function range(e) {
    const sel = getSelection();
    if (want && want.node.isConnected && sel.isCollapsed) return [want, want];
    const t = e.getTargetRanges ? e.getTargetRanges()[0] : null;
    const r = t || (sel.rangeCount ? sel.getRangeAt(0) : null);
    if (!r) return null;
    const a = point(r.startContainer, r.startOffset), b = point(r.endContainer, r.endOffset);
    return a && b ? [a, b] : null;
  }
  function caret(node, offset) {
    getSelection().setBaseAndExtent(node, offset, node, offset);
    want = { node, offset };
  }
  const settled = () => { if (observer) observer.takeRecords(); };

  // Replaces the text between two points with `insert`: a change per paired node, all one undo step.
  function replace(a, b, insert) {
    const nodes = textNodes(document.documentElement);
    let i = nodes.indexOf(a.node), j = nodes.indexOf(b.node);
    if (i < 0) { if (!pairs.has(a.node)) return false; nodes.splice(0, 0, a.node); i = 0; j = a.node === b.node ? 0 : j + 1; }
    if (j < 0) j = i;
    const span = nodes.slice(i, j + 1);
    if (!span.length || span.some((n) => !pairs.has(n))) return false;
    const ops = span.map((n, k) => {
      const from = k === 0 ? a.offset : 0;
      const to = k === span.length - 1 ? b.offset : n.data.length;
      return { run: pairs.get(n).run, from, to: Math.max(from, to), insert: k === 0 ? insert : "" };
    });
    span.forEach((n, k) => {
      n.replaceData(ops[k].from, ops[k].to - ops[k].from, ops[k].insert);
      pairs.get(n).expect = n.data;
    });
    settled();
    caret(a.node, a.offset + insert.length);
    post({ kind: "htmlOps", ops });
    marks(); draw();
    return true;
  }
  function nextBlock() {
    const list = order(), at = list.indexOf(focused);
    const h = list[at + 1];
    if (!h) return;
    const n = textNodes(h).find((n) => pairs.has(n));
    if (n) { h.focus(); caret(n, n.data.length); focused = h; draw(); h.scrollIntoView({ block: "nearest" }); }
  }
  function beforeinput(e) {
    if (!on) return;
    if (e.inputType === "insertCompositionText") return;
    e.preventDefault(); e.stopImmediatePropagation();
    if (paused) return;
    if (e.inputType === "historyUndo" || e.inputType === "historyRedo") { post({ kind: "htmlUndo", redo: e.inputType === "historyRedo" }); return; }
    if (e.inputType === "insertParagraph" || e.inputType === "insertLineBreak") { nextBlock(); return; }
    if (e.inputType.startsWith("format")) return;
    const r = range(e);
    if (!r) return;
    let [a, b] = r;
    let insert = "";
    if (e.inputType.startsWith("insert")) {
      insert = e.data ?? e.dataTransfer?.getData("text/plain") ?? "";
      insert = insert.replace(/\r?\n+/g, " ");
      if (!insert) return;
    } else if (a.node === b.node && a.offset === b.offset) {
      // A deletion with no range of its own: one character (a whole code point) the way it points.
      const back = !/Forward/.test(e.inputType), d = a.node.data;
      if (back) { if (a.offset === 0) return; const two = a.offset > 1 && d.codePointAt(a.offset - 2) > 0xffff; a = { node: a.node, offset: a.offset - (two ? 2 : 1) }; }
      else { if (b.offset >= d.length) return; const two = d.codePointAt(b.offset) > 0xffff; b = { node: b.node, offset: b.offset + (two ? 2 : 1) }; }
    }
    replace(a, b, insert);
  }
  // An input method (accents, dictation) can't be stopped: take what it left and send the difference.
  function compositionStart() {
    if (!on) return;
    const s = getSelection(), p = s.anchorNode && point(s.anchorNode, s.anchorOffset);
    composing = p && pairs.has(p.node) ? { node: p.node, before: p.node.data } : null;
  }
  function compositionEnd() {
    const c = composing; composing = null;
    if (!on || !c) return;
    const d = c.node.data, s = c.before;
    let a = 0; while (a < d.length && a < s.length && d[a] === s[a]) a++;
    let k = 0; while (k < d.length - a && k < s.length - a && d[d.length - 1 - k] === s[s.length - 1 - k]) k++;
    pairs.get(c.node).expect = d;
    settled();
    post({ kind: "htmlOps", ops: [{ run: pairs.get(c.node).run, from: a, to: s.length - k, insert: d.slice(a, d.length - k) }] });
    marks(); draw();
  }

  // ----- the page's own handlers stand aside while editing -----
  const inHost = (t) => on && t && [...hosts.keys()].some((h) => h.contains(t));
  function keydown(e) {
    if (!on || window.__duo?.picking()) return;
    if (/^(Arrow|Home|End|Page)/.test(e.key)) want = null;
    if (e.metaKey && e.key.toLowerCase() === "z") { e.preventDefault(); e.stopImmediatePropagation(); if (!paused) post({ kind: "htmlUndo", redo: e.shiftKey }); return; }
    if (e.key === "Escape") { e.preventDefault(); document.activeElement?.blur(); getSelection().removeAllRanges(); focused = null; draw(); }
    if (inHost(e.target)) e.stopImmediatePropagation();
  }
  const swallowKeys = (e) => { if (inHost(e.target)) e.stopImmediatePropagation(); };
  function click(e) {
    if (!on || window.__duo?.picking()) return;
    e.preventDefault(); e.stopImmediatePropagation();
  }
  function mousedown(e) {
    if (!on || window.__duo?.picking() || own(e.target)) return;
    want = null;
    e.stopImmediatePropagation();
    const t = targetOf(e.target);
    if (t && t.locked) { e.preventDefault(); return; }
    focused = t ? t.el : null;
    draw();
  }
  const mouseover = (e) => { if (on && !own(e.target)) { hovered = targetOf(e.target); draw(); } };
  const submit = (e) => { if (on) { e.preventDefault(); e.stopImmediatePropagation(); } };

  addEventListener("beforeinput", beforeinput, true);
  addEventListener("compositionstart", compositionStart, true);
  addEventListener("compositionend", compositionEnd, true);
  addEventListener("keydown", keydown, true);
  addEventListener("keyup", swallowKeys, true);
  addEventListener("keypress", swallowKeys, true);
  addEventListener("click", click, true);
  addEventListener("auxclick", click, true);
  addEventListener("mousedown", mousedown, true);
  addEventListener("mouseover", mouseover, true);
  addEventListener("submit", submit, true);
  addEventListener("scroll", () => { draw(); if (comments.length) post({ kind: "htmlScroll", y: scrollY }); }, true);
  addEventListener("resize", () => { draw(); if (comments.length) post({ kind: "htmlLayout" }); });

  function watch() {
    observer = new MutationObserver((records) => {
      let lost = false;
      for (const [n, p] of pairs) {
        if (composing && composing.node === n) continue;
        if (!n.isConnected || n.data !== p.expect) { pairs.delete(n); lost = true; }
      }
      if (lost) { post({ kind: "htmlScript" }); marks(); draw(); }
    });
    observer.observe(document.documentElement, { subtree: true, characterData: true, childList: true });
  }

  // ----- what Duo calls -----
  const start = (o) => {
    colors = o.colors;
    const result = pair(o.runs, o.saved);
    on = true; paused = false; lastCount = -1;
    ensure(); editable(true); watch(); marks(); draw();
    return result;
  };
  const stop = () => {
    if (!on) return true;
    on = false; paused = false; want = null; hovered = null; focused = null;
    observer?.disconnect(); observer = null;
    editable(false); claude = []; marks(); pairs = new Map(); draw();
    getSelection().removeAllRanges();
    return true;
  };
  // The runs' words as the buffer has them now (an undo, a change typed in the source).
  const setTexts = (texts) => {
    for (const [n, p] of pairs) {
      const t = texts[p.run];
      if (t !== undefined && t !== n.data) { n.data = t; p.expect = t; want = null; }
    }
    settled(); marks(); draw();
    return changed().length;
  };
  // Claude's merged words fade in on green (DL-186), then go.
  const showClaude = (words) => {
    claude = [];
    for (const n of textNodes(document.documentElement)) if (words.includes(n.data)) { const r = new Range(); r.selectNodeContents(n); claude.push(r); }
    marks();
    setTimeout(() => { claude = []; marks(); }, 6000);
  };

  // `duo2 html text`: an element's words, and the one run they are in.
  const textOf = (sel) => {
    const el = document.querySelector(sel);
    if (!el) return { error: "no element matches" };
    const nodes = textNodes(el);
    return {
      text: (el.innerText || el.textContent || "").trim(),
      runs: on ? nodes.map((n) => (pairs.has(n) ? { run: pairs.get(n).run, length: n.data.length } : null)) : [],
    };
  };
  // An element as the file can find it again: its tag, which one of them it is, and how many there are.
  const anchorOf = (sel) => {
    const el = sel ? document.querySelector(sel) : null;
    if (!el || own(el)) return null;
    const all = [...document.getElementsByTagName(el.localName)].filter((e) => !own(e));
    const r = el.getBoundingClientRect();
    return { tag: el.localName, index: all.indexOf(el), count: all.length, y: r.top + scrollY, text: (el.innerText || "").trim().slice(0, 80) };
  };
  // The review comments the file holds, each on the element after it.
  const setComments = (colorsIn) => {
    colors = { ...colors, ...colorsIn };
    comments = [];
    const w = document.createTreeWalker(document.documentElement, NodeFilter.SHOW_COMMENT);
    for (let n = w.nextNode(); n; n = w.nextNode()) {
      const m = /\{>>[^<]*?#(c\d+)\b/.exec(n.data);
      if (!m) continue;
      let el = n.nextSibling;
      while (el && el.nodeType !== 1) el = el.nextSibling;
      el = el || n.parentElement;
      if (el) comments.push({ id: m[1], el });
    }
    draw();
    return anchors();
  };
  // The element a comment is being written on.
  let pending = null;
  const compose = (sel, colorsIn) => {
    if (colorsIn) colors = { ...colors, ...colorsIn };
    pending = sel ? document.querySelector(sel) : null;
    draw();
    return true;
  };
  const anchors = () => comments.filter((c) => c.el.isConnected).map((c) => ({ id: c.id, y: c.el.getBoundingClientRect().top + scrollY }));
  document.addEventListener("click", (e) => {
    if (on || window.__duo?.picking()) return;
    const c = comments.find((c) => c.el.contains(e.target));
    if (c) post({ kind: "htmlComment", id: c.id });
  }, true);

  window.__duoEdit = {
    start, stop, setTexts, showClaude, textOf, anchorOf, setComments, anchors, compose,
    pause: (p) => { paused = p; draw(); return true; },
    markSaved: () => { for (const [n, p] of pairs) p.saved = n.data; marks(); return true; },
    light: (id) => { activeComment = id; draw(); return true; },
    reveal: (y) => { scrollTo({ top: y, behavior: "instant" }); return true; },
    editing: () => on,
    // For checks and captures: the caret after `after` in the element a selector names, then typed text, as a person's would be.
    caretAt: (sel, after) => {
      const el = document.querySelector(sel);
      if (!el) return false;
      for (const n of textNodes(el)) {
        const at = n.data.indexOf(after);
        if (at < 0 || !pairs.has(n)) continue;
        focused = blockOf(n.parentElement); focused.focus(); caret(n, at + after.length); draw(); return true;
      }
      return false;
    },
    selectWord: (sel, word) => {
      const el = document.querySelector(sel);
      if (!el) return false;
      for (const n of textNodes(el)) {
        const at = n.data.indexOf(word);
        if (at < 0 || !pairs.has(n)) continue;
        focused = blockOf(n.parentElement); focused.focus(); want = null;
        getSelection().setBaseAndExtent(n, at, n, at + word.length); draw(); return true;
      }
      return false;
    },
    hover: (sel) => { hovered = targetOf(document.querySelector(sel)); draw(); return !!hovered; },
  };
})();
"""#
}
