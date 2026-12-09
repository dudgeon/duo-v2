import Foundation

// Review comments on an HTML page (DL-354, K2): the comment is DL-236's CriticMarkup inside an HTML comment, on its own
// line just before the element it is about, so no browser ever shows it:
//
//     <!-- {>>@geoff 2026-12-08 #c1: @claude make this green<<} -->
//     <a class="cta" href="#start">Start a refund</a>
//
// Replies and closing lines go inside the same HTML comment, so `Review`'s own operations work on the text. Only what
// is inside an HTML comment is read: the page's words and scripts are never taken for marks.

extension Review {
    public static func isHTML(_ file: String) -> Bool { ["html", "htm"].contains((file as NSString).pathExtension.lowercased()) }

    private struct Tag { var name: String; var close: Bool; var range: NSRange }

    /// The page's comments and start tags, as a browser's tokenizer finds them (raw-text elements skipped whole).
    private static func htmlScan(_ text: String) -> (comments: [NSRange], tags: [Tag]) {
        let ns = text as NSString
        let re = try! NSRegularExpression(pattern: #"<!--[\s\S]*?(?:-->|$)|<(script|style|textarea|title)\b(?:"[^"]*"|'[^']*'|[^'">])*>[\s\S]*?(?:</\1\s*>|$)|<(/?)([a-zA-Z][^\s/>]*)(?:=\s*"[^"]*"|=\s*'[^']*'|[^>])*>"#, options: [.caseInsensitive])
        var comments: [NSRange] = [], tags: [Tag] = []
        var templates = 0
        for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            if m.range(at: 1).location != NSNotFound {
                if templates == 0 { tags.append(Tag(name: ns.substring(with: m.range(at: 1)).lowercased(), close: false, range: m.range)) }
            } else if m.range(at: 3).location != NSNotFound {
                let name = ns.substring(with: m.range(at: 3)).lowercased()
                let close = m.range(at: 2).length > 0
                if close, name == "template" { templates = max(0, templates - 1) }
                if !close, templates == 0 { tags.append(Tag(name: name, close: false, range: m.range)) }
                if !close, name == "template" { templates += 1 }
            } else {
                comments.append(m.range)
            }
        }
        return (comments, tags)
    }

    /// The text with everything outside HTML comments blanked (same length, same lines), for `parse`.
    private static func commentsOnly(_ text: String) -> String {
        let ns = text as NSString
        var units = [unichar](repeating: 32, count: ns.length)
        for i in 0..<ns.length where ns.character(at: i) == 10 { units[i] = 10 }
        for r in htmlScan(text).comments { for i in r.location..<NSMaxRange(r) { units[i] = ns.character(at: i) } }
        return String(utf16CodeUnits: units, count: units.count)
    }

    /// The page's threads, each anchored on the start tag of the element after its comment.
    public static func parseHTML(_ text: String) -> Parsed {
        var p = parse(commentsOnly(text))
        let ns = text as NSString
        let tags = htmlScan(text).tags
        for i in p.threads.indices {
            if let t = tags.first(where: { $0.range.location >= NSMaxRange(p.threads[i].range) }) {
                let line = ns.substring(with: t.range)
                let tagOnly = line.firstIndex(of: ">").map { String(line[...$0]) } ?? line
                p.threads[i].anchor = tagOnly.count > 160 ? String(tagOnly.prefix(160)) + "…" : tagOnly
            }
        }
        p.suggestions = []
        return p
    }

    /// A comment's text can't end the HTML comment that holds it.
    public static func htmlSafe(_ body: String) -> String {
        var out = body
        while out.contains("--") { out = out.replacingOccurrences(of: "--", with: "- -") }
        return out
    }

    /// A new thread on the `index`th element named `tag`: `count` is how many the page shows, and a different number in
    /// the file means a script made or removed some, so the place can't be trusted.
    public static func addHTMLComment(to text: String, tag: String, index: Int, count: Int?, author: String, date: String, body: String) throws -> Result {
        let all = htmlScan(text).tags.filter { $0.name == tag.lowercased() }
        guard index >= 0, index < all.count, count == nil || count == all.count else {
            throw Failure("that <\(tag)> isn't in the file as the page shows it (a script made it): comment on the element around it")
        }
        let ns = text as NSString
        let at = all[index].range.location
        let line = ns.lineRange(for: NSRange(location: at, length: 0))
        let before = ns.substring(with: NSRange(location: line.location, length: at - line.location))
        let id = nextID("c", in: commentsOnly(text))
        let mark = "<!-- " + comment(author: author, date: date, id: id, text: htmlSafe(body)) + " -->"
        let newline = ns.range(of: "\r\n").location != NSNotFound ? "\r\n" : "\n"
        // On its own line, indented as the element is; an element mid-line gets it right before its tag.
        let insert = before.allSatisfy(\.isWhitespace) ? before + mark + newline : mark
        let where_ = before.allSatisfy(\.isWhitespace) ? line.location : at
        let new = ns.replacingCharacters(in: NSRange(location: where_, length: 0), with: insert)
        return Result(text: new, id: id, summary: "Commented on <\(tag.lowercased())> as #\(id).")
    }

    /// `Review`'s reply, close, reopen or delete, applied to a page: only marks inside HTML comments count, and a
    /// thread deleted whole takes its emptied HTML comment (and its line) with it.
    public static func editHTML(_ text: String, _ op: (String) throws -> Result) throws -> Result {
        // The operation runs on the comments alone, then its change is carried to the page.
        let masked = commentsOnly(text)
        let r = try op(masked)
        let a = Array(masked.utf16), b = Array(r.text.utf16)
        var head = 0
        while head < a.count, head < b.count, a[head] == b[head] { head += 1 }
        var tail = 0
        while tail < a.count - head, tail < b.count - head, a[a.count - 1 - tail] == b[b.count - 1 - tail] { tail += 1 }
        let insert = String(utf16CodeUnits: Array(b[head..<(b.count - tail)]), count: b.count - tail - head)
        var new = (text as NSString).replacingCharacters(in: NSRange(location: head, length: a.count - tail - head), with: insert)
        new = new.replacingOccurrences(of: #"(?m)^[ \t]*<!--[ \t]*-->[ \t]*\r?\n"#, with: "", options: .regularExpression)
        new = new.replacingOccurrences(of: #"<!--[ \t]*-->"#, with: "", options: .regularExpression)
        return Result(text: new, id: r.id, summary: r.summary)
    }
}
