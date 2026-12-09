import DuoControl
import Foundation

// `duo2 comment …`, `duo2 suggestion …`, `duo2 doc review` (DL-236, DL-237): the verbs over the
// review model (`Review`, DuoControl/ReviewMarkup.swift). A file open in Duo's editor is changed
// through the buffer, so the user sees it and nothing is lost to their unsaved text; any other file is
// written on disk. The editor's own buttons call the same operations (stages 2 to 4).
extension AppModel {
    static let markdownExtensions: Set<String> = ["md", "markdown", "mdown", "txt"]

    /// The file a review verb works on: `--file`, the first positional where the verb takes a path, or the showing document.
    private func reviewFile(_ inv: Invocation, _ req: ControlRequest, path: String?) -> URL? {
        if let s = inv.flags["file"] ?? path {
            if let u = deckFile(s, req: req) { return u }
            let expanded = (s as NSString).expandingTildeInPath
            let u = expanded.hasPrefix("/") ? URL(fileURLWithPath: expanded) : URL(fileURLWithPath: expanded, relativeTo: req.cwd.map { URL(fileURLWithPath: $0, isDirectory: true) }).absoluteURL
            return FileManager.default.fileExists(atPath: u.path) ? u : nil
        }
        return editorIfLoaded?.url
    }

    /// Who signs: `--as`, else Claude when a Claude session runs the verb, else the user's Mac account (DL-236 11).
    func reviewAuthor(_ inv: Invocation, _ req: ControlRequest) -> String {
        if let name = inv.flags["as"], !name.isEmpty { return name }
        return req.session != nil ? "claude" : NSUserName()
    }

    private func isOpenInEditor(_ url: URL) -> EditorController? {
        editorShowing(url)
    }

    /// The text as the editor has it (unsaved edits included), or the file's.
    func reviewText(_ url: URL, _ done: @escaping @MainActor (String?) -> Void) {
        if Self.isOffice(url) || Self.isPdf(url) { return done("") }   // a Word or PowerPoint file's threads come from its comment parts (DL-331)
        if let e = isOpenInEditor(url) { e.currentText { done($0) } }
        else if FileKind.isBinary(url) { done(nil) }
        else { done(FileManager.default.contents(atPath: url.path).map { String(decoding: $0, as: UTF8.self) }) }
    }

    /// Write `new` where `old` was: through the editor when the file is open, else to disk. `thread`: a review verb's change, which Suggest Edits never turns into a suggestion (F-398).
    func reviewWrite(_ url: URL, old: String, new: String, plain: Bool, thread: Bool = false, _ done: @escaping @MainActor (String?) -> Void) {
        guard new != old else { return done(nil) }
        if let e = isOpenInEditor(url) {
            if let why = e.readOnlyReason { return done("open in Duo but read-only (\(why)); leave it, or ask the user") }
            if e.conflict { return done("open in Duo with a conflict the user hasn't resolved; ask the user before changing it") }
            if plain {
                e.run("return duo.applyPlain(b, t)", ["b": old, "t": new]) { ok in done(ok as? Bool == true ? nil : "the text changed while Duo was writing; try again") }
            } else {
                e.run("return duo.agentEdit(e, c, t)", ["e": [Any](), "c": new, "t": thread]) { v in
                    let r = (v as? [String: Any])?["result"] as? String
                    done(r == "applied" || r == "unchanged" ? nil : ((v as? [String: Any])?["reason"] as? String ?? "couldn't apply the change"))
                }
            }
        } else {
            do { try Data(new.utf8).write(to: url, options: .atomic); done(nil) } catch { done("couldn't write \(url.lastPathComponent): \(error.localizedDescription)") }
        }
    }

    static func threadLines(_ t: Review.Thread) -> [String] {
        var lines: [String] = []
        let head = t.root
        lines.append("#\(t.id) [\(t.closed ? "closed" : "open")] \(head?.author.map { "@\($0)" } ?? "unsigned")\(head?.date.map { ", \($0)" } ?? "")"
                     + (t.anchor.map { " on “\(Review.abbreviate($0))”" } ?? " (no highlighted text)") + ": " + (head?.text ?? ""))
        for c in t.comments.dropFirst() {
            lines.append("  ↳ #\(c.id ?? "?") \(c.author.map { "@\($0)" } ?? "unsigned")\(c.date.map { ", \($0)" } ?? ""): " + (c.closing ? "closed" : c.text))
        }
        return lines
    }

