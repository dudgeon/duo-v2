import Foundation

// Chat mode's screen reader (DL-118, F-104, F-106): reads Claude Code's TUI screen into a state
// chat mode can show. It has one job: which dialog is up, its verbatim option labels, the input
// box and the footer. Content (Markdown, tool calls) comes from hooks and the transcript, never
// from here. Anything it can't name is `unknown`, and unknown means the terminal (fallback).
// A port of the spike's `Spikes/chat-mode/screen.mjs`; the patterns live in a per-CLI-version
// signature table, so a TUI change is a new table, not new code.

/// The patterns that name each screen, for the Claude Code versions they were verified on.
public struct ChatSignatures: Sendable, Equatable {
    /// The CLI version the table was written against.
    public var version: String
    /// Every version a dialog-by-dialog run of the mock tour (`Spikes/chat-mode/tour.sh`) and the
    /// AskUserQuestion test (`asktest.sh`) passed on. Only these answer dialogs (fallback rule 3).
    public var verified: [String]
    /// A full-width rule; a named session writes its name into the input box's top rule (F-105).
    public var rule = #"^─{20,}(?: \S.*\S ─+)?$"#
    public var option = #"^\s*(❯)?\s*(\d+)\.\s(\[[ ✔]\]\s)?(.*)$"#
    public var optionsEnd = #"(?i)^\s*(ctrl\+g|Enter to|Esc to)"#
    public var planTitle = #"^\s*Ready to code\?"#
    public var planQuestion = #"Would you like to proceed\?"#
    /// The permission dialog's question. "Do you want to …?" (2.1.219 to 2.1.293); 2.1.295 adds "Allow this read
    /// outside the working directories?" (F-244), and its binary has "Allow external CLAUDE.md file imports?",
    /// "Trust this directory?", "Would you like to install …?". The dialog also needs numbered options and "Esc to cancel".
    public var permissionQuestion = #"^\s*(Do you want to|Allow|Trust|Would you like to) .*\?\s*$"#
    public var permissionCancel = #"(?i)Esc to cancel"#
    public var amend = #"(?i)Tab to amend"#
    /// Claude Code's folder trust question at the start of a session in a folder it hasn't trusted (2.1.284 to 2.1.311, F-444):
    /// "Accessing workspace:", the folder (wrapped at the terminal's width, one space in), "Quick safety check: …", and two
    /// unnumbered choices with "No, exit" first and selected.
    public var trustTitle = #"^\s*(?:Accessing workspace:|Trust this folder\?)\s*$"#
    /// 2.1.353 redraws it: "Trust this folder?", the folder, "Files here can run code without asking. Learn more: …", the
    /// same two choices (F-769).
    public var trustBodyStart = #"^\s*(?:Quick safety check:|Files here can run code)"#
    public var trustYes = "Yes, I trust this folder"
    public var trustNo = "No, exit"
    public var trustFooter = #"(?i)^\s*Enter to confirm · Esc to cancel"#
    public var reviewTitle = #"^Review your answers"#
    /// 2.1.337 drops the question: the page is its title, the answers and `1. Submit answers` (F-765).
    public var reviewQuestion = #"Ready to submit your answers\?"#
    public var reviewSubmit = #"^\s*(?:❯\s*)?1\.\sSubmit answers\s*$"#
    public var questionNav = #"(?i)^\s*(?:Enter to select · |↑/↓ to navigate · (?:←/→ to switch · )?(?:enter to (?:select|submit|confirm)|space to toggle)\b)"#
    public var busy = #"esc to interrupt"#
    public var modePlan = #"plan mode on"#
    public var modeAcceptEdits = #"accept edits on"#
    public var modeManual = #"manual mode on"#
    public var modeAuto = #"auto mode on"#
    public var modeBypass = #"bypass permissions on"#
    /// The spinner line above the input box: `✻ Sautéed for 2s`, `✻ 529 Overloaded · Retrying …` (`retrying` from 2.1.337, F-765).
    public var status = #"^[✻✽✶✳✢·*] \S"#
    /// A spinner still going: its verb ends in an ellipsis (`✻ Moseying… (12s · ↓ 102 tokens)`, `· Leavening… (1s · thinking)`),
    /// or the retry line. A finished one reads `✻ Cooked for 48s · done 8:49 AM`. The footer's `esc to interrupt` is cut short
    /// under about 58 columns (`· esc …`, both 2.1.284 and 2.1.316), so this is the busy sign a narrow pane still has (F-539).
    public var spinnerActive = #"^[✻✽✶✳✢·*] (?:\p{L}[\p{L}'’-]*…|.*[Rr]etrying)"#
    public var interrupted = #"Interrupted · What should Claude do instead\?"#
    /// The input box's placeholder (dim in the TUI; SwiftTerm doesn't expose cell attributes to a
    /// host, so it is named here, F-108). `Try "fix lint errors"`.
    public var inputPlaceholder = #"^Try ".*"$"#
    /// The free-text row's placeholder in AskUserQuestion.
    public var otherPlaceholder = #"^Type something(?: else)?\.?$"#
    /// The slash-command menu under the input.
    public var commandMenu = #"^\s{2}❯ /\S+\s{2,}"#
    /// `/model`'s and `/effort`'s screens (DL-143): a card in chat when both ends are on screen.
    public var modelTitle = #"^\s*Select model\s*$"#
    /// 2.1.337 reorders it: `↑/↓ to navigate · s to use this session only · Enter to save · Esc to cancel` (F-765).
    public var modelFooter = #"(?i)(?:Enter to set as default · s to use this session only|s to use this session only · Enter to save) · Esc to cancel"#
    public var effortTitle = #"^\s*Effort\s*$"#
    /// 2.1.219's footer has no `s for this session only`, and its slider has an `ultracode` stop (DL-168).
    /// 2.1.337: `←/→ to adjust · s to use this session only · Enter to save · Esc to cancel` (F-765).
    public var effortFooter = #"(?i)←/→ to adjust · (?:Enter to confirm(?: · s for this session only)?|s to use this session only · Enter to save) · Esc to cancel"#
    public var effortSessionOnly = #"s (?:for|to use) this session only"#
    /// The levels the slider's `low … max` row names; `ultracode` (2.1.219) and `Tab to toggle` (2.1.296) are not levels.
    public var effortLevels = ["low", "medium", "high", "xhigh", "max"]
    /// "Switch model?" and 2.1.219's "Change effort level?", asked after a pick on a session with history (DL-168).
    public var confirmTitle = #"^\s*(Switch model\?|Change effort level\?)\s*$"#
    /// The effort the TUI draws: `◐ medium · /effort` in the input box's top rule (2.1.296) or at the right end of the footer (2.1.219).
    public var effort = #"(\S) ([a-z]+) · /effort(?: ▔+)?\s*$"#
    /// `/btw`'s side-question panel (DL-344): drawn in the input box's place, its top the effort rule in `▔`, the
    /// question as an indented `/btw …` row (one per earlier side question too), and a footer ending `Esc to close`.
    public var sideRule = #"^▔{20,}(?: \S.*\S ▔*)?$"#
    /// 2.1.337 indents the panel by two cells where 2.1.323 used four (F-765).
    public var sideQuestion = #"^(?: {2}){1,2}/btw (.+)$"#
    public var sideFooter = #"(?i)^(?: {2}){1,2}(?:\S.* · )?Esc to close\s*$"#
    public var sideAnswering = #"^\s*\S\s+Answering…\s*$"#
    /// Chat about this, Next and Submit in a question.
    public var chatAbout = "Chat about this"
    /// A row of the `/` command menu: `  ❯ /add-dir      Add a new working directory`.
    public var commandRow = #"^\s{2}(❯ )?\s*(/[\w:.-]+)\s{2,}(\S.*)$"#
    /// 2.1.219 draws the menu under the input box, from column 0, and marks the selected row by colour only
    /// (which a host can't read, F-108): `/model      Set the AI model for Claude Code`.
    public var commandRowBelow = #"^(/[\w:.-]+)\s{2,}(\S.*)$"#
    /// Commands with a screen of their own: they open in the terminal (handoff `composer`). Each was
    /// run from chat on 2.1.292 (F-173); `/doctor` and `/statusline` are turns now, and `/agents`,
    /// `/mcp` and `/output-style` print a line.
    /// `/model` and `/effort` open as cards in chat instead (DL-143).
    public var terminalCommands: Set<String> = ["/help", "/config", "/permissions", "/resume", "/tasks", "/login", "/logout",
                                                "/hooks", "/memory", "/theme", "/status", "/terminal-setup", "/install-github-app",
                                                "/ide", "/export", "/rewind", "/plugin", "/usage", "/cost", "/release-notes", "/skills",
                                                "/fast", "/sandbox", "/scroll-speed", "/add-dir", "/powerup", "/workflows",
                                                "/autocompact", "/keybindings", "/mobile"]

