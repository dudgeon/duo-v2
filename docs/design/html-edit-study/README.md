# Direct editing for HTML pages: study

Status: research and a design round, 2026-12-07, for `tasks/direct-editing-mode-for-html-pages.md`. Nothing here is decided. No build is in this branch. Geoff's pick becomes the next free DL (DL-354 on `origin/main` today); the director renumbers at merge.

- **Boards:** `screens/*.html`, with 2x pictures in `screens/png/` for reading on GitHub. Every new mark is a [P].
- **Canvas:** https://claude.ai/artifact/MgqtSVhKSa7mBifj3eZhLD ("Duo · Direct editing for HTML"), the same boards on a Design canvas. It's private until it is shared from its Share menu. Its sources are in `canvas/`.

Paths are relative to the repo root. Line numbers are from `origin/main` at e935409.

Geoff (2026-12-07): "I want you to make a direct editing mode for HTML in Duo. When an HTML file is open in Duo, the user can click an edit button and then make direct textual changes to the file. Select elements with a send to Claude to describe your change experience, like commenting. And then a save button to save the changes. Please think hard about reusability and where we can leverage existing features."

## The short version

- **Almost everything this needs already exists.**
  - The page: the HTML viewer (DL-67).
  - The document: View › Source's buffer (DL-346), with its save, merge and undo (DL-77).
  - Picking an element: the picker (DL-70).
  - Commenting on it: the review margin used by Markdown, Word, PowerPoint and PDF (DL-237, DL-337), with @claude routing.
  - The bar: the formatting bar (DL-266, DL-317).
  - Seeing an edit land in the source: split view (DL-275).
- **The one new piece of engineering is the link between text on the page and text in the file.** Without it, Save would have to write the page's DOM back out, which re-serialises the file and loses its formatting.
  - Duo can make that link without changing the page. The DOM keeps each text node's characters exactly as written, with entities decoded. So the page script matches the DOM's text nodes, in order, to the text runs that the editor's HTML parser (lezer, already bundled, F-514) finds in the source. Each keystroke then becomes a change to that run's bytes in the buffer.
- **Three options:**
  - **A · Edit in place, with a page bar** (recommended).
  - **B · Edit beside the source**, always in a split.
  - **C · Edit one element at a time**, in a popover.
