import AppKit
import SwiftUI

// One selection across a chat's text (F-768). Each block of Claude's Markdown (a paragraph, a heading, a list item's
// text, a code block, a table cell) and your messages' text is drawn by its own small text view, as before; a drag that
// starts in one now runs on through every block, reply and turn after it, because the selection belongs to the chat's
// scroll view (`ChatSelectionCenter`), not to the text view the drag began in. Copy gives the span as clean text:
// blocks apart by a blank line, list items with their markers, code fenced, tables as Markdown rows
// (`ChatSelectionCopy`). SwiftUI's selectable `Text` (an AppKit field per block, F-159) can't do this: a field's
// selection ends at its edge.

/// Where a text block sits: which Markdown view (`group`: a reply's text segment, your message) and where in it
/// (`path`: the block, then the item or row and cell, then nested blocks). Paths order a group's blocks.
public struct ChatLeafKey: Hashable, Sendable {
    public var group: String
    public var path: [Int]
    public init(group: String, path: [Int]) { self.group = group; self.path = path }
}

/// What a block is, for copying it with others.
public struct ChatLeafInfo: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case text
        case code(language: String?)
        case cell(row: Int, column: Int, header: Bool)
    }
    public var kind: Kind = .text
    /// Put before the block's first line when it is copied from its start (a list marker, `> `), and before its other lines.
    public var prefix = ""
    public var follow = ""
    /// The list, quote or table it belongs to: blocks of one container are copied a line apart, not a blank line.
    public var container: [Int]?
    public init(kind: Kind = .text, prefix: String = "", follow: String = "", container: [Int]? = nil) {
        self.kind = kind; self.prefix = prefix; self.follow = follow; self.container = container
    }
}

/// The copied text of a selection (pure, for DuoChecks).
public enum ChatSelectionCopy {
    public struct Part: Equatable, Sendable {
        public var group: String
        public var info: ChatLeafInfo
        /// The selected text of the block.
        public var text: String
        /// The selection includes the block's first character.
        public var fromStart: Bool
        public init(group: String, info: ChatLeafInfo, text: String, fromStart: Bool) {
            self.group = group; self.info = info; self.text = text; self.fromStart = fromStart
        }
    }

    public static func text(_ parts: [Part]) -> String {
        let parts = parts.filter { !$0.text.isEmpty }
        // Inside one block, the selection is copied as it is.
        if parts.count == 1 { return parts[0].text }
        var pieces: [String] = []
        var i = 0
        while i < parts.count {
            let p = parts[i]
            var run = [p]
            i += 1
            if let c = p.info.container {
                while i < parts.count, parts[i].group == p.group, parts[i].info.container == c { run.append(parts[i]); i += 1 }
            }
            if case .cell = p.info.kind { pieces.append(table(run)) } else { pieces.append(run.map(block).joined(separator: "\n")) }
        }
        return pieces.joined(separator: "\n\n")
    }

    static func block(_ p: Part) -> String {
        var body = p.text
        if case .code(let lang) = p.info.kind {
            if body.hasSuffix("\n") { body.removeLast() }
            body = "```\(lang ?? "")\n\(body)\n```"
        }
        let lines = body.components(separatedBy: "\n")
        return lines.enumerated().map { j, l in (j == 0 ? (p.fromStart ? p.info.prefix : "") : p.info.follow) + l }.joined(separator: "\n")
    }

    static func table(_ cells: [Part]) -> String {
        var rows: [(row: Int, header: Bool, cells: [String])] = []
        for c in cells {
            guard case .cell(let r, _, let h) = c.info.kind else { continue }
            let t = c.text.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "|", with: "\\|")
            if rows.last?.row == r { rows[rows.count - 1].cells.append(t) } else { rows.append((r, h, [t])) }
        }
        var out: [String] = []
        for (k, r) in rows.enumerated() {
            out.append("| " + r.cells.joined(separator: " | ") + " |")
            if r.header, k + 1 < rows.count { out.append("|" + Array(repeating: " --- |", count: r.cells.count).joined()) }
        }
        return out.joined(separator: "\n")
    }
}