    static func threadJSON(_ t: Review.Thread) -> [String: Any] {
        ["id": t.id, "closed": t.closed, "anchor": t.anchor as Any, "namesClaude": t.comments.contains { $0.mentionsClaude },
         "comments": t.comments.map { ["id": $0.id as Any, "author": $0.author as Any, "date": $0.date as Any, "text": $0.text, "closing": $0.closing] as [String: Any] }]
    }

    func reviewVerb(_ id: ActionID, _ inv: Invocation, _ req: ControlRequest, _ done: @escaping @MainActor (Reply) -> Void) {
        let takesPath: Set<ActionID> = [.commentAdd, .commentList, .suggestionList]
        let path = takesPath.contains(id) ? inv[0] : nil
        guard let url = reviewFile(inv, req, path: path) else {
            return done(.fail(path == nil && inv.flags["file"] == nil ? "no document is showing: name one with --file <file>" : "no file '\(path ?? inv.flags["file"] ?? "")' here (a path from the project's folder, or absolute)"))
        }
        let args = takesPath.contains(id) ? Array(inv.positional.dropFirst()) : inv.positional
        if Self.isOffice(url), id != .suggestionList, id != .suggestionAccept, id != .suggestionReject {   // DL-331: a Word or PowerPoint file's comment parts
            return officeReviewVerb(id, inv, author: reviewAuthor(inv, req), url: url, args: args, done)
        }
        if Self.isPdf(url), id != .suggestionList, id != .suggestionAccept, id != .suggestionReject {   // DL-335: a PDF's annotations
            return pdfReviewVerb(id, inv, author: reviewAuthor(inv, req), url: url, args: args, done)
        }
        let page = Review.isHTML(url.lastPathComponent)
        if page, id == .commentAdd { return pageCommentAdd(inv, req, url: url, args: args, done) }
        guard page || Self.markdownExtensions.contains(url.pathExtension.lowercased()) else { return done(.fail(Review.notMarkdownMessage(url.lastPathComponent))) }
        let name = displayPath(url)
        // The id verbs take it first; `comment add` takes its text after the path.
        let author = reviewAuthor(inv, req), today = Review.isoDay()
        reviewText(url) { [self] text in
            guard let text else { return done(.fail("can't read \(name)")) }
            let parsed = page ? Review.parseHTML(text) : Review.parse(text)
            @MainActor func edit(_ make: () throws -> Review.Result, extra: [String: Any] = [:]) {
                do {
                    var r = try make()
                    if page { r = try Review.editHTML(text) { _ in try make() } }
                    self.reviewWrite(url, old: text, new: r.text, plain: false, thread: true) { err in
                        if let err { return done(.fail(err)) }
                        done(.ok(r.summary + (self.isOpenInEditor(url) != nil ? " The user sees it in the editor; it autosaves." : ""), ["file": name, "id": r.id].merging(extra) { $1 }))
                    }
                } catch { done(.fail("\(error)")) }
            }
            switch id {
            case .commentAdd:
                guard let at = inv.flags["at"], !at.isEmpty, !args.isEmpty else { return done(.fail("usage: \(id.action.usage)")) }
                edit { try Review.addComment(to: text, at: at, author: author, date: today, body: args.joined(separator: " ")) }
            case .commentList:
                let list = parsed.threads.filter { inv.has("closed") ? $0.closed : !$0.closed }.filter { t in
                    !inv.has("unsent") || (t.comments.contains { $0.mentionsClaude } && !t.comments.contains { $0.author == "claude" })
                }
                done(.ok(list.isEmpty ? "\(name) has no \(inv.has("closed") ? "closed " : "")comment threads." : "\(name)\n" + list.flatMap(Self.threadLines).joined(separator: "\n"),
                         list.map(Self.threadJSON)))
            case .commentReply:
                guard let tid = args.first, args.count > 1 else { return done(.fail("usage: \(id.action.usage)")) }
                edit { try Review.reply(in: text, to: tid, author: author, date: today, body: args.dropFirst().joined(separator: " "), suggest: inv.has("suggest")) }
            case .commentClose:
                guard let tid = args.first else { return done(.fail("usage: \(id.action.usage)")) }
                edit { try Review.close(in: text, id: tid, author: author, date: today) }
            case .commentReopen:
                guard let tid = args.first else { return done(.fail("usage: \(id.action.usage)")) }
                edit { try Review.reopen(in: text, id: tid) }
            case .commentDelete:
                guard let tid = args.first else { return done(.fail("usage: \(id.action.usage)")) }
                edit { try Review.delete(in: text, id: tid) }
            case .commentStatus:
                guard let tid = args.first?.trimmingCharacters(in: CharacterSet(charactersIn: "#")), let t = parsed.thread(tid) else { return done(.fail(args.first.map { "no thread #\($0) in \(name)" } ?? "usage: \(id.action.usage)")) }
                let people = Array(Set(t.comments.compactMap(\.author))).sorted().map { "@\($0)" }.joined(separator: ", ")
                let names = t.comments.contains { $0.mentionsClaude }, replied = t.comments.contains { $0.author == "claude" }
                let d = self.reviewDeliveries[Self.reviewKey(url, t.id)]
                let delivery = d.map { "\($0.state.rawValue.replacingOccurrences(of: "-", with: " ")) (\($0.sessionName), \(Self.clock($0.at)))\($0.why.map { ": " + $0 } ?? "")" } ?? (names ? "not sent" : "n/a")
                done(.ok("#\(t.id): \(t.closed ? "closed" : "open"), \(t.comments.filter { !$0.closing }.count) comments by \(people); delivery: \(delivery); "
                         + (names ? (replied ? "names @claude, Claude has replied" : "names @claude, no reply from Claude yet") : "doesn't name @claude")
                         + "; \(t.anchor == nil ? "no highlighted text" : "on “\(Review.abbreviate(t.anchor!))”")",
                         Self.threadJSON(t).merging(["repliedByClaude": replied, "delivery": self.reviewDeliveries[Self.reviewKey(url, t.id)]?.state.rawValue ?? "not sent"] as [String: Any]) { $1 }))
            case .commentSend:
                // Never from disk on its own (C-112): this is the person's say-so, from a verb they or their session ran.
                let ids: [String]
                if inv.has("all") {
                    ids = parsed.threads.filter { t in !t.closed && t.comments.contains(where: \.mentionsClaude) && !t.comments.contains { $0.author == "claude" }
                        && self.reviewDeliveries[Self.reviewKey(url, t.id)] == nil }.map(\.id)
                    guard !ids.isEmpty else { return done(.ok("Nothing to send: every @claude comment in \(name) went, or has an answer.")) }
                } else if let one = args.first { ids = [one.trimmingCharacters(in: CharacterSet(charactersIn: "#"))] }
                else { return done(.fail("usage: \(id.action.usage)")) }
                var chosen: Fixture.Session?
                if let to = inv.flags["to"] {
                    guard let s = self.findSession(to, in: nil) else { return done(.fail("no session '\(to)' (see `duo2 sessions`)")) }
                    chosen = s
                }
                if inv.has("new") { return done(.fail("--new isn't built yet: start a session with `duo2 session new`, then send with --to it (Q-284)")) }
                var lines: [String] = []
                var left = ids.count
                for tid in ids {
                    self.sendReviewComment(url, thread: tid, to: chosen) { r in
                        lines.append("#\(tid): \(r.text)"); left -= 1
                        if left == 0 { done(.ok(lines.joined(separator: "\n"), ["file": name, "threads": ids])) }
                    }
                }
            case .suggestionList:
                let lines = parsed.suggestions.map { s -> String in
                    let what: String
                    switch s.kind {
                    case .insertion: what = "insert “\(Review.abbreviate(s.new))”"
                    case .deletion: what = "delete “\(Review.abbreviate(s.old))”"
                    case .substitution: what = "“\(Review.abbreviate(s.old))” → “\(Review.abbreviate(s.new))”"
                    }
                    return "#\(s.id ?? "?") \(s.author.map { "@\($0)" } ?? "unsigned")\(s.date.map { ", \($0)" } ?? ""): \(what)" + (s.note.isEmpty ? "" : " (\(s.note))")
                }
                done(.ok(lines.isEmpty ? "\(name) has no suggestions." : "\(name)\n" + lines.joined(separator: "\n"),
                         parsed.suggestions.map { ["id": $0.id as Any, "kind": $0.kind.rawValue, "author": $0.author as Any, "date": $0.date as Any, "old": $0.old, "new": $0.new, "note": $0.note] as [String: Any] }))
            case .suggestionAccept, .suggestionReject:
                let accept = id == .suggestionAccept
                if inv.has("all") {
                    let person = inv.flags["person"].flatMap { $0.isEmpty ? nil : $0 }
                    let r = Review.resolveAll(in: text, accept: accept, author: person)
                    guard r.count > 0 else { return done(.fail("no suggestions to \(accept ? "accept" : "reject")")) }
                    edit({ Review.Result(text: r.text, id: "all", summary: "\(accept ? "Accepted" : "Rejected") \(r.count) suggestion\(r.count == 1 ? "" : "s").") }, extra: ["count": r.count])
                } else {
                    guard let sid = args.first else { return done(.fail("usage: \(id.action.usage)")) }
                    edit { try Review.resolve(in: text, id: sid, accept: accept) }
                }
            default: done(.fail("not a review verb"))
            }
        }
    }

