import AppKit
import DuoControl
import DuoSearch
import Foundation

// Comments on an HTML page (DL-354, K2): kept in the file as HTML comments holding DL-236's CriticMarkup
// (`Review.addHTMLComment`), shown in the review margin the Word, PowerPoint and PDF viewers use (`OfficeMargin`),
// with the element after each outlined. A comment that names @claude goes to a session when it is posted.
extension AppModel {
    static func pageThreads(_ text: String) -> [OfficeComments.Thread] {
        Review.parseHTML(text).threads.map { t in
            OfficeComments.Thread.of(id: t.id, anchor: t.anchor, place: t.anchor ?? "the page",
                                  items: t.comments.filter { !$0.closing }.map { OfficeComments.Item.of(id: $0.id ?? t.id, author: $0.author ?? "unsigned", date: $0.date ?? "", text: $0.text) },
                                  resolved: t.closed)
        }.filter { !$0.items.isEmpty }
    }

    /// The page's text as it will be saved: the editor's buffer when it holds the file, else the file's.
    private func pageSourceNow(_ file: URL) -> String? {
        FileManager.default.contents(atPath: file.path).map { String(decoding: $0, as: UTF8.self) }
    }

    /// The margin beside the page, made when the page has comments or one is being written.
    @discardableResult
    func pageMargin() -> OfficeMargin {
        let existing = htmlViewer.office
        let o = htmlViewer.useOffice()
        guard existing == nil else { return o }
        pickerRevision += 1   // the pane lays out room for it
        let call: (String, [String: Any], @escaping @MainActor (Any?) -> Void) -> Void = { [weak self] js, args, done in
            self?.htmlViewer.webView.callAsyncJavaScript(js, arguments: args, in: nil, in: .page) { r in
                if case .success(let v) = r { done(v) } else { done(nil) }
            }
        }
        o.reviewer = NSUserName()
        o.fileURL = { [weak self] in self?.htmlViewer.url }
        o.queryAnchors = { done in call("return window.__duoEdit ? __duoEdit.anchors() : []", [:]) { v in done(v as? [[String: Any]] ?? []) } }
        o.lightAnchor = { id in call("return window.__duoEdit ? __duoEdit.light(i) : true", ["i": id as Any? ?? NSNull()]) { _ in } }
        o.hoverAnchor = o.lightAnchor
        o.scrollTo = { y in call("return window.__duoEdit ? __duoEdit.reveal(y) : true", ["y": y]) { _ in } }
        o.margin.onAction = { [weak self] op, body in self?.pageMarginAction(op, body) }
        return o
    }

    /// Reads the page's comments again: outlines on the page, cards in the margin.
    func refreshPageComments(_ file: URL) {
        let show: @MainActor (String) -> Void = { [self] text in
            let threads = Self.pageThreads(text)
            guard !threads.isEmpty || htmlViewer.office != nil else { return }
            let o = pageMargin()
            o.readThreads = { _ in threads }
            htmlViewer.webView.callAsyncJavaScript("return window.__duoEdit ? __duoEdit.setComments(c) : []", arguments: ["c": Self.pageOverlayColours], in: nil, in: .page) { [weak self] _ in
                o.refresh()
                self?.pushPageReviewState()
            }
        }
        if let e = editorShowing(file) { e.currentText { if let t = $0 { show(t) } } }
        else if let t = pageSourceNow(file) { show(t) }
    }

    /// Comment (⌥⌘M, the page bar, the picker's Add Comment): on the picked element; with none picked, picking starts.
    public func addPageComment() {
        let v = htmlViewer
        guard pageFile != nil else { return }
        guard v.picking, let picked = v.picked else {
            commentOnPick = true
            v.startPicking()
            return
        }
        let selector = picked.selector
        v.webView.callAsyncJavaScript("return window.__duoEdit ? __duoEdit.anchorOf(s) : null", arguments: ["s": selector], in: nil, in: .page) { [self] r in
            guard case .success(let value) = r, let a = value as? [String: Any], let tag = a["tag"] as? String,
                  let index = a["index"] as? Int, let count = a["count"] as? Int, let y = a["y"] as? Double else { return }
            v.stopPicking()
            let o = pageMargin()
            o.querySelection = { done in done(OfficeMargin.Selection(at: [tag, "\(index)", "\(count)"], y: y, text: a["text"] as? String ?? "")) }
            o.compose { [self] ok in
                guard ok else { return }
                pageComposing = true
                lightComposing(selector)
                pickerRevision += 1   // the bar's Comment shows pressed while the composer is open
                pushPageReviewState()
                noteUnsavedInComposer()
            }
        }
    }