/// A chat's selection: every text block in one scroll view (the feed, a plan card's, a side card's) shares it.
@MainActor final class ChatSelectionCenter {
    struct Point: Equatable { var key: ChatLeafKey; var offset: Int }
    final class Entry {
        weak var view: ChatTextLeaf?
        var info: ChatLeafInfo
        var text: String
        var y: CGFloat = 0
        init(info: ChatLeafInfo, text: String) { self.info = info; self.text = text }
    }

    private static let table = NSMapTable<NSView, ChatSelectionCenter>.weakToStrongObjects()

    /// The center for a text view's scroll view (or its window, outside one).
    static func of(_ view: NSView) -> ChatSelectionCenter? {
        guard let owner: NSView = view.enclosingScrollView ?? view.window?.contentView else { return nil }
        if let c = table.object(forKey: owner) { return c }
        let c = ChatSelectionCenter(owner: owner)
        table.setObject(c, forKey: owner)
        return c
    }

    private weak var owner: NSView?
    private var entries: [ChatLeafKey: Entry] = [:]
    private var groupY: [String: CGFloat] = [:]
    private(set) var anchor: Point?
    private(set) var focus: Point?
    nonisolated(unsafe) private var observers: [NSObjectProtocol] = []

    init(owner: NSView) {
        self.owner = owner
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] n in
                let id = (n.object as AnyObject?).map(ObjectIdentifier.init)
                MainActor.assumeIsolated {
                    guard let self, let w = self.owner?.window, id == ObjectIdentifier(w) else { return }
                    self.redraw()
                }
            })
        }
    }

    deinit { for o in observers { NotificationCenter.default.removeObserver(o) } }

    /// The space leaves are ordered in: the scroll view's document, which scrolling doesn't move.
    private var space: NSView? { (owner as? NSScrollView)?.documentView ?? owner }

    // MARK: Leaves

    func register(_ v: ChatTextLeaf) {
        guard let key = v.key else { return }
        let e = entries[key] ?? Entry(info: v.info, text: v.plain)
        e.view = v; e.info = v.info; e.text = v.plain
        entries[key] = e
        locate(e)
    }

    func unregister(_ v: ChatTextLeaf) {
        guard let key = v.key, let e = entries[key], e.view === v else { return }
        locate(e)
        e.view = nil
    }

    func changed(_ v: ChatTextLeaf) {
        guard let key = v.key, let e = entries[key], e.view === v else { register(v); return }
        e.info = v.info; e.text = v.plain
    }

    private func locate(_ e: Entry) {
        guard let v = e.view, let s = space, v.window != nil else { return }
        let r = v.convert(v.bounds, to: s)
        e.y = s.isFlipped ? r.minY : s.bounds.height - r.maxY
    }

    /// Fresh positions for the blocks on screen; a group's place is its highest block's.
    private func refresh() {
        var top: [String: CGFloat] = [:]
        for (k, e) in entries where e.view != nil {
            locate(e)
            top[k.group] = min(top[k.group] ?? .infinity, e.y)
        }
        for (g, y) in top { groupY[g] = y }
    }

    func less(_ a: ChatLeafKey, _ b: ChatLeafKey) -> Bool {
        if a.group == b.group { return a.path.lexicographicallyPrecedes(b.path) }
        let ya = groupY[a.group] ?? 0, yb = groupY[b.group] ?? 0
        return ya != yb ? ya < yb : a.group < b.group
    }

    private func before(_ a: Point, _ b: Point) -> Bool { a.key == b.key ? a.offset < b.offset : less(a.key, b.key) }

    private var span: (Point, Point)? {
        guard let a = anchor, let f = focus, a != f else { return nil }
        return before(a, f) ? (a, f) : (f, a)
    }

    var hasSelection: Bool { span != nil }

    /// The part of a block that's selected.
    func range(for key: ChatLeafKey, length: Int) -> NSRange? {
        guard let (s, e) = span else { return nil }
        if key != s.key, less(key, s.key) { return nil }
        if key != e.key, less(e.key, key) { return nil }
        let lo = key == s.key ? min(s.offset, length) : 0
        let hi = key == e.key ? min(e.offset, length) : length
        return hi > lo ? NSRange(location: lo, length: hi - lo) : nil
    }

    // MARK: Dragging

    func begin(_ p: Point) {
        entries = entries.filter { $0.value.view != nil }   // blocks gone from the feed drop out with a new selection
        refresh()
        anchor = p; focus = p
        redraw()
    }

    func select(from a: Point, to f: Point) {
        refresh()
        anchor = a; focus = f
        redraw()
    }

    func extend(to windowPoint: NSPoint) {
        guard anchor != nil, let p = point(at: windowPoint) else { return }
        focus = p
        redraw()
    }

    func clear() {
        guard anchor != nil else { return }
        anchor = nil; focus = nil
        redraw()
    }

    /// The selection point under a window point: in the block there, or at the edge of the nearest block before it.
    func point(at p: NSPoint) -> Point? {
        refresh()
        let live = entries.values.compactMap { e -> (ChatLeafKey, ChatTextLeaf)? in e.view.flatMap { v in v.key.map { ($0, v) } } }
            .sorted { less($0.0, $1.0) }
        guard let first = live.first else { return nil }
        var best: Point?
        for (k, v) in live {
            let f = v.convert(v.bounds, to: nil)
            if f.contains(p) { return Point(key: k, offset: v.index(atWindowPoint: p)) }
            let band = p.y >= f.minY && p.y <= f.maxY
            if p.y < f.minY || (band && p.x > f.maxX) {
                best = Point(key: k, offset: v.plain.utf16.count)
            } else if band, p.x < f.minX, best == nil {
                best = Point(key: k, offset: 0)
            }
        }
        return best ?? Point(key: first.0, offset: 0)
    }

    func selectGroup(_ group: String) {
        let keys = entries.keys.filter { $0.group == group }.sorted { less($0, $1) }
        guard let a = keys.first, let b = keys.last, let e = entries[b] else { return }
        select(from: Point(key: a, offset: 0), to: Point(key: b, offset: e.text.utf16.count))
    }

    func redraw() {
        for e in entries.values { e.view?.selectionChanged() }
    }

    /// Whether the selection is drawn in the accent (the window is key and one of these blocks has the keyboard).
    /// The harness's `chat-key-look`: draw as a key window would, for a capture taken where no window can be key
    /// (a background run, a locked screen). Never set by the app.
    static var drawAsKey = false

    var emphasized: Bool {
        guard let w = owner?.window, w.isKeyWindow || Self.drawAsKey, let fr = w.firstResponder as? ChatTextLeaf else { return false }
        return fr.center === self
    }

    // MARK: Copy

    func copiedText() -> String {
        guard span != nil else { return "" }
        var parts: [ChatSelectionCopy.Part] = []
        for (k, entry) in entries.sorted(by: { less($0.key, $1.key) }) {
            let text = entry.text as NSString
            guard let r = range(for: k, length: text.length) else { continue }
            parts.append(.init(group: k.group, info: entry.info, text: text.substring(with: r), fromStart: r.location == 0))
        }
        return ChatSelectionCopy.text(parts)
    }

    /// Where Copy writes: the general pasteboard; a private one in the harness, so a test never touches the user's clipboard.
    static var pasteboard = NSPasteboard.general

    func copy() {
        let t = copiedText()
        guard !t.isEmpty else { return }
        let pb = Self.pasteboard
        pb.clearContents()
        pb.setString(t, forType: .string)
    }
}