    /// 2.1.291: every dialog verified with the mock tour and asktest (F-104, F-106) and with real
    /// turns under the CLI login (F-105).
    /// 2.1.292 and 2.1.293: the same screens; chat-live (AskUserQuestion at three sizes) and the dialog tour passed (F-175, F-176).
    /// 2.1.284, the work Mac's pinned version since 2026-10-28: the dialog tour and chat-live at four sizes, 60×53 among them (F-435).
    public static let v2_1_291 = ChatSignatures(version: "2.1.291", verified: ["2.1.284", "2.1.291", "2.1.292", "2.1.293"])

    public static let all: [ChatSignatures] = [.v2_1_291]

    /// How far a CLI version's dialogs are trusted (DL-145, DL-155): a verified version always;
    /// any other 2.1.x, newer (Claude Code updates about daily, C-49) or older (work Macs pin it
    /// months behind), while its dialogs read like the verified versions'; another major or minor,
    /// or an unknown one, never (its dialogs go to the terminal).
    public static func trust(for version: String?) -> ChatVersionTrust {
        guard let version, let v = ChatVersion(version) else { return .unverified }
        if all.contains(where: { $0.verified.contains(version) }) { return .verified }
        let family = all.flatMap(\.verified).compactMap(ChatVersion.init).map { Array($0.parts.prefix(2)) }
        return family.contains(Array(v.parts.prefix(2))) ? .newer : .unverified
    }

    /// The table for a CLI version: the newest at or below it (or the oldest), and whether this
    /// exact version was verified. An unverified version still renders; its dialogs go to the
    /// terminal (spike, fallback rule 3).
    public static func table(for version: String?) -> (table: ChatSignatures, verified: Bool) {
        guard let version, let v = ChatVersion(version) else { return (all.last!, false) }
        let fit = all.filter { (ChatVersion($0.version) ?? v) <= v }.last ?? all.first!
        return (fit, fit.verified.contains(version))
    }
}

/// DL-145: how a CLI version's dialogs are answered from chat.
public enum ChatVersionTrust: String, Sendable {
    /// Checked dialog by dialog (the tour, chat-live).
    case verified
    /// Another 2.1.x, newer or older (DL-155): trusted while its dialogs read like theirs.
    case newer
    /// Another major or minor version, or unknown: dialogs go to the terminal.
    case unverified
}

/// A dotted CLI version, comparable.
public struct ChatVersion: Comparable, Sendable, CustomStringConvertible {
    public let parts: [Int]
    public init?(_ s: String) {
        let p = s.split(separator: ".").map { Int($0.prefix { $0.isNumber }) }
        guard p.count >= 2, !p.contains(where: { $0 == nil }) else { return nil }
        parts = p.map { $0! }
    }
    public static func < (a: ChatVersion, b: ChatVersion) -> Bool {
        for i in 0..<max(a.parts.count, b.parts.count) {
            let x = i < a.parts.count ? a.parts[i] : 0, y = i < b.parts.count ? b.parts[i] : 0
            if x != y { return x < y }
        }
        return false
    }
    public var description: String { parts.map(String.init).joined(separator: ".") }

    /// Ctrl+G returns cleanly from the external editor from here (2.1.269 fixed a double draw):
    /// below it the composer pastes instead (spike, work Mac 2.1.219).
    public static let externalEditor = ChatVersion("2.1.269")!
    /// Hooks see the current plan on ExitPlanMode from here (2.1.285); below it the plan is read
    /// from `planFilePath`.
    public static let freshPlanInHook = ChatVersion("2.1.285")!
    /// MessageDisplay streams the reply (2.1.152).
    public static let messageDisplay = ChatVersion("2.1.152")!
}

