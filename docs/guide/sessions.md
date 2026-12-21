# Sessions: every conversation, found

**A session is one conversation with Claude. Duo finds every one you've had on this Mac, and keeps it.**

## The problem

In a terminal, a conversation lives as long as its window. Close the window and it's out of sight: to get it back you have to remember which folder you started it in. Run six at once and you can't see which one has stopped to ask you something. And Claude Code deletes conversations after 30 days.

## In Duo

Claude Code calls each conversation a session, and so does Duo. Duo reads Claude Code's own records, so every session shows up, including ones you started in Terminal before you had Duo. Each has a title (Claude's, or your first words until Claude names it), when you last used it, and what it's doing right now.

Click a session to open it. If it isn't running, Duo picks it up where it left off. Duo also keeps its own copy of every session it lists, so Claude's 30-day cleanup never takes one.

![A project's session list: what needs you, what's open, then by when you last used it.](images/session-list.png)

*A project's sessions: what needs you first, then what's open, then by when you last used it. The shape on each row is its state (see [What needs you](what-needs-you.md)).*

## Chat and Terminal

Every Claude session can be shown two ways, and you switch with the **Terminal | Chat** pill on its tab. **Chat** is the session as a conversation; **Terminal** is Claude Code's own text window, always dark. They are the same session: switching sends nothing to it. A new install opens project sessions in Chat; Settings › New sessions open in changes that, and each session keeps its own once you switch it.

### Chat mode

If you'd rather read a session as a conversation, show it as **Chat**. Claude's replies show as formatted text with clickable links, the files it edits show as changes, and its questions and permission requests show as cards with buttons. It is still the same Claude Code underneath: your answers go to the terminal as the keys you'd press, nothing is ever answered for you, and anything chat mode doesn't recognise drops back to the terminal by itself. Click **Terminal** to go back. In the reply box, `/` lists Claude Code's commands, and `@` lists the project's files and folders as you type: pick one and it goes in as `@docs/plan.md`, so Claude reads it, as when you type `@` in the terminal. Chat mode needs Claude Code 2.1.152 or later.

### Copy, Rewind and Fork

Hover over a turn for its actions. **Copy** takes it as Markdown (a code block has its own Copy button too). **Rewind**, under your own messages, goes back to that point: Duo asks first whether to rewind the conversation only, or the files that turn changed as well. **Fork** opens a new session that carries on from there and leaves this one alone. Rewind and Fork wait until Claude finishes.

### Selecting and copying

A drag in chat runs on across lines, blocks and turns: from your message through Claude's heading, paragraph, table, list and into a code block. Double-click takes a word, triple-click a paragraph, ⇧-click extends the selection, and <kbd>⌘A</kbd> takes the whole reply. **Copy** (<kbd>⌘C</kbd>) gives clean text: a blank line between blocks and turns, list items with their markers, code fenced with its language, tables as Markdown rows, and inline code without its backticks. Right-click the selection, or a word, for **Look Up**. Tool output and diffs keep their own selection.

### Side questions

Type `/btw` and a question in the reply box to ask something on the side while Claude keeps working. The answer shows as a card where the reply box was; start typing to close it, and the **Side question · Show** line brings it back while Duo is running.

### When Duo shows the terminal by itself

Sometimes a chat session turns into the terminal on its own, with a bar above it saying why and a **Back to Chat** button. That happens when Claude Code puts up something chat can't show: a sign-in, a command with its own screen (`/usage`, `/config`), or a dialog from a Claude Code version chat hasn't been checked with. Nothing is lost: it is the same session, and the terminal is where you answer. Back to Chat returns when you're done. The bar's **Debug** button opens a report of what Duo saw, which you can copy or save into the project to send with a bug report. If Claude Code's hooks are silent or turned off (by your organisation's settings, for instance), the bar says so. Home's session opens in Chat too; Settings › Home opens in changes that.

![A session in chat mode: your message, then Claude's reply with a table, a list and a code block, and the reply box below.](images/chat-mode.png)

*Chat mode: Claude's reply as formatted text, beside the document it's working on.*

## Good to know

- **Settings › Model for sessions** picks the model (Opus, Sonnet or Haiku) for the sessions Duo starts or resumes. Left alone, Claude Code chooses as usual.
- Older sessions fold away under **Earlier**. Nothing is deleted unless you choose Delete Session….
- Archive a session you're done with: it leaves the lists but stays searchable, under **Archived**.
- A session can't run in two places. If it's open somewhere else (in Terminal, say), Duo tells you and offers to carry it on as a copy.
- Hover over a tab to close it. If Claude is in the middle of something, Duo asks first.

## For power users

Claude's transcripts are in `~/.claude/projects/`; Duo's copies are in `~/Library/Application Support/Duo/archive/`. `duo2 sessions` lists them and `duo2 session open <id>` opens one. Copy Link on any session gives a Markdown link like `[PRD v2 edits](duo2://session/…)`; clicking it in Duo opens the session. `duo2 session chat on|off` switches chat mode. `duo2 session new --remote-control` starts a session you can also open from the Claude app.

Next: [Projects](projects.md)