/// One block's text: not editable, drawn as SwiftUI drew `Text` (glyphs placed to the pixel, F-768), selected
/// through its chat's `ChatSelectionCenter`.
final class ChatTextLeaf: NSTextView {
    var key: ChatLeafKey?
    var info = ChatLeafInfo()
    var plain = ""
    var open: ((URL) -> Void)?
    private(set) weak var center: ChatSelectionCenter?
    private var dragged = false
    private var downLink: URL?
    private var shown: NSRange?
    private var shownText: NSAttributedString?
    private var ownedStorage: NSTextStorage?

    static func make() -> ChatTextLeaf {
        // The text system built once, with its own layout manager (cheaper than NSTextView's default, then a swap).
        let storage = NSTextStorage(), layout = ChatLeafLayout()
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        let v = ChatTextLeaf(frame: .zero, textContainer: container)
        v.ownedStorage = storage   // a text view made on a container doesn't keep its text system alive
        v.isEditable = false
        v.isSelectable = true
        v.isRichText = true
        v.drawsBackground = false
        v.textContainerInset = .zero
        v.textContainer?.lineFragmentPadding = 0
        v.textContainer?.widthTracksTextView = true
        v.isVerticallyResizable = false
        v.isHorizontallyResizable = false
        v.allowsUndo = false
        v.usesFontPanel = false
        v.isAutomaticLinkDetectionEnabled = false
        v.linkTextAttributes = [.cursor: NSCursor.pointingHand]
        v.focusRingType = .none
        v.setAccessibilityRole(.staticText)
        return v
    }