    private func lightComposing(_ selector: String?) {
        htmlViewer.webView.callAsyncJavaScript("return window.__duoEdit ? __duoEdit.compose(s, c) : true",
                                               arguments: ["s": selector as Any? ?? NSNull(), "c": Self.pageOverlayColours], in: nil, in: .page) { _ in }
    }

    /// The composer says when Claude couldn't see what is on the page yet (comments board).
    private func noteUnsavedInComposer() {
        guard let o = htmlViewer.office else { return }
        let n = shownPageEdit.map { pageHasChanges($0) ? max(1, $0.changes) : 0 } ?? 0
        o.margin.setUnsaved(n)
    }

    /// The change to a page's comments: into the buffer while the page is edited (written with Save), else into the
    /// file at once. `disk`: into the file even while editing, for a comment Claude has to read now; the editor merges it.
    func writePage(_ file: URL, disk: Bool = false, _ change: @escaping (String) throws -> Review.Result, done: @escaping @MainActor (Review.Result?, String?) -> Void) {
        let editing = pageEdit(file) != nil
        let viaEditor = editorShowing(file) != nil && !disk
        let finish: @MainActor (Review.Result) -> Void = { [self] r in
            refreshPageComments(file)
            if let edit = pageEdit(file), !disk { redrawPage(edit) }
            else if !editing, let v = htmlViewerIfLoaded, v.url?.standardizedFileURL == file.standardizedFileURL { v.reload() }
            done(r, nil)
        }
        reviewText(file) { [self] current in
            guard let text = viaEditor ? current : pageSourceNow(file) else { return done(nil, "can't read \(file.lastPathComponent)") }
            do {
                let r = try change(text)
                if viaEditor, let e = editorShowing(file) {
                    reviewWrite(file, old: text, new: r.text, plain: true) { err in
                        if let err { return done(nil, err) }
                        if editing { finish(r) } else { e.saveNow(force: true) { finish(r) } }
                    }
                } else {
                    try Data(r.text.utf8).write(to: file, options: .atomic)
                    finish(r)
                }
            } catch { done(nil, "\(error)") }
        }
    }