- **"Like commenting" is a separate choice:**
  - **K1:** send only (today's picker).
  - **K2:** a comment kept in the file, in the review margin, with @claude sending it on Post (recommended).
- **Recommended: A + K2, untracked edits (T1).** The page gets a 24-high bar on the formatting bar's pattern. At rest it holds Select Element, Comment and **Edit**.
  - **Edit** makes the page's own text editable in place.
  - **Save** writes only the changed characters through the document's one buffer.
  - **Comment** on a picked element writes a review comment into the file, and @claude sends it to a session.
  - A split, `page.html ⫼ Source`, shows each edit land in the source, with no extra work.

## 1. What Duo has today, and what each piece gives this feature

| Piece | Where | What it does today | What edit mode takes from it |
|---|---|---|---|
| **HTML viewer** (DL-67, DL-175, DL-224) | `Sources/DuoKit/Editor/HTMLViewer.swift` | A WKWebView on the file (`loadFileURL`), with remote loads blocked. It polls the page's folder every 1 s and reloads unless the picker is on (`startWatching`, :307). `renderBuffer` (:278) draws unsaved text (split view). The page keeps its own colours in Dark. | The page you edit. While edit mode is on, the poll **must not reload**: add `editing` beside `picking` at :314 and :330, as Source does by swapping the viewer out. |
| **Picker and Send to Claude** (DL-67 to DL-70) | `Editor/PageHost.swift`, `Editor/HTMLPicker.swift`, `Model/AppModel+Send.swift`, `PickerBar` in `Project/ProjectPanes.swift:1258` | Right-click › Select Element: hover outline, click freezes, then the bar offers Send to Claude, Send To ▸, Pick Another and Cancel. `describe` gives the selector, label, trail, styles and screenshot (`pickedElementPayload`). | Selecting an element in edit mode **is** the picker. Its overlay draws edit mode's outlines (no styles are put on the page's own elements). Its payload goes with a comment to Claude. |
| **Deck's Add Comment from a picked element** (DL-284, P3-1) | `PickerButtonRow(addComment:)` in `Project/DeckView.swift:196` | A picked slot on a Markdown deck's slides gets **Add Comment** first, written into the source as a review comment. | The same button, in the same row, on an HTML page's picker bar. |
| **View › Source for HTML** (DL-346, built) | `Model/AppModel+Source.swift`, `Editor/EditorController+Source.swift`, `duo-editor.js` `kind: "html"` | The file's text in the editor: highlighted, editable, ⌘S, autosave after 1 s, and DL-77's merge and conflict path. Going back to the page flushes first. `duo2 doc mode`. | **The buffer.** Edit mode changes this buffer, not a copy. Undo, dirty state, Save, merge, conflict, history and "removed on disk" all come with it. |
| **DL-77 merge** | `Editor/DocumentEditor.swift` `saveNow` :563, `diskChanged` :654; `docs/design/collisions.md` | Reads the disk before every save, three-way merges by line, and asks Keep Mine / Use Theirs on a real overlap, pausing autosave. | Claude's rewrite during an edit: a clean merge re-draws the page from the merged buffer; an overlap gets the conflict bar. |
| **Review margin and @claude** (DL-236, DL-237, DL-251, DL-337) | `Vendor/codemirror/src/critic.js`, `cards.js`, `side-margin.js`; `Editor/OfficeMargin.swift`, `PdfMargin.swift` | CriticMarkup comments `{>>@name date #id: text<<}`. The margin is cards beside the text, a 24 gutter with a 280 popover under 420, Close and Keep, the `@` menu, and @claude sent on Post with its status line. Word, PowerPoint and PDF already host `SideMargin` beside a page that isn't CodeMirror. | **K2:** an HTML page hosts the same `SideMargin`. The page script reports each comment's anchor `y`, as the Office viewers do. |
| **Formatting bar** (DL-266, DL-301, DL-317) | `MarkdownFormatBar` | 24 high on `pane` with a `rule` below: glyph controls 24 × 20, Comment ⌥⌘M, the mode menu at the right. Never on HTML source (DL-346 4). | The page bar's size, controls, Comment glyph and right-hand slot, as a sibling view, not a new kind of chrome. |
| **Split view** (DL-275, slice 1) | `Split/`, `AppModel+Split.swift` | `page.html ⫼ Source`: one buffer, the page redrawn from it 250 ms after typing pauses. | Option B, or in A, how you watch an edit land in the source. Edits on the page side change the buffer the source side shows. |
| **Claude's edit highlight** (DL-186) | `claudeEdit` token, editor | Text Claude just changed fades in on pale green. | On the page, text Claude's merge changed during an edit. |
| **SheetCenter** (F-54) | `Shell/DuoQuestion.swift` | Duo's questions, never a system alert. | A new question, "Save your changes to refunds.html?" (Save, Discard, Cancel) [P], when a tab or window with held page edits closes. Documents autosave today, so nothing asks this yet. Quit saves, as the editor already does (F-52). |

**What doesn't exist:** a map from page text to source offsets (F-516, ENH-311), any way to type into the viewer's page, and an HTML host for the margin.

## 2. How mature apps do it

From each product's own documentation and behaviour as of mid-2026. Nothing here was measured on this Mac.