    func set(_ text: NSAttributedString, plain: String, key: ChatLeafKey, info: ChatLeafInfo) {
        let keyChanged = key != self.key
        if keyChanged, let c = center { c.unregister(self) }
        if text !== shownText { textStorage?.setAttributedString(text) }   // memoized: the same text is the same object
        shownText = text
        self.plain = plain; self.key = key; self.info = info
        if keyChanged { center?.register(self) } else { center?.changed(self) }
        selectionChanged()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            center?.unregister(self)
            center = nil
        } else {
            let c = ChatSelectionCenter.of(self)
            if c !== center { center?.unregister(self) }
            center = c
            c?.register(self)
            selectionChanged()
        }
    }

    func selectionChanged() {
        let r = key.flatMap { center?.range(for: $0, length: textStorage?.length ?? 0) }
        if r != shown || r != nil { shown = r; needsDisplay = true }
    }

    // MARK: Drawing

    override func draw(_ dirty: NSRect) {
        if let r = shown, let lm = layoutManager, let tc = textContainer {
            let color = center?.emphasized == true ? NSColor.selectedTextBackgroundColor : NSColor.unemphasizedSelectedTextBackgroundColor
            color.setFill()
            let glyphs = lm.glyphRange(forCharacterRange: r, actualCharacterRange: nil)
            lm.enumerateEnclosingRects(forGlyphRange: glyphs, withinSelectedGlyphRange: glyphs, in: tc) { rect, _ in
                rect.offsetBy(dx: self.textContainerOrigin.x, dy: self.textContainerOrigin.y).fill()
            }
        }
        super.draw(dirty)
    }

    // NSTextView's own selection stays empty: the center's is drawn above.
    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        super.setSelectedRanges([NSValue(range: NSRange(location: min(ranges.first?.rangeValue.location ?? 0, textStorage?.length ?? 0), length: 0))],
                                affinity: affinity, stillSelecting: stillSelecting)
    }
    override var shouldDrawInsertionPoint: Bool { false }
    override var acceptsFirstResponder: Bool { true }

    // MARK: Mouse

    func index(atWindowPoint p: NSPoint) -> Int {
        let i = characterIndexForInsertion(at: convert(p, from: nil))
        return min(max(0, i), textStorage?.length ?? 0)
    }

    override func mouseDown(with e: NSEvent) {
        guard let center, let key else { return super.mouseDown(with: e) }
        window?.makeFirstResponder(self)
        dragged = false
        downLink = link(atWindowPoint: e.locationInWindow)
        let i = index(atWindowPoint: e.locationInWindow)
        if e.clickCount >= 2 {
            let r = selectionRange(forProposedRange: NSRange(location: min(i, max(0, (textStorage?.length ?? 1) - 1)), length: 0),
                                   granularity: e.clickCount == 2 ? .selectByWord : .selectByParagraph)
            center.select(from: .init(key: key, offset: r.location), to: .init(key: key, offset: NSMaxRange(r)))
            downLink = nil
            return
        }
        if e.modifierFlags.contains(.shift), center.anchor != nil {
            center.extend(to: e.locationInWindow)
            return
        }
        center.begin(.init(key: key, offset: i))
    }

    override func mouseDragged(with e: NSEvent) {
        guard let center else { return super.mouseDragged(with: e) }
        dragged = true
        autoscroll(with: e)
        center.extend(to: e.locationInWindow)
    }

    override func mouseUp(with e: NSEvent) {
        guard center != nil else { return super.mouseUp(with: e) }
        if !dragged, let url = downLink, link(atWindowPoint: e.locationInWindow) == url {
            if let open { open(url) } else { NSWorkspace.shared.open(url) }
        }
        downLink = nil
    }

    /// The link under a window point, if the point is on its glyphs.
    func link(atWindowPoint wp: NSPoint) -> URL? {
        guard let lm = layoutManager, let tc = textContainer, let ts = textStorage, ts.length > 0 else { return nil }
        let p = convert(wp, from: nil)
        let q = NSPoint(x: p.x - textContainerOrigin.x, y: p.y - textContainerOrigin.y)
        var fraction: CGFloat = 0
        let g = lm.glyphIndex(for: q, in: tc, fractionOfDistanceThroughGlyph: &fraction)
        guard lm.boundingRect(forGlyphRange: NSRange(location: g, length: 1), in: tc).insetBy(dx: -1, dy: -1).contains(q) else { return nil }
        let i = lm.characterIndexForGlyph(at: g)
        guard i < ts.length else { return nil }
        switch ts.attribute(.link, at: i, effectiveRange: nil) {
        case let u as URL: return u
        case let s as String: return URL(string: s)
        default: return nil
        }
    }

    // MARK: Keyboard and menu

    override func copy(_ sender: Any?) { center?.copy() }
    override func selectAll(_ sender: Any?) { if let key { center?.selectGroup(key.group) } }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(copy(_:)) { return center?.hasSelection == true }
        if item.action == #selector(selectAll(_:)) { return true }
        return super.validateUserInterfaceItem(item)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let m = NSMenu()
        m.addItem(withTitle: "Copy", action: #selector(copy(_:)), keyEquivalent: "")
        // Look Up the selection (or the word under the pointer), as the text field's menu offered.
        let p = convert(event.locationInWindow, from: nil)
        if let (word, at) = lookUpTarget(at: p) {
            let item = m.addItem(withTitle: "Look Up “\(word.count > 24 ? String(word.prefix(23)) + "…" : word)”", action: #selector(lookUpChosen(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = [word, NSValue(point: at)]
        }
        return m
    }

    /// What Look Up shows: this block's selected text, else the word under the pointer; and where its first glyph sits.
    func lookUpTarget(at p: NSPoint) -> (String, NSPoint)? {
        guard let ts = textStorage, ts.length > 0, let lm = layoutManager, let tc = textContainer else { return nil }
        var r = key.flatMap { center?.range(for: $0, length: ts.length) }
        if r == nil {
            let i = min(characterIndexForInsertion(at: p), ts.length - 1)
            r = selectionRange(forProposedRange: NSRange(location: max(0, i), length: 0), granularity: .selectByWord)
        }
        guard let range = r, range.length > 0 else { return nil }
        let word = (ts.string as NSString).substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !word.isEmpty else { return nil }
        let g = lm.glyphIndexForCharacter(at: range.location)
        let frag = lm.lineFragmentRect(forGlyphAt: g, effectiveRange: nil)
        let at = NSPoint(x: frag.minX + lm.location(forGlyphAt: g).x, y: frag.minY + lm.location(forGlyphAt: g).y)
        return (word, at)
    }

    @objc func lookUpChosen(_ sender: NSMenuItem) {
        guard let pair = sender.representedObject as? [Any], let word = pair.first as? String, let at = (pair.last as? NSValue)?.pointValue,
              let ts = textStorage, ts.length > 0 else { return }
        let attrs = ts.attributes(at: 0, effectiveRange: nil).filter { $0.key == .font || $0.key == .foregroundColor }
        showDefinition(for: NSAttributedString(string: word, attributes: attrs), at: at)
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        // Clicking into the composer (or anything but another block of this chat) ends the selection.
        DispatchQueue.main.async { [weak self] in
            guard let self, let w = self.window else { return }
            if let other = w.firstResponder as? ChatTextLeaf, other.center === self.center { return }
            if w.firstResponder === self { return }
            self.center?.clear()
        }
        return ok
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        center?.redraw()
        return ok
    }
}