    /// `duo2 comment add <page.html> --element <selector> <text>` (DL-353): the page showing says which element that is.
    private func pageCommentAdd(_ inv: Invocation, _ req: ControlRequest, url: URL, args: [String], _ done: @escaping @MainActor (Reply) -> Void) {
        guard let selector = inv.flags["element"], !selector.isEmpty, !args.isEmpty else { return done(.fail("usage on an HTML page: duo2 comment add <file> --element <selector> <text>")) }
        guard pageFile?.standardizedFileURL == url.standardizedFileURL, let v = htmlViewerIfLoaded else {
            return done(.fail("open the page first (`duo2 doc open`): the selector is read from the page showing"))
        }
        v.webView.callAsyncJavaScript("return window.__duoEdit ? __duoEdit.anchorOf(s) : null", arguments: ["s": selector], in: nil, in: .page) { [self] r in
            guard case .success(let value) = r, let a = value as? [String: Any], let tag = a["tag"] as? String,
                  let index = a["index"] as? Int, let count = a["count"] as? Int else { return done(.fail("no element matches \(selector)")) }
            let author = reviewAuthor(inv, req), body = args.joined(separator: " ")
            writePage(url, { try Review.addHTMLComment(to: $0, tag: tag, index: index, count: count, author: author, date: Review.isoDay(), body: body) }) { r, why in
                guard let r else { return done(.fail(why ?? "couldn't comment")) }
                done(.ok(r.summary, ["file": self.displayPath(url), "id": r.id]))
            }
        }
    }

