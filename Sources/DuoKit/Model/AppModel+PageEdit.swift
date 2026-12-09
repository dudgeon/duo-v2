import AppKit
import DuoControl
import DuoSearch
import Observation
import WebKit

/// One page being edited on the page itself (DL-354, A): the document is the editor's buffer (View › Source's one
/// buffer), the page is a view of it, and nothing is written until Save, ⌘S or quit.
@MainActor @Observable
public final class PageEdit {
    public let file: URL
    /// Runs on the page whose words differ from the file's.
    public var changes = 0
    /// The page is paired and takes typing.
    public var ready = false
    /// The words of each run as last shown, to light what an outside change brought.
    @ObservationIgnored var words: [String] = []
    /// Where the page was before it was drawn again.
    @ObservationIgnored var scroll: Double?
    @ObservationIgnored var flash: [String] = []
    @ObservationIgnored var waiting: [@MainActor (Bool) -> Void] = []
    @ObservationIgnored var conflictsSeen = 0
    init(file: URL) { self.file = file }
}

extension AppModel {
    /// The HTML page the right pane shows as a page (not as its source), or nil.
    public var pageFile: URL? {
        guard terminalsMode == .live, let t = rightTab, Self.isHTMLPath(t), let file = liveFile(t) else { return nil }
        if splitTab(t) == nil, sourceDocuments.contains(file.standardizedFileURL.path) { return nil }
        return file
    }

    public func pageEdit(_ file: URL) -> PageEdit? { pageEdits[EditorController.docID(file)] }
    /// The edit of the HTML document on screen, as a page or as its source.
    public var shownPageEdit: PageEdit? {
        guard let t = rightTab, Self.isHTMLPath(t), let file = liveFile(t) else { return nil }
        return pageEdit(file)
    }
    public var canEditPage: Bool { pageFile != nil || shownPageEdit != nil }

    /// Whether there is anything Save would write.
    public func pageHasChanges(_ edit: PageEdit) -> Bool {
        let _ = editorRevision
        if edit.changes > 0 { return true }
        return editorShowing(edit.file)?.dirty == true
    }

    static var pageOverlayColours: [String: String] {
        var out: [String: String] = [:]
        // A page keeps its own colours in every appearance (DL-224), so Duo's marks on it are the light ones.
        NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance {
            func css(_ c: NSColor) -> String {
                let s = c.usingColorSpace(.sRGB) ?? c
                return String(format: "rgb(%d %d %d)", Int(round(s.redComponent * 255)), Int(round(s.greenComponent * 255)), Int(round(s.blueComponent * 255)))
            }
            out = ["edge": css(DuoNSColor.controlEdge), "focus": css(DuoNSColor.text2), "changed": css(DuoNSColor.reviewAuthor2),
                   "claude": css(DuoNSColor.claudeEdit), "pane": css(DuoNSColor.pane), "text": css(DuoNSColor.text), "text2": css(DuoNSColor.text2),
                   "rule": css(DuoNSColor.rule), "comment": css(DuoNSColor.commentHighlight), "commentActive": css(DuoNSColor.commentHighlightActive)]
        }
        return out
    }

    private func pageCall(_ js: String, _ args: [String: Any] = [:], done: (@MainActor (Any?) -> Void)? = nil) {
        htmlViewer.webView.callAsyncJavaScript(js, arguments: args, in: nil, in: .page) { r in
            if case .success(let v) = r { done?(v) } else { done?(nil) }
        }
    }

