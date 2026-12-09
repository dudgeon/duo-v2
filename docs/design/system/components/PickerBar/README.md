The bar under a web page while picking an element to send to Claude.

**Status:** Stand-in, plain system look (DL-70, Q-21; DB-13). **In code:** `Project/ProjectPanes.swift` `PickerBar`; the outline in `Editor/HTMLPicker.swift`.

**Anatomy:** a native bar (`.bar` material) under the page: before a pick, "Click an element to select it. Esc to stop." and Cancel; after, `<tag#id.class>` in monospace, then Send to Claude (default), Send To ▸, Pick Another, Cancel. The hover and frozen outlines use the system highlight colour, never `needsYou`.

**Works on** local HTML pages and browser tabs (allowed sites). Open for design (DB-13).

**On a local HTML page (DL-353):** after a pick the bar leads with Add Comment (default), then Send to Claude, Send To ▸, Pick Another, Cancel, as a deck's does; the comment is kept in the file and shown in the review margin. The page bar over the page (`Project/HTMLPageBar.swift`) holds Select Element, Comment and Edit.