/// The Claude Code mode the footer names.
public enum ChatPermissionMode: String, Sendable, Equatable {
    case manual, acceptEdits = "accept-edits", plan, auto, bypass

    /// The chip's words, as the TUI's footer says them (composer board).
    public var chip: String {
        switch self {
        case .manual: "manual mode"
        case .acceptEdits: "accept edits on"
        case .plan: "plan mode on"
        case .auto: "auto mode on"
        case .bypass: "bypass permissions on"
        }
    }
}

/// The effort the TUI shows, glyph and word: `◐ medium`.
public struct ChatEffort: Sendable, Equatable {
    public var glyph: String
    public var word: String
    public init(glyph: String, word: String) { self.glyph = glyph; self.word = word }
    public var text: String { glyph.isEmpty ? word : glyph + " " + word }
}

/// `/model` or `/effort` as its screen draws it (DL-143), or the question that follows a pick
/// (`confirm`, DL-168). Every word is Claude Code's own.
public struct ChatPicker: Sendable, Equatable {
    public enum Kind: String, Sendable { case model, effort, confirm }
    public struct Row: Sendable, Equatable {
        public var n: Int
        public var name: String
        public var note: String
        /// The TUI's ❯.
        public var cursor: Bool
        /// The TUI's ✔: the one in use.
        public var selected: Bool
    }
    public var kind: Kind
    public var description = ""
    public var rows: [Row] = []
    /// Lines under the list (`○ Effort not supported for Haiku`).
    public var footnotes: [String] = []
    /// `/effort`: its levels, the ▲'s, and the words at either end.
    public var levels: [String] = []
    public var level: Int?
    public var ends: (String, String)?
    /// `/effort`: the footer offers `s for this session only` (2.1.219's doesn't).
    public var sessionOnly = true
    /// `confirm`: the question ("Switch model?"), its first line, and the rest as the screen wraps it.
    public var title = ""
    public var heading = ""

    public init(kind: Kind) { self.kind = kind }

    public var cursor: Int? { rows.firstIndex { $0.cursor } }

    public static func == (a: ChatPicker, b: ChatPicker) -> Bool {
        a.kind == b.kind && a.description == b.description && a.rows == b.rows && a.footnotes == b.footnotes && a.levels == b.levels
            && a.level == b.level && a.ends?.0 == b.ends?.0 && a.ends?.1 == b.ends?.1 && a.sessionOnly == b.sessionOnly
            && a.title == b.title && a.heading == b.heading
    }
}

/// `/btw`'s side-question panel as its screen draws it (DL-344): the question, the answer's words as wrapped paragraphs,
/// and which keys its footer offers.
public struct ChatSide: Sendable, Equatable {
    public var question: String
    /// Side questions this session's panel lists (earlier ones first); 1 when it shows only this one.
    public var history = 1
    public var answering = false
    /// The answer as the screen shows it, paragraphs apart by a blank line (Claude Code drops Markdown's marks).
    public var answer = ""
    public var canCopy = false, canFork = false, canScroll = false, canBrowse = false, canClear = false

    public init(question: String) { self.question = question }

    /// Claude Code's own words when the side query failed or came back empty.
    public var noAnswer: Bool { answer.hasPrefix("(No answer available") }
}

/// One row of a dialog, in screen order.
public struct ChatScreenRow: Sendable, Equatable {
    public enum Kind: String, Sendable { case option, other, next, submit, chat }
    public var kind: Kind
    public var n: Int?
    public var label: String
    public var cursor: Bool
    /// Multi-select tick, when the row has a box.
    public var checked: Bool?
    /// A revisited single-select marks its answer with a trailing ✔.
    public var selected = false
    /// Description lines under the label.
    public var note = ""
    /// The free-text row's typed text (empty while it shows its placeholder).
    public var value: String?
}

/// What the screen shows, read.
public struct ChatScreen: Sendable, Equatable {
    public enum Kind: String, Sendable {
        case starting, idle, busy, permission, plan, question, questionReview = "question-review", picker, trust, unknown
        /// `/btw`'s panel as read; the session keeps the busy or idle underneath it and holds the panel in `side` (DL-344).
        case side
        /// Chat mode can draw this (or it is about to settle): no fallback.
        public var known: Bool { self != .unknown }
    }
    public var kind: Kind
    /// What an answer is checked against right before its keys go (F-104).
    public var sig: String
    public var title: String?
    /// The permission dialog's heading: "Bash command", "Edit file".
    public var kindLabel: String?
    public var body: String?
    public var rows: [ChatScreenRow] = []
    public var amend = false
    public var mode: ChatPermissionMode?
    /// The input box's text, idle or busy; nil when there's no input box.
    public var input: String?
    /// The spinner or retry line.
    public var status: String?
    public var interrupted = false
    public var menu = false
    // AskUserQuestion.
    public var tabs: [(done: Bool, label: String)] = []
    public var question: String?
    public var multi = false
    public var preview = false
    public var notes: String?
    public var answers: String?
    public var why: String?
    /// The `/` menu Claude Code shows under what's typed, with its own descriptions.
    public var commands: [(name: String, description: String, selected: Bool)] = []
    /// `/model` or `/effort` (DL-143).
    public var picker: ChatPicker?
    /// The effort the TUI draws on an idle or busy screen; nil when it draws none (DL-168).
    public var effort: ChatEffort?
    /// `/btw`'s side-question panel, when it is up (DL-344).
    public var side: ChatSide?

    public var options: [ChatScreenRow] { rows.filter { $0.kind == .option } }
    public var other: ChatScreenRow? { rows.first { $0.kind == .other } }
    public var cursor: Int { rows.firstIndex { $0.cursor } ?? -1 }

    public init(kind: Kind, sig: String) { self.kind = kind; self.sig = sig }

    public static let starting = ChatScreen(kind: .starting, sig: "starting")