    /// Waits for the main editor to hold `file`, then hands it over; nil when it can't.
    func withEditor(_ file: URL, tries: Int = 80, _ then: @escaping @MainActor (EditorController?) -> Void) {
        let e = editor(.main)
        if e.url.map(EditorController.docID) != EditorController.docID(file) { e.open(file) }
        func wait(_ left: Int) {
            if e.url.map(EditorController.docID) == EditorController.docID(file), [.open, .conflict, .removed].contains(e.phase) { return then(e) }
            guard left > 0 else { return then(nil) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { MainActor.assumeIsolated { wait(left - 1) } }
        }
        wait(tries)
    }

    // MARK: Starting and ending

    /// Edit Page (⌥⌘E, `duo2 html edit on`). `done` says whether the page is ready to type in.
    public func startPageEdit(done: (@MainActor (Bool) -> Void)? = nil) {
        guard let file = pageFile else { done?(false); return }
        startPageEdit(file: file, done: done)
    }

    /// Edit the page the viewer shows for `file`.
    public func startPageEdit(file: URL, done: (@MainActor (Bool) -> Void)? = nil) {
        if let edit = pageEdit(file) { if edit.ready { done?(true) } else { edit.waiting.append { done?($0) } }; return }
        htmlViewer.stopPicking()
        let edit = PageEdit(file: file)
        if let done { edit.waiting.append(done) }
        pageEdits[EditorController.docID(file)] = edit
        withEditor(file) { [self] e in
            guard let e, e.readOnlyReason == nil else {
                if let why = e?.readOnlyReason { info("\(file.lastPathComponent) is read only (\(why)), so its page can’t be edited.") }
                return abandonPageEdit(edit)
            }
            // What was typed in the source before goes to the file first; from here nothing writes until Save.
            e.saveNow(force: true, explicit: true) { [self] in
                e.heldSaves.insert(EditorController.docID(file))
                attachPage(edit)
            }
        }
    }

    private func abandonPageEdit(_ edit: PageEdit) {
        pageEdits[EditorController.docID(edit.file)] = nil
        for w in edit.waiting { w(false) }
        edit.waiting = []
    }

    /// Pairs the page on screen with the buffer and turns typing on. A page behind the buffer is drawn from it first.
    func attachPage(_ edit: PageEdit) {
        let viewer = htmlViewer
        guard viewer.url?.standardizedFileURL == edit.file.standardizedFileURL else { return }
        withEditor(edit.file) { [self] e in
            guard let e, pageEdits[EditorController.docID(edit.file)] === edit else { return }
            e.currentText { [self] text in
                guard let text else { return }
                if viewer.bufferText.map({ $0 != text }) ?? (text != e.savedText) {
                    return renderPage(edit, text)   // attaches again when it has loaded
                }
                e.run("return duo.htmlRuns(s)", ["s": e.savedText ?? text]) { [self] v in
                    guard let d = v as? [String: Any], let runs = d["runs"] as? [[String: Any]], let saved = d["saved"] as? [[String: Any]] else { return abandonPageEdit(edit) }
                    viewer.editingFile = edit.file
                    edit.words = runs.compactMap { $0["text"] as? String }
                    pageCall("return window.__duoEdit ? __duoEdit.start(o) : null", ["o": ["runs": runs, "saved": saved, "colors": Self.pageOverlayColours]]) { [self] r in
                        guard r != nil else { return abandonPageEdit(edit) }
                        if e.conflict { pageCall("return __duoEdit.pause(true)") }
                        if let y = edit.scroll { pageCall("return __duoEdit.reveal(y)", ["y": y]); edit.scroll = nil }
                        if !edit.flash.isEmpty { pageCall("return __duoEdit.showClaude(w)", ["w": edit.flash]); edit.flash = [] }
                        edit.ready = true
                        pickerRevision += 1
                        for w in edit.waiting { w(true) }
                        edit.waiting = []
                    }
                }
            }
        }
    }

    /// The folder the page may read: its project's, or its own for a file outside it (DL-106).
    private func pageRoot(_ file: URL) -> URL {
        if let t = rightTab, Self.isOutsideFile(t) { return file.deletingLastPathComponent() }
        return projectFolder ?? file.deletingLastPathComponent()
    }

    private func renderPage(_ edit: PageEdit, _ text: String) {
        htmlViewer.renderBuffer(text, file: edit.file, root: pageRoot(edit.file))
    }

    /// Draws the page again from the buffer, where it was, lighting words that weren't there.
    func redrawPage(_ edit: PageEdit, lightNew: Bool = false) {
        guard htmlViewer.url?.standardizedFileURL == edit.file.standardizedFileURL else { return }
        edit.ready = false
        pageCall("return scrollY") { [self] y in
            edit.scroll = y as? Double
            withEditor(edit.file) { [self] e in
                guard let e else { return }
                e.run("return duo.htmlRuns(s)", ["s": e.savedText ?? ""]) { [self] v in
                    if lightNew, let runs = (v as? [String: Any])?["runs"] as? [[String: Any]] {
                        let old = Set(edit.words)
                        edit.flash = runs.compactMap { $0["text"] as? String }.filter { !old.contains($0) }
                    }
                    e.currentText { [self] text in if let text { renderPage(edit, text) } }
                }
            }
        }
    }

    /// The page's words from the buffer: patched in place when only words differ, drawn again when markup does.
    public func syncPage(_ edit: PageEdit) {
        guard edit.ready, let e = editorShowing(edit.file), htmlViewer.url?.standardizedFileURL == edit.file.standardizedFileURL else { return }
        e.run("return duo.htmlSync()") { [self] v in
            guard let d = v as? [String: Any] else { return }
            if d["redraw"] as? Bool == true { return redrawPage(edit) }
            guard let texts = d["texts"] as? [String] else { return }
            edit.words = texts
            pageCall("return __duoEdit.setTexts(t)", ["t": texts])
        }
    }

    /// Leaves edit mode: the buffer saves on its own again and the page is the file again.
    func endPageEdit(_ edit: PageEdit) {
        pageEdits[EditorController.docID(edit.file)] = nil
        for e in loadedEditors { e.heldSaves.remove(EditorController.docID(edit.file)) }
        editorShowing(edit.file)?.run("return duo.htmlEnd()") { _ in }
        if let v = htmlViewerIfLoaded, v.url?.standardizedFileURL == edit.file.standardizedFileURL {
            pageCall("return window.__duoEdit ? __duoEdit.stop() : true")
            v.editingFile = nil
            if rightTab.map({ splitTab($0) == nil }) ?? true { v.open(edit.file, root: pageRoot(edit.file), force: true) }
        }
        pickerRevision += 1
    }

    /// Save, and Done when there's nothing to save. `stay` (⌘S): keep editing. `done` is false when a conflict stopped it.
    public func savePageEdit(_ edit: PageEdit, stay: Bool, done: (@MainActor (Bool) -> Void)? = nil) {
        withEditor(edit.file) { [self] e in
            guard let e, !e.conflict, !e.removedOnDisk else { done?(false); return }
            e.saveNow(force: true, explicit: true) { [self] in
                guard !e.conflict, e.savedText != nil else { done?(false); return }
                e.currentText { [self] text in
                    guard text == e.savedText else { done?(false); return }
                    edit.changes = 0
                    if stay { pageCall("return window.__duoEdit ? __duoEdit.markSaved() : true"); editorRevision += 1 } else { endPageEdit(edit) }
                    done?(true)
                }
            }
        }
    }

    /// Discard: the file's text goes back into the buffer as one change (so ⌘Z brings the edits back, in Source), and
    /// the page goes back to viewing. Nothing asks.
    public func discardPageEdit(_ edit: PageEdit, done: (@MainActor (Bool) -> Void)? = nil) {
        withEditor(edit.file) { [self] e in
            guard let e, !e.conflict, let saved = e.savedText else { done?(false); return }
            e.currentText { [self] text in
                guard let text else { done?(false); return }
                e.run("return duo.applyPlain(b, t)", ["b": text, "t": saved]) { [self] ok in
                    guard ok as? Bool == true else { done?(false); return }
                    endPageEdit(edit)
                    done?(true)
                }
            }
        }
    }

    /// Edit Page again while editing: Done, or Save and leave when there are changes.
    public func togglePageEdit() {
        guard let edit = shownPageEdit else { return startPageEdit() }
        if pageHasChanges(edit) { savePageEdit(edit, stay: false) } else { endPageEdit(edit) }
    }

    /// Done: leaves with nothing to save.
    public func finishPageEdit(_ edit: PageEdit) { if !pageHasChanges(edit) { endPageEdit(edit) } }

    /// A tab with held edits asks before it closes (DL-354). True when the close must wait for the answer.
    func askBeforeClosingEdited(_ path: String, then close: @escaping @MainActor () -> Void) -> Bool {
        guard Self.isHTMLPath(path), let file = liveFile(path) ?? keptFile(path), let edit = pageEdit(file) else { return false }
        guard pageHasChanges(edit) else { endPageEdit(edit); return false }
        ask(DuoQuestion(title: "Save your changes to \(file.lastPathComponent)?", paragraphs: ["Edits made on the page aren’t in the file yet."], choices: [
            .init(label: "Cancel", isCancel: true) {},
            .init(label: "Discard") { [weak self] in self?.discardPageEdit(edit) { ok in if ok { close() } } },
            .init(label: "Save", isDefault: true) { [weak self] in self?.savePageEdit(edit, stay: false) { ok in if ok { close() } } },
        ]))
        return true
    }

    /// Quit saves what is being edited (F-52), one document at a time.
    public func savePageEditsForQuit(_ done: @escaping @MainActor () -> Void) {
        guard let edit = pageEdits.values.first else { return done() }
        savePageEdit(edit, stay: false) { [self] ok in
            if !ok { pageEdits[EditorController.docID(edit.file)] = nil }   // a conflict keeps both versions in history
            savePageEditsForQuit(done)
        }
    }

    /// ⌘S: a page being edited saves and stays; any other document saves now.
    public func saveShown() {
        if let edit = shownPageEdit { return savePageEdit(edit, stay: true) }
        editor.saveNow(explicit: true)
    }

    // MARK: What the page says

    func pageMessage(_ kind: String, _ body: [String: Any]) {
        switch kind {
        case "htmlScroll": htmlViewer.office?.scrolled(body["y"] as? Double ?? 0); return
        case "htmlLayout": htmlViewer.office?.push(); return
        case "htmlComment":
            if let id = body["id"] as? String, let o = htmlViewer.office { o.activeID = id; o.margin.activate(id); o.lightAnchor(id) }
            return
        default: break
        }
        guard let file = htmlViewer.editingFile, let edit = pageEdit(file), let e = editorShowing(file) else { return }
        switch kind {
        case "htmlOps":
            e.run("return duo.htmlEdit(o)", ["o": body["ops"] ?? []]) { [self] v in
                guard let d = v as? [String: Any], let texts = d["texts"] as? [[Any]] else { return redrawPage(edit) }
                for t in texts { if t.count == 2, let i = t[0] as? Int, let s = t[1] as? String, i < edit.words.count { edit.words[i] = s } }
            }
        case "htmlUndo":
            guard !e.conflict else { return }
            e.run((body["redo"] as? Bool == true) ? "return duo.redo()" : "return duo.undo()") { [self] _ in syncPage(edit) }
        case "htmlChanges": edit.changes = body["count"] as? Int ?? 0; editorRevision += 1
        case "htmlScript": info("The page’s script changed text you were editing, so that part is no longer editable here.")
        default: break
        }
    }

    /// An outside change reached the buffer of a page being edited (DL-77): drawn again, or held until the conflict is settled.
    func pageOutsideChange(_ file: URL, _ result: String) {
        guard let edit = pageEdit(file) else { return }
        pickerRevision += 1
        if result == "conflict" {
            edit.conflictsSeen += 1
            DuoLog.write("html edit: conflict \(edit.conflictsSeen) in \(file.lastPathComponent) (C-142)")
            pageCall("return window.__duoEdit ? __duoEdit.pause(true) : true")
        } else if result != "same" {
            DuoLog.write("html edit: outside change \(result) in \(file.lastPathComponent)")
            redrawPage(edit, lightNew: result == "applied")
        }
    }

    // MARK: A page loaded

    func pageLoaded(_ file: URL) {
        if let edit = pageEdit(file) { edit.ready = false; attachPage(edit) }
        refreshPageComments(file)
    }

    /// `duo2 html text <selector> [<text>]`: an element's words, read or set through the same map as typing.
    public func pageText(selector: String, set: String?, done: @escaping @MainActor (String?, String?) -> Void) {
        guard pageFile != nil else { return done(nil, "no HTML page is showing") }
        pageText(selector: selector, set: set, edit: shownPageEdit, done: done)
    }

    /// The same, for DuoChecks, which has no window to show a page in.
    public func pageTextForChecks(selector: String, set: String?, done: @escaping @MainActor (String?, String?) -> Void) {
        pageText(selector: selector, set: set, edit: htmlViewer.editingFile.flatMap { pageEdit($0) }, done: done)
    }

    private func pageText(selector: String, set: String?, edit current: PageEdit?, done: @escaping @MainActor (String?, String?) -> Void) {
        pageCall("return window.__duoEdit ? __duoEdit.textOf(s) : null", ["s": selector]) { [self] v in
            guard let d = v as? [String: Any] else { return done(nil, "couldn't read the page") }
            if let why = d["error"] as? String { return done(nil, "\(why) \(selector)") }
            guard let set else { return done(d["text"] as? String ?? "", nil) }
            guard let edit = current, edit.ready, let e = editorShowing(edit.file) else { return done(nil, "the page isn't being edited: `duo2 html edit on` first") }
            guard !e.conflict else { return done(nil, "the page is in conflict: the user chooses first") }
            let runs = d["runs"] as? [Any] ?? []
            let held = runs.compactMap { $0 as? [String: Any] }
            guard !held.isEmpty, held.count == runs.count else { return done(nil, "that text was made by the page's script, so it can't be edited here") }
            let ops: [[String: Any]] = held.enumerated().compactMap { i, r in
                guard let run = r["run"] as? Int, let n = r["length"] as? Int else { return nil }
                return ["run": run, "from": 0, "to": n, "insert": i == 0 ? set : ""]
            }
            e.run("return duo.htmlEdit(o)", ["o": ops]) { [self] v in
                guard v is [String: Any] else { return done(nil, "couldn't change the text") }
                syncPage(edit)
                done(set, nil)
            }
        }
    }
}