/// Draws two things as SwiftUI's `Text` drew them (F-768): inline code's ground only behind the run's own glyph box
/// (AppKit fills the whole 22 pt line), and a link's underline a point lower.
final class ChatLeafLayout: NSLayoutManager {
    override func fillBackgroundRectArray(_ rects: UnsafePointer<NSRect>, count: Int, forCharacterRange range: NSRange, color: NSColor) {
        guard let ts = textStorage, let tc = textContainers.first, range.location < ts.length else {
            return super.fillBackgroundRectArray(rects, count: count, forCharacterRange: range, color: color)
        }
        var out: [NSRect] = []
        for k in 0..<count {
            let r = rects[k]
            let g = glyphIndex(for: NSPoint(x: r.midX, y: r.midY), in: tc)
            var lineGlyphs = NSRange()
            let frag = lineFragmentRect(forGlyphAt: g, effectiveRange: &lineGlyphs)
            // `Text` grounds the run to the line's tallest face (the paragraph's, not the smaller mono): measured, F-768.
            var up: CGFloat = 0, down: CGFloat = 0
            ts.enumerateAttribute(.font, in: characterRange(forGlyphRange: lineGlyphs, actualGlyphRange: nil)) { f, _, _ in
                guard let f = f as? NSFont else { return }
                up = max(up, f.ascender); down = max(down, -f.descender)
            }
            let base = frag.minY + location(forGlyphAt: g).y   // the drawn baseline (its baselineOffset already applied)
            out.append(NSRect(x: r.minX, y: base - up, width: r.width, height: up + down))   // no inset: container and view coordinates agree
        }
        out.withUnsafeBufferPointer { super.fillBackgroundRectArray($0.baseAddress!, count: count, forCharacterRange: range, color: color) }
    }

