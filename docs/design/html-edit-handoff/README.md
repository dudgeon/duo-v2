# Direct editing for HTML pages: handoff

Status: **approved** (DL-353; Geoff, 2026-12-08: "A + K2"), built on `feature/html-direct-edit`.
Source: `docs/design/html-edit-study/` (the study, all options) and its canvas, https://claude.ai/artifact/MgqtSVhKSa7mBifj3eZhLD. The boards here are the approved ones, copied as drawn: the words "study", "recommended" and the [P] marks are the study's, and what they draw is the target.

## Boards (`screens/`, 2x pictures in `screens/png/`)

| Board | What it fixes |
|---|---|
| `option-a.html` | The 24 page bar at rest and editing (460 and 360), the editable, hovered and script-made outlines, Claude's merged change, the conflict, saving and leaving, menus and `duo2` |
| `comments.html` | K2: Add Comment in the picker bar, the composer beside a 24 gutter, the thread, what is written in the file. T1: edits are untracked. The K1 panel is today's picker, for contrast |
| `save.html` | Behaviour, not looks: Save writes only the changed characters through the document's one buffer |

## What was decided

- **A, edit in place.** Every HTML page has a 24 page bar: Select Element, Comment, and ✎ Edit. Editing: "✎ Editing", then `n changes`, Discard and Save; Done when nothing changed. ⌘S saves and stays.
- **One buffer** (View › Source's, DL-346) and DL-77's merge-first save and conflict bar. Autosave is held for the document while edit mode is on, in every view of it.
- **Closing a tab with held edits** asks through SheetCenter: "Save your changes to <file>?" Save · Discard · Cancel. Quit saves (F-52).
- **Script-made text** can't be typed into: dotted outline and the tooltip.
- **K2:** a picked element's comment is kept in the file, `<!-- {>>@name date #c1: text<<} -->` on its own line before the element's start tag, shown in the review margin; @claude sends it on Post.
- **T1:** edits are untracked; unsaved text has a dotted `reviewAuthor2` underline.
- ⌥⌘E for Edit Page is still a [P] (Q-614).

Not in this slice: link and image attributes (ENH-363).
