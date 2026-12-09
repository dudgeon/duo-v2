import AppKit
import DuoControl
import DuoKit
import Foundation
import WebKit

// DL-354: editing an HTML page on the page, and comments kept in the file.
@MainActor func htmlEditChecks() throws {
    print("html: comments kept in the page, and direct editing (DL-354)")
    let page = """
    <!doctype html>
    <html><body>
      <h1>Refunds, made simple</h1>
      <p>Money back in three working days &amp; no forms.</p>
      <!-- a note of the author's -->
      <a class="cta" href="#start">Start a refund</a>
      <p id="live"></p>
      <script>document.getElementById("live").textContent = "made by script"</script>
      <pre>```</pre>
    </body></html>

    """
    // Comments: written before the element, read back, answered, closed and deleted without touching anything else.
    let added = try Review.addHTMLComment(to: page, tag: "a", index: 0, count: 1, author: "Geoff", date: "2026-12-08", body: "@claude greener --> please")
    check(added.text.contains("  <!-- {>>@geoff 2026-12-08 #c1: @claude greener - -> please<<} -->\n  <a class=\"cta\""),
          "a comment goes on its own line before the element, indented as it is, and can't end its HTML comment")
    let t = Review.parseHTML(added.text).thread("c1")
    check(t?.anchor == "<a class=\"cta\" href=\"#start\">" && t?.root?.mentionsClaude == true, "it reads back anchored on that element's start tag")
    let replied = try Review.editHTML(added.text) { try Review.reply(in: $0, to: "c1", author: "claude", date: "2026-12-08", body: "Done.") }
    check(Review.parseHTML(replied.text).thread("c1")?.replies.count == 1 && replied.text.contains("<<}{>>@claude"), "a reply goes inside the same HTML comment")
    let closed = try Review.editHTML(replied.text) { try Review.close(in: $0, id: "c1", author: "geoff", date: "2026-12-08") }
    check(Review.parseHTML(closed.text).thread("c1")?.closed == true, "Close and Keep adds the closing line")
    let deleted = try Review.editHTML(closed.text) { try Review.delete(in: $0, id: "c1") }
    check(deleted.text == page, "Delete leaves the page byte for byte as it was")
    check((try? Review.addHTMLComment(to: page, tag: "p", index: 0, count: 5, author: "g", date: "d", body: "x")) == nil,
          "a count the file doesn't have is refused (a script made some)")
    check(Review.parseHTML("<p>{>>@x 2026-01-01 #c9: words on the page<<}</p>").threads.isEmpty, "marks in the page's own words aren't comments")

    check(!Review.htmlSafe("a --- b ----> c").contains("--"), "no run of dashes survives to end the comment")

    // The whole path: the page, typed on, writes only those characters when saved, and nothing before.
    let dir = FileManager.default.temporaryDirectory.appending(path: "duo-htmledit-\(UUID().uuidString.prefix(6))")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appending(path: "refunds.html")
    try Data(page.utf8).write(to: file)
    func disk() -> String { (try? String(contentsOf: file, encoding: .utf8)) ?? "" }
    func wait(_ seconds: Double = 15, _ ok: () -> Bool) -> Bool {
        let until = Date().addingTimeInterval(seconds)
        while !ok(), Date() < until { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        return ok()
    }
    func settle(_ s: Double) { _ = wait(s) { false } }
    setenv("DUO_EDITOR_DIR", repoRoot().appending(path: "Vendor/codemirror/dist").path, 1)
    let m = AppModel(fixture: try repoFixture())
    let v = m.htmlViewer
    func js(_ code: String) -> Any? {
        var out: Any?, done = false
        v.webView.callAsyncJavaScript(code, arguments: [:], in: nil, in: .page) { r in if case .success(let x) = r { out = x }; done = true }
        _ = wait(5) { done }
        return out
    }
    v.open(file, root: dir)
    check(wait { (js("return !!window.__duoEdit && !!document.getElementById('live').textContent") as? Bool) == true }, "the page loads with editing's script in it")

    var ready: Bool?
    m.startPageEdit(file: file) { ready = $0 }
    check(wait { ready != nil } && ready == true, "Edit pairs the page with the file")
    guard let edit = m.pageEdit(file) else { check(false, "an edit is under way"); return }
    check(js("return __duoEdit.textOf('h1').runs.filter(Boolean).length") as? Int == 1, "the heading's text is in the file")
    check(js("return __duoEdit.textOf('#live').runs[0] === null") as? Bool == true, "text a script made can't be typed into")

    // Type over a word, as a person would: the selection, then the input event.
    check(js("return __duoEdit.selectWord('p', 'three')") as? Bool == true, "a word is selected")
    _ = js("document.activeElement.dispatchEvent(new InputEvent('beforeinput', {inputType: 'insertText', data: 'two', bubbles: true, cancelable: true})); return 1")
    check(wait { edit.changes == 1 }, "one change is counted")
    settle(1.6)
    check(disk() == page, "nothing is written while editing: autosave is held")
    var typed: Any?
    m.editor(.main).run("return duo.text()") { typed = $0 }
    check(wait { typed != nil } && typed as? String == page.replacingOccurrences(of: "three", with: "two"), "the buffer has the one word changed")

    // Undo is the buffer's, and the page follows.
    m.editor(.main).run("return duo.undo()") { _ in m.syncPage(edit) }
    check(wait { edit.changes == 0 } && (js("return document.querySelector('p').textContent") as? String)?.contains("three") == true, "undo puts the word back on the page")
    var set: String?, why: String?, answered = false
    m.pageTextForChecks(selector: "h1", set: "Refunds & returns") { set = $0; why = $1; answered = true }
    check(wait { answered } && why == nil && set != nil && wait { edit.changes == 1 }, "`html text` sets an element's words")

    var saved: Bool?
    m.savePageEdit(edit, stay: true) { saved = $0 }
    check(wait { saved != nil } && saved == true, "Save writes")
    let after = page.replacingOccurrences(of: "<h1>Refunds, made simple</h1>", with: "<h1>Refunds &amp; returns</h1>")
    check(disk() == after, "…only the changed characters, escaped where they must be")

    // Claude writes the file while the page is edited, on another line: merged, and the page shows it.
    try Data(after.replacingOccurrences(of: "no forms", with: "no paper forms").utf8).write(to: file)
    check(wait { (js("return document.querySelector('p') ? document.querySelector('p').textContent : ''") as? String)?.contains("paper") == true }, "an outside change merges and the page is drawn again")
    check(wait { m.pageEdit(file)?.ready == true }, "…and is still editable")

    // Discard goes back to the file.
    var set2 = false
    m.pageTextForChecks(selector: "a", set: "Go") { _, _ in set2 = true }
    check(wait { set2 && edit.changes == 1 }, "another change")
    var discarded: Bool?
    m.discardPageEdit(edit) { discarded = $0 }
    check(wait { discarded != nil } && discarded == true && m.pageEdit(file) == nil, "Discard ends editing")
    settle(1.6)
    check(disk().contains(">Start a refund</a>"), "…and the file keeps the link's words")
}