    override func drawUnderline(forGlyphRange glyphRange: NSRange, underlineType: NSUnderlineStyle, baselineOffset: CGFloat, lineFragmentRect: NSRect,
                                lineFragmentGlyphRange: NSRange, containerOrigin: NSPoint) {
        // A point lower, where `Text` draws it (measured: AppKit's sits 2 px higher at 2x). The offset argument doesn't move it.
        NSGraphicsContext.saveGraphicsState()
        let t = NSAffineTransform(); t.translateX(by: 0, yBy: 1); t.concat()
        super.drawUnderline(forGlyphRange: glyphRange, underlineType: underlineType, baselineOffset: baselineOffset, lineFragmentRect: lineFragmentRect,
                            lineFragmentGlyphRange: lineFragmentGlyphRange, containerOrigin: containerOrigin)
        NSGraphicsContext.restoreGraphicsState()
    }
}

// MARK: - SwiftUI

/// A block's text in SwiftUI: a `ChatTextLeaf` sized as SwiftUI's `Text` would be (lines × line height).
struct ChatLeafText: NSViewRepresentable {
    let text: NSAttributedString
    let plain: String
    let key: ChatLeafKey
    let info: ChatLeafInfo
    /// Identifies `text` for measuring (its style, colour and source).
    let measureKey: String

    func makeNSView(context: Context) -> ChatTextLeaf {
        let v = ChatTextLeaf.make()
        v.set(text, plain: plain, key: key, info: info)
        return v
    }

    func updateNSView(_ v: ChatTextLeaf, context: Context) {
        let openURL = context.environment.openURL
        v.open = { openURL($0) }
        v.set(text, plain: plain, key: key, info: info)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ChatTextLeaf, context: Context) -> CGSize? {
        ChatLeafMeasure.size(text, key: measureKey, width: proposal.width)
    }
}

extension View {
    /// A leaf's first baseline where SwiftUI's `Text` of the style reports its own, so a list marker beside it lines up
    /// as before (an AppKit view reports none). The glyphs are already drawn where `Text` drew them.
    func baseline(_ style: DuoTextStyle) -> some View {
        alignmentGuide(.firstTextBaseline) { _ in ChatLeafStyle.firstBaseline(style.spec) }
    }
}