    /// `duo2 doc review [on|off]`: the Suggest Edits switch of the document showing.
    func docReviewVerb(_ inv: Invocation, _ req: ControlRequest, _ done: @escaping @MainActor (Reply) -> Void) {
        // A Word document or deck showing: next and previous step through its comments, the margin's J and K (DL-337).
        if let w = inv[0], w == "next" || w == "previous", let o = visibleOfficeMargins.first {
            return done(.ok(o.step(w == "next" ? 1 : -1) ?? "Nothing to review in this file."))
        }
        guard let url = reviewFile(inv, req, path: nil), Self.markdownExtensions.contains(url.pathExtension.lowercased()) else {
            return done(.fail("no Markdown document is showing"))
        }
        reviewText(url) { [self] text in
            guard let text else { return done(.fail("can't read \(url.lastPathComponent)")) }
            let now = Review.suggestEdits(text)
            guard let word = inv[0] else {
                return done(.ok("Suggest Edits is \(now ? "on" : "off") for \(displayPath(url)).", ["file": displayPath(url), "on": now]))
            }
            if word == "next" || word == "previous" {
                guard let e = isOpenInEditor(url) else { return done(.fail("the document isn't showing in the editor")) }
                e.run("return duo.reviewStep(d)", ["d": word == "next" ? 1 : -1]) { v in
                    guard let r = v as? [String: Any], let n = r["index"] as? Int, let t = r["total"] as? Int else { return done(.ok("Nothing to review in \(self.displayPath(url)).")) }
                    done(.ok("Mark \(n) of \(t): \((r["kind"] as? String) ?? "") #\((r["id"] as? String) ?? "?")", r))
                }
                return
            }
            guard ["on", "off"].contains(word) else { return done(.fail("usage: \(ActionID.docReview.action.usage)")) }
            let on = word == "on"
            // A plain change, the user's switch: not highlighted as Claude's.
            reviewWrite(url, old: text, new: Review.settingSuggestEdits(text, on: on), plain: true) { err in
                if let err { return done(.fail(err)) }
                done(.ok("Suggest Edits is \(on ? "on" : "off") for \(self.displayPath(url))" + (on ? ": every change becomes a signed suggestion (`suggest-edits: true` in its frontmatter)." : "."), ["file": self.displayPath(url), "on": on]))
            }
        }
    }
}