| App | How you start | What you can edit | Save | Comments |
|---|---|---|---|---|
| **Google Sites, Notion, Confluence** | An **Edit** button at the top right. Confluence and Sites have a separate edit mode; Notion is always editable. | Text in place; blocks through menus. | Confluence: **Publish/Update**, Close discards a draft. Sites: Publish. Notion: autosave. | Comments on a selection, in a margin; @mentions notify. |
| **Webflow (Editor), Framer, WordPress block editor** | Edit mode, or the editor itself. | Text in place, images and links through a small panel. Structure belongs to the designer's tool. | **Publish/Update**, with Save Draft and a dirty dot. | Webflow and Framer: pinned comments on an element. |
| **Safari and Chrome DevTools** | Inspect Element. | Any DOM node, "Edit as HTML". | Never written to the file (Chrome's Workspaces can map edits to a local file). | — |
| **Dreamweaver, Pinegrow, BBEdit's preview** | Design view beside Code view. | Text in the design view; it lands in the code view live, preserving the code's formatting. | Save writes the file. | — |
| **Figma, Google Docs** | Comment mode (C), or select and comment. | — | — | Comments are pinned to a point or object, in a side list; Docs' Suggesting is a mode. |

**What the pattern says**

- **Edit as a button at the top right, with Save (or Publish) in its place while editing,** is what people expect from page-shaped documents (Sites, Confluence, Webflow). Notion's always-editable approach belongs to tools whose pages have no other author. Here, Claude writes the page.
- **Comments on an element are pins with a side list** (Figma, Webflow, Framer). Duo's margin, gutter and popover are this.
- **Editing the page and keeping the source's formatting** is what design-view editors do (Dreamweaver, Pinegrow). They edit text runs in place and never re-serialise. DevTools edits only the DOM, and that's why it can't save.

## 3. The options (boards A, B, C)

### A · Edit in place, with a page bar (recommended)

Board: `screens/option-a.html`.

- **A 24-high page bar on every HTML page,** on the formatting bar's pattern, under the tab strip and under the notice bar if one shows [P].
  - At rest it holds Select Element (the picker, today only on right-click), Comment ⌥⌘M, and at the right **✎ Edit**.
  - It pushes the page down 24 rather than lying over it: a page's own top bar would sit under an overlay, and the page is not ours to pad.
- **Edit** (Edit › Edit Page, ⌥⌘E [P], `duo2 html edit on|off`) turns the page into its editable self.
  - Text the file holds becomes typable in place. Under the pointer, an editable block shows a 1 px dashed `controlEdge` outline; the block with the caret shows a 1 px `text2` outline.
  - Changed, unsaved text has a dotted `reviewAuthor2` underline (your review colour).
  - The bar's left reads "✎ Editing". Its right shows `n changes` in `text2`, then **Discard**, then **Save** as the default button. With nothing changed, it shows **Done**.
- **Save** (⌘S also works) writes through the buffer, then returns the page to viewing.
  - ⌘S saves and stays in edit mode.
  - **Discard** drops the unsaved edits and returns to viewing, with no question: ⌘Z brings them back, as DL-237's Delete does.
- **Seeing it land:** ⌥⌘P (split) shows `page.html ⫼ Source`. Each edit lands in the source side as you type, because it's one buffer.
- **Cost:** about 7 days.
  - 3 for the text map and typing (JS, with node tests in `Vendor/codemirror/test/`).
  - 1 for the bar and its states.
  - 1 for viewer reload rules and merge re-draws.
  - 2 for verbs, DuoChecks and captures.

### B · Edit beside the source, always

Board: `screens/option-b.html`.

- **Edit opens the split, `page.html ⫼ Source`,** with the page side editable. Each keystroke flashes its range in the source side (the `selected` fill, fading as `claudeEdit` does), and the source scrolls to follow.
- **Teaches the file as you go:** nothing on the page is hidden from you.
- **Needs two 340 sides** (DL-275). Under that the split folds (DL-276) and you're editing as in A, with the source on the rail.
- **Cost:** A plus about 3 days for scroll-follow from page to source (Q-399's missing caret line, the other way round) and the flash.
- **Against:**
  - Most edits are a word or a sentence on a page Claude wrote; source beside every one is noise.
  - In a 460 pane it's always folded, so it's A.

### C · One element at a time

Board: `screens/option-c.html`.

- **No page-wide mode.** Hovering a text element shows a small ✎ chip at its top right [P]. A click opens a 280 popover under it with the element's text in a field, plus a **Link** field for an `<a>`, and **Alt** and **Image** for an `<img>`. Apply writes into the buffer. The tab shows the usual unsaved dot; Save is ⌘S.
- **This is ENH-311 grown up.**
- **Attributes come easily:** the popover is a form.
- **The text map is simpler:** one element, matched by its text, at a time.
- **Cost:** about 5 days.
- **Against:**
  - It isn't "direct textual changes". Each edit is a click, a field and Apply.
  - You can't see the edited text in its own type and layout until it lands.
  - Long text in a 280 field is cramped.

### Recommendation: A

- It is what Geoff described: an Edit button, typing on the page, then Save.
- It reuses the most: the page, the buffer, the picker overlay and the bar's pattern. The split gives B's benefit to anyone who wants it, at no extra cost.
- It works at 360: the bar is about 230 at rest and about 290 editing.
- C's attribute editing is worth having later, as a picked element's **Edit Link…** and **Edit Image…** in the picker bar (ENH-363 [P]), on A's text map.

## 4. "Like commenting": what a note on a picked element is (board: `screens/comments.html`)

- **K1 · Send only (today).**
  - The picker bar's **Send to Claude** types the element's context into the session's prompt (DL-68). You write the request there and press Return.
  - Nothing is kept in the file.
  - Cost 0, and it works now in both modes.
- **K2 · A comment kept in the file (recommended).**
  - The picker bar gains **Add Comment** first, as on a deck (DL-284). Comment ⌥⌘M with an element picked does the same.
  - The margin's composer opens as the 280 popover beside a 24 gutter (DL-237's narrow form), with the `@` menu, the To pill, and Post and Cancel.
  - The comment is written into the file on its own line, just before the element's start tag, indented to match it:
    ```html
        <!-- {>>@geoff 2026-12-07 #k3f9: @claude make this the green from the logo<<} -->
        <a class="cta" href="#start">Start a refund</a>
    ```
  - An HTML comment never shows on the page, in Duo or a browser, so the page is unchanged. Its inside is DL-236's CriticMarkup with its signature, so critic.js's grammar, `duo2 comment …`, Close and Keep, Delete, Reopen and Show Closed work as they do for Markdown.
  - The anchor is the comment node's next element sibling in the DOM. HTML comments are DOM nodes, so this needs no mapping.
  - The anchor is outlined (2 px `commentHighlightActive` while its card is active, 1 px `commentHighlight` at rest [P]), as a shape is in a deck (DL-337).
  - **@claude sends on Post** (DL-237), with the picked element's payload inline (DL-68), so the session knows what "this" is.
  - **Unsaved edits and Claude:** Claude reads the file, not the buffer. Posting an @claude comment from edit mode with unsaved changes shows one line in the composer: "Your 2 unsaved changes aren't in the file yet." **Save and Post** is the default; **Post** sends without saving [P].
  - **Cost:** about 3 days, mostly hosting `SideMargin` beside the viewer and the HTML comment grammar.
- **Why K2:**
  - It's what "like commenting" means everywhere else in Duo: Markdown, decks, Word, PowerPoint and PDF all keep comments in the file, in the margin, with @claude.
  - It survives a session ending.
  - A team-mate's Duo sees it.
  - It doesn't touch the page's look.
- **Risk** (C-189 [P]): Claude rewrites HTML whole (C-142) and may drop comments it doesn't understand. The convention paragraph (DL-236 7) gains one line: "keep `<!-- {>>…<<} -->` comments in HTML with the element after them."

### Are edits tracked?

- **T1 · Untracked; unsaved edits are marked until Save (recommended).** The dotted underline shows what you changed since the last save. Save writes plain text.
- **T2 · Tracked in the file.** Rejected:
  - `<ins>` and `<del>` change the page as browsers draw it.
  - CriticMarkup `{++ ++}` shows as literal text.
  - A sidecar is ruled out by DL-236 (3).
  - Suggest Edits stays a Markdown feature. A page's Edit is direct.

## 5. Geoff's five questions

### What is editable?

- **Text the file holds** (A, recommended): headings, paragraphs, list items, table cells, link text, button labels, `<figcaption>`, and SVG `<text>` in the file. Typing, deleting, ⌥⌫, paste (as plain text), and selecting across inline tags.
- **Return doesn't make new elements:** it moves the caret to the next editable block, as a form field does. New blocks, moving things and styling are asked of Claude, or done in Source.
- **Not editable:**
  - `<script>`, `<style>` and `<title>`;
  - attributes (link addresses, image sources, alt text, classes);
  - form controls' values;
  - anything a script built or changed (next question).
- **Later (ENH-363 [P]):** Edit Link… and Edit Image… (address, alt, choose file) from a picked `<a>` or `<img>`, as small popovers on C's pattern.
- **Inline marks:** ⌘B, ⌘I and ⌘K do nothing in v1. Wrapping a selection in a tag is structure, so it goes to Claude or Source.

### What do the page's own scripts do while editing?

- **They keep running.** The page looks as it does, because many of Claude's pages are drawn by script.
- **What Duo stops:**
  - the viewer's 1 s reload (F-516);
  - navigation: a click places the caret and never follows a link or submits a form (`decidePolicyFor` already cancels most of this; edit mode cancels all of it);
  - the page's own key handlers on editable text, because Duo's `beforeinput` and `keydown` listeners run first, in the picker's world.
- **Text a script built or changed has no run in the source,** so it can't be typed into. Under the pointer it shows a dotted `controlEdge` outline and a tooltip: "Made by the page's script, so it can't be edited here. Comment to ask Claude." [P]
  - The test: a DOM text node matches a source run only if its characters equal the run's decoded text, in document order.
- **A script that rewrites an element you are typing in** (a clock, a live count) is caught by a `MutationObserver`. That element leaves edit mode for this session. What you typed is already in the buffer, and a one-line note says so.

### What does Save write?

Only the characters that changed, never a serialised DOM (board: `screens/save.html`).

1. **On Edit,** the page script asks the editor's parser for the file's text runs: `{from, to, text}`, with entities decoded and `<script>`, `<style>` and comments skipped.
2. **It walks the DOM's text nodes** in document order and pairs each with the next run of equal text, skipping whitespace-only nodes on both sides.
   - Parser fix-ups (an implied `<tbody>`, a closed `<p>`) move elements, not text, so pairs hold.
   - Unpaired nodes are locked.
   - The same walk runs after every re-draw.
3. **A keystroke in a paired node** is turned into a change in the buffer, at the run's offsets, by `duo.applyRange(from, to, insert)` (a sibling of `applyPlain`):
   - A decoded offset maps to a source offset through the run's entity table: `&amp;` is 5 bytes for 1 character.
   - Inserted text is escaped only where it must be (`&` and `<`).
   - Untouched entities, whitespace, indentation and line breaks stay byte for byte.
4. **The page applies the same change to its text node itself** (`preventDefault` on `beforeinput`, then set `data` and the caret). The DOM and the buffer never drift.
5. **Save is the editor's `saveNow`:** merge-first, temp file then rename, history kept (DL-77).

### How does undo work?

- **One history: the buffer's.** ⌘Z and ⇧⌘Z on the page run the editor's undo (`duo.undo` exists for `duo2`). CodeMirror groups a typing run into one step.
- **The editor reports the changed range,** and the page patches the paired text node. When the range touches markup (an undo of a Source edit), the page is re-drawn from the buffer at the same place.
- **WebKit's own undo for contenteditable is never used,** so ⌘Z can't fall out of step.
- **Undo crosses views:** ⌘Z in Source undoes a page edit, and the other way round.
- **Discard is an undoable change** back to the saved text.

### What happens when Claude rewrites the page during an edit?

- **DL-77 as it is.** The editor's watcher sees the file change and three-way merges it into the buffer by line (base: the file at your last save; mine: the buffer; theirs: the disk).
- **A clean merge:**
  - The page is re-drawn from the merged buffer (`renderBuffer`), scrolled to keep the element you were in at the same height. It finds it again by the run you were in, or failing that by the picker's selector.
  - Claude's changed text fades in `claudeEdit` green (DL-186). Your unsaved text keeps its dotted underline.
  - The page's own state (form input, script state) is lost, as with any reload (C-142). Nothing else asks.
- **An overlap** (likely when Claude rewrites the whole file, C-142):
  - DL-77's conflict bar sits over the page: "refunds.html changed on disk where you have unsaved edits." **Keep Mine** or **Use Theirs** (`duo2 doc resolve`).
  - The page stays readable but not editable until you choose.
  - Both versions go to history.
- **Count conflicts in the build** (C-142's ask): a `DuoLog` line per merge, so the director can see how often HTML overlaps.

## 6. Questions for Geoff (also on the overview board)

- **Q-609 · Which design?** A (recommended), B or C.
- **Q-610 · What is a note on a picked element?** K2, a comment kept in the file with @claude (recommended), or K1, send only.
- **Q-611 · Save, or autosave?** Duo documents autosave a second after typing (DL-77: "no Save? prompts; files are the truth"). Geoff asked for a Save button.
  - **Recommended:** edit mode holds autosave until Save, for the page only.
    - A save makes every watcher of the file react: the viewer, a browser, Claude.
    - A batch of edits should land as one change, which Claude then reads.
  - **Source keeps autosaving** when you're not in edit mode.
  - **Q-611b:** while edit mode is on, should Source (in a split) hold too? Recommended: yes, one document, one rule.
- **Q-612 · The page bar at rest:** always shown on an HTML page (recommended; it also surfaces the picker), or only while the page has the pointer or keyboard?
- **Q-613 · ⌥⌘E for Edit Page?** It's free in Duo (Commands.swift). In Safari it is Empty Caches, which Duo doesn't have. It needs a DL under DL-34, and a check against 1Password, Raycast and Rectangle as F-721 did for ⌥⌘U.

## Records opened

- F-764: `docs/plan/findings.md` (the DOM keeps text exactly as written, which is what makes a text map possible).
- Q-609 to Q-613, C-189: `docs/plan/concerns-and-questions.md`.
- ENH-363: `docs/plan/enhancements.md`.
- DL-354 is held for Geoff's pick. Numbers are from `origin/main` and every open branch on 2026-12-07; the director renumbers at merge.