/// Measures leaves off a shared text system, so measuring never disturbs a view's layout; memoized by text and width.
@MainActor enum ChatLeafMeasure {
    private static let storage = NSTextStorage()
    private static let layout: NSLayoutManager = {
        let l = NSLayoutManager()
        storage.addLayoutManager(l)
        l.addTextContainer(container)
        return l
    }()
    private static let container: NSTextContainer = {
        let c = NSTextContainer(size: NSSize(width: 1, height: CGFloat.greatestFiniteMagnitude))
        c.lineFragmentPadding = 0
        return c
    }()
    private static let memo = ChatMemo<NSValue>(limit: 8000)

    static func size(_ text: NSAttributedString, key: String, width: CGFloat?) -> CGSize {
        let w = width.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        let k = "\(w.map { String(Int(($0 * 4).rounded())) } ?? "ideal")\u{1}\(key)"
        return memo.value(k) { NSValue(size: measure(text, width: w)) }.sizeValue
    }

    private static func measure(_ text: NSAttributedString, width: CGFloat?) -> CGSize {
        _ = layout
        container.size = NSSize(width: width ?? 1e7, height: .greatestFiniteMagnitude)
        storage.setAttributedString(text)
        layout.ensureLayout(for: container)
        let used = layout.usedRect(for: container)
        // An empty block still takes one line, as an empty `Text` does.
        let line = (text.length > 0 ? text.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle : nil)?.minimumLineHeight ?? 0
        // As `Text` does: as wide as its longest line, at most what's offered.
        return CGSize(width: min(ceil(used.width), width ?? .infinity), height: max(ceil(used.height), line))
    }
}

/// The AppKit text of a block, styled as `ChatInlineText` styles SwiftUI's (F-768).
@MainActor enum ChatLeafStyle {
    static let memo = ChatMemo<NSAttributedString>(limit: 8000)

    /// Glyphs where SwiftUI's exact line height puts them: AppKit keeps a fixed line's extra leading above the glyphs,
    /// SwiftUI below them, then `duoText` moves them down by `baselineShift`.
    static func baselineOffset(_ spec: DuoTextSpec) -> CGFloat { (spec.extraLeading - spec.baselineShift).rounded(.down) }

    static func firstBaseline(_ s: DuoTextSpec) -> CGFloat {
        s.nsFont.ascender.rounded(.up)   // what `Text` reports with an exact line height, measured at every chat style (F-768)
    }

    static func paragraph(_ spec: DuoTextSpec) -> NSParagraphStyle {
        let p = NSMutableParagraphStyle()
        p.minimumLineHeight = spec.lineHeight; p.maximumLineHeight = spec.lineHeight
        p.lineBreakMode = .byWordWrapping
        return p
    }

    static func font(_ spec: DuoTextSpec, weight: Font.Weight? = nil) -> NSFont {
        spec.withWeight(weight).nsFont
    }

    /// Inline Markdown, as `ChatInlineText.styledUncached` styles it.
    static func inline(_ text: String, style: DuoTextStyle, color: NSColor, caret: Bool) -> NSAttributedString {
        memo.value("i\u{1}\(style)\u{1}\(color.hash)\u{1}\(caret)\u{1}" + text) { inlineUncached(text, style: style, color: color, caret: caret) }
    }