    /// Whether a status line is Claude Code's retry line: "Retrying in …", and "retrying in …" from 2.1.337.
    public static func isRetry(_ status: String?) -> Bool { status?.range(of: "retrying", options: .caseInsensitive) != nil }

    public static func == (a: ChatScreen, b: ChatScreen) -> Bool {
        a.kind == b.kind && a.sig == b.sig && a.title == b.title && a.kindLabel == b.kindLabel && a.body == b.body && a.rows == b.rows
            && a.amend == b.amend && a.mode == b.mode && a.input == b.input && a.status == b.status && a.interrupted == b.interrupted
            && a.menu == b.menu && a.tabs.map(\.label) == b.tabs.map(\.label) && a.tabs.map(\.done) == b.tabs.map(\.done)
            && a.question == b.question && a.multi == b.multi && a.preview == b.preview && a.notes == b.notes && a.answers == b.answers
            && a.commands.map(\.name) == b.commands.map(\.name) && a.commands.map(\.selected) == b.commands.map(\.selected)
            && a.picker == b.picker && a.effort == b.effort && a.side == b.side
    }
}

/// Regular expressions, compiled once.
final class ChatRegex: @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [String: NSRegularExpression] = [:]

    static func get(_ p: String) -> NSRegularExpression {
        lock.lock(); defer { lock.unlock() }
        if let r = cache[p] { return r }
        let r = try! NSRegularExpression(pattern: p, options: [.anchorsMatchLines])
        cache[p] = r
        return r
    }
}