    func pageMarginAction(_ op: String, _ body: [String: Any]) {
        guard let o = htmlViewer.office, let file = htmlViewer.url else { return }
        let id = body["id"] as? String
        let me = NSUserName(), today = Review.isoDay()
        let fail: @MainActor (String?) -> Void = { [weak self] why in if let why { self?.info(why) } }
        switch op {
        case "post":
            guard let c = o.composing, c.at.count == 3, let index = Int(c.at[1]), let count = Int(c.at[2]) else { return }
            let text = (body["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            o.composed()
            pageComposing = false
            lightComposing(nil)
            pickerRevision += 1
            let tag = c.at[0]
            let claude = Self.namesClaude(text)
            let edit = pageEdit(file)
            let unsaved = edit.map { pageHasChanges($0) } ?? false
            let add: (String) throws -> Review.Result = { try Review.addHTMLComment(to: $0, tag: tag, index: index, count: count, author: me, date: today, body: text) }
            let sent: @MainActor (Review.Result?, String?) -> Void = { [self] r, why in
                guard let r else { return fail(why) }
                o.pendingActive = r.id
                if claude { sendPageComment(file, thread: r.id) }
            }
            if body["save"] as? Bool == true, let edit {
                // Save and Post: the page's edits and the comment land together.
                writePage(file, add) { [self] r, why in
                    guard r != nil else { return fail(why) }
                    savePageEdit(edit, stay: true) { ok in if ok { sent(r, nil) } else { fail("couldn't save, so the comment wasn't sent") } }
                }
            } else {
                // @claude reads the file, not the buffer: its comment goes to disk, and the editor merges it in.
                writePage(file, disk: claude && (unsaved || edit != nil), add, done: sent)
            }
        case "cancel": o.cancelCompose(); pageComposing = false; lightComposing(nil); pickerRevision += 1
        case "reply":
            guard let id, let text = body["text"] as? String, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            let claude = Self.namesClaude(text)
            writePage(file, disk: claude, { t in try Review.editHTML(t) { try Review.reply(in: $0, to: id, author: me, date: today, body: Review.htmlSafe(text)) } }) { [self] r, why in
                if r == nil { return fail(why) }
                if claude { sendPageComment(file, thread: id) }
            }
        case "close": if let id { writePage(file, { t in try Review.editHTML(t) { try Review.close(in: $0, id: id, author: me, date: today) } }) { _, why in fail(why) } }
        case "reopen": if let id { writePage(file, { t in try Review.editHTML(t) { try Review.reopen(in: $0, id: id) } }) { _, why in fail(why) } }
        case "delete": if let id { writePage(file, { t in try Review.editHTML(t) { try Review.delete(in: $0, id: id) } }) { _, why in fail(why) } }
        case "showClosed": o.showClosed = body["value"] as? Bool ?? false
        case "active", "hover": o.lightAnchor(id)
        case "escaped": htmlViewer.webView.window?.makeFirstResponder(htmlViewer.webView)
        case "send", "retry": if let id { sendPageComment(file, thread: id) }
        case "pill": pagePillMenu(file, thread: id ?? "", x: body["x"] as? Double ?? 0, y: body["y"] as? Double ?? 0)
        case "crashed": pushPageReviewState(); o.push()
        default: break
        }
    }

    private func sendPageComment(_ file: URL, thread: String) {
        sendReviewComment(file, thread: thread) { [weak self] r in
            self?.pushPageReviewState()
            if !r.ok { self?.info(r.text) }
        }
    }

    private func pagePillMenu(_ file: URL, thread id: String, x: Double, y: Double) {
        guard let o = htmlViewer.office else { return }
        let sessions = fixture.sessions.filter { $0.sessionId != nil && ($0.project == currentProject?.name) }
        guard !sessions.isEmpty else { return }
        let menu = NSMenu()
        for s in sessions {
            let item = NSMenuItem(title: "\(s.name) · \(reviewSessionStatus(s))", action: nil, keyEquivalent: "")
            item.representedObject = s.tabKey
            menu.addItem(item)
        }
        let delegate = ReviewPillMenu { [weak self] key in
            guard let self, let s = sessions.first(where: { $0.tabKey == key }) else { return }
            self.bindReviewSession(file, to: s)
            if let d = self.reviewDeliveries[Self.reviewKey(file, id)], d.state == .notDelivered || d.state == .queued {
                self.sendReviewComment(file, thread: id, to: s) { [weak self] _ in self?.pushPageReviewState() }
            } else { self.pushPageReviewState() }
        }
        for item in menu.items { item.target = delegate; item.action = #selector(ReviewPillMenu.pick(_:)) }
        reviewPillMenu = delegate
        menu.popUp(positioning: nil, at: NSPoint(x: x, y: y), in: o.margin.webView)
    }

    /// The deliveries of the page's threads and the pill's first guess, pushed into the margin.
    func pushPageReviewState() {
        guard let o = htmlViewerIfLoaded?.office, let file = htmlViewerIfLoaded?.url else { return }
        let prefix = file.resolvingSymlinksInPath().standardizedFileURL.path + "#"
        var map: [String: Any] = [:]
        for (k, d) in reviewDeliveries where k.hasPrefix(prefix) {
            let s = session(tabKey: d.session)
            map[String(k.dropFirst(prefix.count))] = ["state": d.state.rawValue, "name": d.sessionName, "status": s.map(reviewSessionStatus) ?? "not running",
                                                     "at": Self.clock(d.at), "why": d.why as Any, "session": d.session]
        }
        let first = reviewTarget(file, thread: "")
        let def: [String: Any] = first.map { ["name": $0.name, "status": reviewSessionStatus($0), "session": $0.tabKey] } ?? ["name": "New Session", "status": "", "session": ""]
        o.margin.setDelivery(map, def)
    }
}