    static func inlineUncached(_ text: String, style: DuoTextStyle, color: NSColor, caret: Bool) -> NSAttributedString {
        let spec = style.spec
        let a = ChatMarkdown.inline(text)
        let out = NSMutableAttributedString()
        let base: [NSAttributedString.Key: Any] = [.paragraphStyle: paragraph(spec), .baselineOffset: baselineOffset(spec), .tracking: spec.tracking]
        let mono = NSFont.monospacedSystemFont(ofSize: DuoTextStyle.chatInlineCode.spec.size, weight: .regular)
        for run in a.runs {
            var attrs = base
            var f = font(spec)
            var fg = color
            let intent = run.inlinePresentationIntent
            if intent?.contains(.code) == true {
                f = mono
                if run.link == nil { attrs[.backgroundColor] = DuoNSColor.chatGround }
            }
            if intent?.contains(.stronglyEmphasized) == true { f = .systemFont(ofSize: spec.size, weight: .semibold) }
            if intent?.contains(.emphasized) == true { f = italic(.systemFont(ofSize: spec.size, weight: spec.weight.nsWeight)) }
            if let link = run.link {
                fg = DuoNSColor.text
                attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
                attrs[.underlineColor] = DuoNSColor.controlEdge
                attrs[.link] = link
                if link.scheme == "duo-file", intent?.contains(.code) != true { f = mono }
            }
            attrs[.font] = f
            attrs[.foregroundColor] = fg
            out.append(NSAttributedString(string: String(a[run.range].characters), attributes: attrs))
        }
        if caret { out.append(caretGlyph(spec)) }
        return out
    }

    /// A table cell: Foundation's inline Markdown as SwiftUI's `Text` draws it unstyled (bold, italic, code in mono).
    static func cell(_ text: String, style: DuoTextStyle, color: NSColor) -> NSAttributedString {
        memo.value("c\u{1}\(style)\u{1}\(color.hash)\u{1}" + text) {
            let spec = style.spec
            let out = NSMutableAttributedString()
            let a = ChatMarkdown.inline(text)
            for run in a.runs {
                let intent = run.inlinePresentationIntent
                var f = font(spec)
                if intent?.contains(.code) == true { f = .monospacedSystemFont(ofSize: spec.size, weight: spec.weight.nsWeight) }
                if intent?.contains(.stronglyEmphasized) == true { f = NSFontManager.shared.convert(f, toHaveTrait: .boldFontMask) }
                if intent?.contains(.emphasized) == true { f = italic(f) }
                var attrs: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: color, .paragraphStyle: paragraph(spec),
                                                            .baselineOffset: baselineOffset(spec), .tracking: spec.tracking]
                if let link = run.link { attrs[.link] = link }
                out.append(NSAttributedString(string: String(a[run.range].characters), attributes: attrs))
            }
            return out
        }
    }

    /// Plain text (code) in one face.
    static func plain(_ text: String, style: DuoTextStyle, color: NSColor) -> NSAttributedString {
        memo.value("p\u{1}\(style)\u{1}\(color.hash)\u{1}" + text) {
            let spec = style.spec
            return NSAttributedString(string: text, attributes: [.font: font(spec), .foregroundColor: color, .paragraphStyle: paragraph(spec),
                                                                 .baselineOffset: baselineOffset(spec), .tracking: spec.tracking])
        }
    }

    static func italic(_ f: NSFont) -> NSFont {
        NSFont(descriptor: f.fontDescriptor.withSymbolicTraits(f.fontDescriptor.symbolicTraits.union(.italic)), size: f.pointSize) ?? f
    }

    /// The streaming caret, `poweron` at body size in `text`, as ChatInlineText draws it.
    static func caretGlyph(_ spec: DuoTextSpec) -> NSAttributedString {
        let cfg = NSImage.SymbolConfiguration(pointSize: DuoTextStyle.body.spec.size, weight: .regular).applying(.init(paletteColors: [DuoNSColor.text]))
        let att = NSTextAttachment()
        if let img = NSImage(systemSymbolName: "poweron", accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
            att.image = img
            att.bounds = CGRect(x: 0, y: -2, width: img.size.width, height: img.size.height)   // where `Text` sets the symbol: measured, F-768
        }
        let s = NSMutableAttributedString(attachment: att)
        s.addAttributes([.paragraphStyle: paragraph(spec), .baselineOffset: baselineOffset(spec)], range: NSRange(location: 0, length: s.length))
        return s
    }
}

/// Whether chat's text is drawn by `ChatTextLeaf` (on) or SwiftUI's `Text`, each block selectable alone (`DUO_CHAT_SPAN=0`,
/// for measuring against; and for `ImageRenderer`, which can't draw AppKit views).
enum ChatSpan {
    static let on = ProcessInfo.processInfo.environment["DUO_CHAT_SPAN"] != "0"
}