extension String {
    /// The pattern's captures in this string (group 0 first), or nil when it doesn't match.
    func chatMatch(_ pattern: String) -> [String?]? {
        let r = ChatRegex.get(pattern)
        let ns = self as NSString
        guard let m = r.firstMatch(in: self, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (0..<m.numberOfRanges).map { i in m.range(at: i).location == NSNotFound ? nil : ns.substring(with: m.range(at: i)) }
    }
    func chatIs(_ pattern: String) -> Bool { chatMatch(pattern) != nil }
    var chatTrimEnd: String { replacingOccurrences(of: #"\s+$"#, with: "", options: .regularExpression) }
    var chatTrim: String { trimmingCharacters(in: .whitespaces) }
    /// Whitespace runs folded to one space, trimmed: how labels and questions are compared.
    var chatNorm: String { replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces) }
}

/// Reads a screen (its visible rows, as text) with a signature table.
public enum ChatScreenReader {
    public static func read(_ text: String, cols: Int? = nil, table: ChatSignatures = .v2_1_291) -> ChatScreen {
        read(lines: text.components(separatedBy: "\n"), cols: cols, table: table)
    }

    public static func read(lines raw: [String], cols: Int? = nil, table s: ChatSignatures = .v2_1_291) -> ChatScreen {
        // A cell the TUI skipped over with a cursor move reads as NUL from a raw buffer; it's a space.
        let t = raw.map { $0.replacingOccurrences(of: "\u{0}", with: " ").chatTrimEnd }
        // Nothing drawn yet (a session loading its transcript, a redraw's first frame): still
        // starting, never a reason to fall back, which since DL-154 would stick.
        if t.allSatisfy({ $0.chatTrim.isEmpty }) { return .starting }
        let width = cols ?? max(t.map(\.count).max() ?? 0, 1)
        let rules = t.indices.filter { t[$0].chatTrim.chatIs(s.rule) }
        // The footer sits under the input box, which is not always at the bottom of the screen. Its mode
        // and busy rows are found by content, not at a fixed offset: Claude Code 2.1.287+ draws each
        // mod's `⚠ <mod>: <text>` status line between the box and the mode row (C-78, F-281).
        // Rows that are not the footer's own are left out: those status lines (any text, but always
        // the `⚠` prefix), and the `/` menu 2.1.219 and 2.1.296's inline renderer draw below the box
        // (`/plan   plan mode…`, `  ❯ /plan   plan mode…` and its wrapped rows). Of the
        // rest, the last row that matches wins: the mode row is the bottom of the screen's chrome.
        let below = rules.last.map { Array(t[min($0 + 1, t.count)...]) } ?? Array(t.suffix(3))
        // A menu row's description wraps onto deeper-indented rows (F-284): those are the menu's too.
        var inMenu = false
        let footerRows = below.filter { r in
            if r.chatIs(s.commandRowBelow) || r.chatIs(s.commandRow) { inMenu = true; return false }
            if inMenu, r.hasPrefix("    "), !r.chatTrim.isEmpty { return false }
            inMenu = false
            return !r.chatTrim.hasPrefix("⚠")
        }
        let mode: ChatPermissionMode? = footerRows.reversed().lazy.compactMap { row -> ChatPermissionMode? in
            row.chatIs(s.modePlan) ? .plan : row.chatIs(s.modeAcceptEdits) ? .acceptEdits : row.chatIs(s.modeManual) ? .manual
                : row.chatIs(s.modeAuto) ? .auto : row.chatIs(s.modeBypass) ? .bypass : nil
        }.first
        // The input box: the last two full-width rules with "❯ " between them.
        var input: String?
        if rules.count >= 2 {
            let a = rules[rules.count - 2], b = rules[rules.count - 1]
            if b > a, a + 1 < t.count, t[a + 1].hasPrefix("❯") {
                let text = t[(a + 1)..<b].enumerated().map { i, l in
                    i == 0 ? l.replacingOccurrences(of: #"^❯\s?"#, with: "", options: .regularExpression)
                           : l.replacingOccurrences(of: #"^  "#, with: "", options: .regularExpression)
                }.joined(separator: "\n").chatTrimEnd
                input = text.chatIs(s.inputPlaceholder) && !text.contains("\n") ? "" : text
            }
        }
        let busy = footerRows.contains { $0.chatIs(s.busy) }
        // Drawn for a few seconds after a start or a change (both versions), and in the rule over a dialog (2.1.296).
        let effort = t.last { $0.chatIs(s.effort) }.flatMap { $0.chatMatch(s.effort) }.map { ChatEffort(glyph: $0[1] ?? "", word: $0[2] ?? "") }
        func find(_ p: String) -> Int { t.firstIndex { $0.chatIs(p) } ?? -1 }

        // The folder trust question (F-444): the folder, and the two choices with their cursor.
        if let r = trust(t, s) { return r }
        // Plan approval.
        let ready = find(s.planTitle), proceed = find(s.planQuestion)
        if ready >= 0, proceed > ready {
            var r = ChatScreen(kind: .plan, sig: "plan:" + t[proceed].chatTrim)
            r.title = "Ready to code?"
            r.body = t[proceed].chatTrim
            r.rows = options(t, from: proceed + 1, to: t.count, cols: width, s)
            r.mode = mode
            return r
        }
        // Permission: "Do you want to …?" with numbered options and "Esc to cancel".
        let dw = find(s.permissionQuestion)
        if dw >= 0, find(s.permissionCancel) > dw {
            let top = rules.filter { $0 < dw }.last ?? 0
            let head = t[min(top + 1, dw)..<dw].filter { !$0.chatTrim.isEmpty && !$0.chatTrim.chatIs(#"^╌+$"#) }
            let opts = options(t, from: dw + 1, to: t.count, cols: width, s)
            if opts.isEmpty { var u = ChatScreen(kind: .unknown, sig: "unknown"); u.why = "a question with no options"; return u }
            var r = ChatScreen(kind: .permission, sig: "perm:" + t[dw].chatTrim)
            r.title = t[dw].chatTrim
            r.kindLabel = head.first?.chatTrim
            r.body = head.dropFirst().map { $0.hasPrefix(" ") ? String($0.dropFirst()) : $0 }.joined(separator: "\n")
            r.rows = opts
            r.amend = t.joined(separator: " ").chatIs(s.amend)
            r.mode = mode
            return r
        }
        // AskUserQuestion's review page.
        // 2.1.340+ has no title: the page opens with the tab strip (`Ask  Platforms ✔   Timing ✔   Submit`, F-767).
        let review = find(s.reviewTitle) >= 0 ? find(s.reviewTitle) : tabsLine(t) ?? -1, asked = find(s.reviewQuestion)
        let first = review >= 0 ? t.indices.first { $0 > review && t[$0].chatIs(s.reviewSubmit) } : nil
        let submit = asked > review ? asked : first ?? -1
        if review >= 0, submit > review {
            var r = ChatScreen(kind: .questionReview, sig: "review")
            r.tabs = tabs(tabsLine(t).map { t[$0] } ?? "")
            r.rows = options(t, from: first ?? submit + 1, to: t.count, cols: width, s)
            r.answers = t[(review + 1)..<submit].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            return r
        }
        let nav = find(s.questionNav)
        if nav >= 0 { return question(t, nav: nav, s) }
        if input == nil, let side = side(t, s) {
            var r = ChatScreen(kind: .side, sig: "side")
            r.side = side
            r.effort = effort
            return r
        }
        if let p = picker(t, s) {
            var r = ChatScreen(kind: .picker, sig: "picker:" + p.kind.rawValue)
            r.picker = p
            r.effort = effort
            return r
        }
        if let input {
            var r = ChatScreen(kind: busy ? .busy : .idle, sig: "input")
            r.input = input
            r.mode = mode
            r.effort = effort
            let above = rules.count >= 2 ? Array(t[0..<rules[rules.count - 2]]) : []
            r.status = above.reversed().first { $0.chatIs(s.status) }?.chatTrim
            // Busy while the spinner is going, even when the footer's `esc to interrupt` doesn't fit (F-539).
            if !busy, r.status?.chatIs(s.spinnerActive) == true { r.kind = .busy }
            // "Interrupted · What should Claude do instead?" under the last reply, with nothing after it.
            if let i = above.lastIndex(where: { $0.chatIs(s.interrupted) }) {
                r.interrupted = !above[(i + 1)...].contains { $0.hasPrefix("❯") || $0.hasPrefix("⏺") }
            }
            r.menu = t.contains { $0.chatIs(s.commandMenu) }
            // The menu is drawn in one of three places (F-284): under the box indented with a `❯` on the
            // selected row (2.1.296's inline renderer, `tui: default`), under it from column 0 (2.1.219),
            // or above it indented (the fullscreen renderer, 2.1.292+). Under the box comes first: only the
            // menu and the footer are there. Above it, only the block touching the box's top rule is the
            // menu; a `/`-shaped line further up is the transcript's.
            if rules.count >= 2 {
                typealias Command = (name: String, description: String, selected: Bool)
                func row(_ l: String) -> Command? {
                    l.chatMatch(s.commandRow).map { m in (m[2] ?? "", (m[3] ?? "").chatTrim, m[1] != nil) }
                        ?? l.chatMatch(s.commandRowBelow).map { m in (m[1] ?? "", (m[2] ?? "").chatTrim, false) }
                }
                r.commands = t[(rules[rules.count - 1] + 1)...].compactMap(row)
                if r.commands.isEmpty {
                    var above: [Command] = []
                    for l in t[0..<rules[rules.count - 2]].reversed() {
                        if let c = l.chatMatch(s.commandRow).map({ m in (m[2] ?? "", (m[3] ?? "").chatTrim, m[1] != nil) }) { above.append(c) }
                        else if !l.hasPrefix("    ") || l.chatTrim.isEmpty { break }   // not a wrapped description: the menu's top
                    }
                    r.commands = above.reversed()
                }
            }
            return r
        }
        return ChatScreen(kind: .unknown, sig: "unknown")
    }

    /// `/btw`'s panel (DL-344), else nil: a `▔` rule, one or more indented `/btw …` rows, the answer, and the footer.
    static func side(_ t: [String], _ s: ChatSignatures) -> ChatSide? {
        guard let foot = t.lastIndex(where: { $0.chatIs(s.sideFooter) }),
              let top = t[..<foot].lastIndex(where: { $0.chatIs(s.sideRule) }) else { return nil }
        let body = Array(t[(top + 1)..<foot])
        var questions: [String] = []
        var i = 0, indent = 4
        while i < body.count, body[i].chatTrim.isEmpty { i += 1 }   // the panel's top margin
        while i < body.count, let m = body[i].chatMatch(s.sideQuestion) { indent = body[i].prefix { $0 == " " }.count; questions.append((m[1] ?? "").chatTrim); i += 1 }
        guard let last = questions.last else { return nil }
        var r = ChatSide(question: last)
        r.history = questions.count
        // The answer sits two cells in from its question.
        var rest = body[i...].map { $0.replacingOccurrences(of: "^ {\(indent + 2)}", with: "", options: .regularExpression) }
        while rest.first?.chatTrim.isEmpty == true { rest.removeFirst() }
        while rest.last?.chatTrim.isEmpty == true { rest.removeLast() }
        r.answering = rest.first?.chatIs(s.sideAnswering) == true
        if !r.answering {
            var paras: [String] = [], cur: [String] = []
            for l in rest {
                if l.chatTrim.isEmpty { if !cur.isEmpty { paras.append(cur.joined(separator: " ")); cur = [] } } else { cur.append(l.chatTrim) }
            }
            if !cur.isEmpty { paras.append(cur.joined(separator: " ")) }
            r.answer = paras.joined(separator: "\n\n")
        }
        let f = t[foot]
        r.canCopy = f.contains("c to copy"); r.canFork = f.contains("f to fork"); r.canScroll = f.contains("↑/↓ to scroll")
        r.canBrowse = f.contains("⇧←/→ to browse"); r.canClear = f.contains("x to clear history")
        return r
    }

    /// "Accessing workspace:" with its folder and both choices on screen, else nil. `title` is the folder as drawn,
    /// its wrapped rows joined; `rows` the two choices in screen order.
    static func trust(_ t: [String], _ s: ChatSignatures) -> ChatScreen? {
        guard let top = t.lastIndex(where: { $0.chatIs(s.trustTitle) }),
              let body = t.indices.first(where: { $0 > top && t[$0].chatIs(s.trustBodyStart) }),
              let foot = t.indices.first(where: { $0 > body && t[$0].chatIs(s.trustFooter) }) else { return nil }
        let path = t[(top + 1)..<body].map(\.chatTrim).joined()
        var rows: [ChatScreenRow] = []
        for l in t[(body + 1)..<foot] {
            guard let m = l.chatMatch(#"^\s*(❯)?\s*(\S.*?)\s*$"#), let label = m[2], label == s.trustYes || label == s.trustNo else { continue }
            rows.append(ChatScreenRow(kind: .option, n: rows.count + 1, label: label, cursor: m[1] != nil))
        }
        var r = ChatScreen(kind: .trust, sig: "trust:" + path)
        r.title = path
        r.rows = rows
        return r
    }

    /// A row as the terminal shows it at `cols` cells: anything past the width is cut. A wide glyph takes two cells
    /// (SwiftTerm skips its continuation cell in the text), so it is counted as two (F-449).
    public static func clip(_ row: String, cols: Int) -> String {
        guard cols > 0, row.count > cols / 2 else { return row }
        var used = 0, end = row.startIndex
        for i in row.indices {
            let w = cellWidth(row[i])
            if used + w > cols { break }
            used += w
            end = row.index(after: i)
        }
        return String(row[..<end])
    }

    /// East Asian wide and emoji-presentation glyphs take two cells; the rest one (wcwidth(3) needs a locale Duo doesn't set).
    static func cellWidth(_ c: Character) -> Int {
        guard let u = c.unicodeScalars.first else { return 1 }
        let v = u.value
        if v < 0x1100 { return 1 }
        if c.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation }) { return 2 }
        let wide: [ClosedRange<UInt32>] = [0x1100...0x115F, 0x2E80...0x303E, 0x3041...0x33FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xA000...0xA4CF,
                                           0xAC00...0xD7A3, 0xF900...0xFAFF, 0xFE30...0xFE4F, 0xFF00...0xFF60, 0xFFE0...0xFFE6, 0x20000...0x3FFFD]
        return wide.contains { $0.contains(v) } ? 2 : 1
    }

    /// Whether two folder paths are the same once the screen's wrapping is taken out (it breaks a long path anywhere).
    public static func samePath(_ a: String, _ b: String) -> Bool {
        let squash = { (x: String) in x.filter { !$0.isWhitespace } }
        return !a.isEmpty && squash(a) == squash(b)
    }

    /// A dialog read whole by the signatures (DL-145): what a newer CLI's dialog must be before chat
    /// answers it. Options numbered 1…n, one cursor, and the parts each kind has.
    public static func wellFormed(_ s: ChatScreen) -> Bool {
        func numbered(_ ns: [Int?]) -> Bool { !ns.isEmpty && ns == Array(1...ns.count).map(Optional.some) }
        switch s.kind {
        case .permission:
            return numbered(s.options.map(\.n)) && s.rows.filter(\.cursor).count == 1 && s.title?.isEmpty == false
        case .plan:
            return numbered(s.options.map(\.n)) && s.rows.filter(\.cursor).count == 1
        case .questionReview:
            return numbered(s.options.map(\.n)) && s.rows.filter(\.cursor).count == 1
        case .question:
            return numbered(s.rows.map(\.n).filter { $0 != nil }) && s.question?.isEmpty == false && s.rows.filter(\.cursor).count == 1
        case .trust:
            return s.rows.count == 2 && Set(s.rows.map(\.label)).count == 2 && s.rows.filter(\.cursor).count == 1 && s.title?.isEmpty == false
        case .picker:
            guard let p = s.picker else { return false }
            switch p.kind {
            case .model: return numbered(p.rows.map { Optional($0.n) }) && p.rows.filter(\.cursor).count == 1
            case .effort: return p.levels.count >= 2 && p.level != nil
            case .confirm: return numbered(p.rows.map { Optional($0.n) }) && p.rows.count >= 2 && p.rows.filter(\.cursor).count == 1 && !p.heading.isEmpty
            }
        default:
            return true
        }
    }

    /// `/model`'s list or `/effort`'s slider, when its title and its footer are both on screen.
    static func picker(_ t: [String], _ s: ChatSignatures) -> ChatPicker? {
        if let top = t.lastIndex(where: { $0.chatIs(s.confirmTitle) }), let p = confirm(t, top: top, s) { return p }
        if let top = t.lastIndex(where: { $0.chatIs(s.modelTitle) }), let end = t.indices.last(where: { $0 > top && t[$0].chatIs(s.modelFooter) }) {
            var p = ChatPicker(kind: .model)
            var description: [String] = []
            for l in t[(top + 1)..<end] {
                let x = l.chatTrim
                if x.isEmpty { continue }
                if let m = l.chatMatch(#"^\s*(❯)?\s*(\d+)\.\s(.*)$"#) {
                    let rest = (m[3] ?? "").chatTrimEnd
                    let parts = rest.components(separatedBy: "  ").filter { !$0.chatTrim.isEmpty }
                    var name = parts.first?.chatTrim ?? rest
                    let selected = name.hasSuffix(" ✔") || name.hasSuffix("✔")
                    if selected { name = name.replacingOccurrences(of: #"\s*✔$"#, with: "", options: .regularExpression) }
                    p.rows.append(ChatPicker.Row(n: Int(m[2] ?? "") ?? p.rows.count + 1, name: name,
                                                 note: parts.dropFirst().map(\.chatTrim).joined(separator: " "), cursor: m[1] != nil, selected: selected))
                } else if p.rows.isEmpty {
                    description.append(x)
                } else if l.hasPrefix("        ") || l.prefix(while: { $0 == " " }).count > 10 {
                    p.rows[p.rows.count - 1].note += (p.rows[p.rows.count - 1].note.isEmpty ? "" : " ") + x   // a wrapped description
                } else {
                    p.footnotes.append(x)
                }
            }
            p.description = description.joined(separator: " ")
            return p.rows.isEmpty ? nil : p
        }
        if let top = t.lastIndex(where: { $0.chatIs(s.effortTitle) }), let end = t.indices.last(where: { $0 > top && t[$0].chatIs(s.effortFooter) }) {
            var p = ChatPicker(kind: .effort)
            let lines = Array(t[(top + 1)..<end])
            // The row of level names: 2.1.219 puts `xhigh + workflows` under its `ultracode` stop, 2.1.296 `Tab to toggle` beside max.
            guard let marker = lines.first(where: { $0.contains("▲") }), let labels = lines.first(where: { $0.chatIs(#"\blow\b.*\bmedium\b"#) }) else { return nil }
            p.sessionOnly = t[end].chatIs(s.effortSessionOnly)
            if let ends = lines.first(where: { !$0.chatTrim.isEmpty && !$0.contains("▲") && $0 != labels })?.split(separator: " ", omittingEmptySubsequences: true), ends.count == 2 {
                p.ends = (String(ends[0]), String(ends[1]))
            }
            // Each level's centre column; the ▲'s column picks the nearest.
            let at = marker.distance(from: marker.startIndex, to: marker.firstIndex(of: "▲")!)
            var col = 0, best = Int.max
            for word in labels.split(separator: " ", omittingEmptySubsequences: false) {
                if !word.isEmpty, s.effortLevels.contains(String(word)) {
                    let centre = col + word.count / 2
                    if abs(centre - at) < best { best = abs(centre - at); p.level = p.levels.count }
                    p.levels.append(String(word))
                }
                col += word.count + 1
            }
            return p.levels.isEmpty ? nil : p
        }
        return nil
    }

    /// "Switch model?": its first line, the lines wrapped under it, and the numbered answers; the TUI's ❯ is a default, not a choice.
    static func confirm(_ t: [String], top: Int, _ s: ChatSignatures) -> ChatPicker? {
        var p = ChatPicker(kind: .confirm)
        p.title = t[top].chatTrim
        var body: [String] = []
        for l in t[(top + 1)...] {
            let x = l.chatTrim
            if x.isEmpty { continue }
            if let m = l.chatMatch(s.option) {
                p.rows.append(ChatPicker.Row(n: Int(m[2] ?? "") ?? p.rows.count + 1, name: (m[4] ?? "").chatTrim, note: "", cursor: m[1] != nil, selected: false))
            } else if p.rows.isEmpty {
                body.append(x)
            } else { break }
        }
        guard !p.rows.isEmpty, !body.isEmpty else { return nil }
        p.heading = body[0]
        p.description = body.dropFirst().joined(separator: " ")
        return p
    }

    /// Numbered options from `from`, with wrapped labels joined and description lines kept as notes.
    static func options(_ t: [String], from: Int, to: Int, cols: Int, _ s: ChatSignatures) -> [ChatScreenRow] {
        var out: [ChatScreenRow] = []
        guard from < to else { return out }
        for i in from..<to {
            if t[i].chatIs(s.optionsEnd) { break }
            if let m = t[i].chatMatch(s.option) {
                out.append(ChatScreenRow(kind: .option, n: Int(m[2] ?? ""), label: (m[4] ?? "").chatTrim, cursor: m[1] != nil,
                                         checked: m[3].map { $0.contains("✔") }))
            } else if !out.isEmpty, !t[i].chatTrim.isEmpty, !t[i].chatTrim.chatIs(#"(?i)^(Enter to|Esc to|ctrl\+g|─|╌)"#) {
                // A label wrapped at the edge continues it; anything else under a label is its note.
                if t[i - 1].count >= cols - 4, out[out.count - 1].note.isEmpty {
                    out[out.count - 1].label += " " + t[i].chatTrim
                } else {
                    out[out.count - 1].note += (out[out.count - 1].note.isEmpty ? "" : " ") + t[i].chatTrim
                }
            }
        }
        return out
    }

    /// The line of the question's tab strip: `←  ☐ Platforms  ☒ Timing  ✔ Submit  →`, or from 2.1.340 `Ask  Platforms ✔   Timing   Submit`
    /// and `Ask · Colour` for a single question (F-767). The last such line, so an `Ask` in the feed above can't be taken for it.
    static func tabsLine(_ t: [String]) -> Int? {
        t.lastIndex { $0.contains("☐") || $0.contains("☒") || $0.chatIs(#"^\s*Ask(?: · |\s{2,})\S"#) }
    }

    /// The question strip: `←  ☐ Platforms  ☒ Timing  ✔ Submit  →`, or `Ask  Platforms ✔   Timing   Submit` (2.1.340).
    static func tabs(_ strip: String) -> [(done: Bool, label: String)] {
        if !strip.contains("☐"), !strip.contains("☒"), strip.chatIs(#"^\s*Ask(?: · |\s{2,})\S"#) {
            let body = strip.chatTrim.dropFirst(3).replacingOccurrences(of: #"^\s*·\s*"#, with: "", options: .regularExpression)
            return body.components(separatedBy: "  ").map(\.chatTrim).filter { !$0.isEmpty }.map {
                $0.hasSuffix("✔") ? (true, String($0.dropLast()).chatTrim) : (false, $0)
            }
        }
        let r = ChatRegex.get(#"(☐|☒|✔)\s([^☐☒✔→]+?)(?=\s{2}|\s*→|$)"#)
        let ns = strip as NSString
        return r.matches(in: strip, range: NSRange(location: 0, length: ns.length)).map {
            (ns.substring(with: $0.range(at: 1)) != "☐", ns.substring(with: $0.range(at: 2)).chatTrim)
        }
    }

    // AskUserQuestion (F-106). Every row in screen order, so answers can steer the cursor row by row:
    //   option  a choice ("1. Postgres", "1. [✔] Lint"; a chosen answer on a revisited question ends " ✔")
    //   other   the free-text row ("Type something." until typed into; typing ticks it on multi-select)
    //   next / submit   the unnumbered row under a multi-select list
    //   chat    "Chat about this", below the rule (numbered, or not in the preview layout)
    // The preview layout draws the focused option's preview in a box to the right of the list, has
    // no free-text row, and takes notes with "n".
    static func isOptionRow(_ line: String, n: Int?, have: [Int], column: inout Int?) -> Bool {
        guard let n, n == (have.last ?? 0) + 1 else { return false }
        let at = line.prefix { !$0.isNumber }.count   // the number's column: only spaces and ❯ come before it
        if let c = column { return at == c }
        column = at
        return true
    }

    static func question(_ t: [String], nav: Int, _ s: ChatSignatures) -> ChatScreen {
        let tabsAt = tabsLine(Array(t[0..<nav])) ?? -1
        var r = ChatScreen(kind: .question, sig: "")
        r.tabs = tabsAt >= 0 ? tabs(t[tabsAt]) : []
        var qlines: [String] = []
        var afterRule = false
        let widest = t.map(\.count).max() ?? 0
        let box = #"(?<=\S)\s{2,}(?=[┌│└├])"#   // ├ is the clipped preview's "✂ n lines hidden" row; 2.1.340 draws the question with a `│` bar at its left edge (F-767), so a box needs text before it
        func left(_ l: String) -> String {
            guard let m = ChatRegex.get(box).firstMatch(in: l, range: NSRange(location: 0, length: (l as NSString).length)) else { return l }
            return (l as NSString).substring(to: m.range.location)
        }
        var optionColumn: Int?
        var i = tabsAt + 1
        while i < nav {
            defer { i += 1 }
            let raw = t[i]
            if raw.chatTrim.isEmpty { continue }
            if raw.chatTrim.chatIs(#"^─{20,}"#) { afterRule = true; continue }
            if let nm = raw.chatMatch(#"Notes: (.*)$"#) {
                let n = (nm[1] ?? "").chatTrim
                r.notes = n.chatIs(#"^(press n to add notes|Add notes on this design…)$"#) ? "" : n
                continue
            }
            if raw.chatIs(box) { r.preview = true }
            let l = left(raw)
            // An option row is at the option column (the first row's number; the ❯ cursor sits two columns
            // left of it) and counts up from 1 with no gap. A numbered line in an option's description is
            // indented deeper or breaks the count, so it is a note (F-243).
            if let m = l.chatMatch(#"^\s*(❯)?\s*(\d+)\.\s(\[([ ✔])\]\s)?(.*?)\s*$"#),
               isOptionRow(l, n: Int(m[2] ?? ""), have: r.rows.filter { $0.n != nil }.compactMap(\.n), column: &optionColumn) {
                var label = m[5] ?? "", selected = false
                if label.hasSuffix(" ✔") { selected = true; label = String(label.dropLast(2)) }
                r.rows.append(ChatScreenRow(kind: afterRule && label == s.chatAbout ? .chat : .option, n: Int(m[2] ?? ""), label: label,
                                            cursor: m[1] != nil, checked: m[3] == nil ? nil : m[4] == "✔", selected: selected))
                continue
            }
            if let m = l.chatMatch(#"^\s*(❯)?\s+(Next|Submit)\s*$"#), !r.rows.isEmpty {
                r.rows.append(ChatScreenRow(kind: m[2] == "Next" ? .next : .submit, label: m[2] ?? "", cursor: m[1] != nil))
                continue
            }
            if let m = l.chatMatch(#"^\s*(❯)?\s*Chat about this\s*$"#) {
                r.rows.append(ChatScreenRow(kind: .chat, label: s.chatAbout, cursor: m[1] != nil))
                continue
            }
            guard !r.rows.isEmpty else {
                qlines.append(l.chatTrim.replacingOccurrences(of: #"^│\s?"#, with: "", options: .regularExpression))   // the question, possibly wrapped
                continue
            }
            let last = r.rows.count - 1
            if r.rows[last].kind == .option, !l.chatTrim.isEmpty {
                if r.rows[last].note.isEmpty, t[i - 1].count >= widest - 4 { r.rows[last].label += " " + l.chatTrim }   // wrapped at the edge
                else { r.rows[last].note += (r.rows[last].note.isEmpty ? "" : " ") + l.chatTrim }
            }
        }
        // The free-text row is the last numbered row above "Chat about this" (not in the preview layout).
        if !r.preview, r.rows.count > 1 {
            let chatAt = r.rows.firstIndex { $0.kind == .chat } ?? r.rows.count
            if let o = r.rows[0..<chatAt].lastIndex(where: { $0.kind == .option }) {
                r.rows[o].kind = .other
                let v = r.rows[o].label.chatTrim
                r.rows[o].value = v.chatIs(s.otherPlaceholder) || v.isEmpty ? "" : r.rows[o].label.chatTrimEnd
            }
        }
        r.multi = r.rows.contains { $0.checked != nil }
        r.question = qlines.joined(separator: " ").chatNorm
        r.sig = "q:" + (r.question ?? "")
        return r
    }
}
