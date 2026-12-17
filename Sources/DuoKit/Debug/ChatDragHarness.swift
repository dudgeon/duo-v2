import AppKit

extension ChatTextLeaf {
    /// For `--then chat-drag:<from>|<to>[|shift:<text>]` (F-768): presses at the start of `from`, drags to the end of `to`
    /// in steps, lets go, then (with `shift:`) shift-clicks at the end of that text, as a hand would; writes what Copy would
    /// put on the pasteboard to stderr. The pasteboard itself is left alone.
    static func harnessDrag(_ args: [String]) {
        func log(_ s: String) { FileHandle.standardError.write(Data("chat-drag: \(s)\n".utf8)) }
        guard args.count >= 2 else { return log("needs <from>|<to>") }
        let leaves = NSApp.windows.flatMap { w in w.contentView.map { all(in: $0) } ?? [] }
        func find(_ t: String, end: Bool) -> (ChatTextLeaf, NSPoint)? {
            for v in leaves {
                let r = (v.plain as NSString).range(of: t)
                guard r.location != NSNotFound, let lm = v.layoutManager, let tc = v.textContainer else { continue }
                let i = end ? NSMaxRange(r) - 1 : r.location
                let g = lm.glyphRange(forCharacterRange: NSRange(location: i, length: 1), actualCharacterRange: nil)
                let box = lm.boundingRect(forGlyphRange: g, in: tc)
                let p = NSPoint(x: end ? box.maxX - 0.5 : box.minX + 0.5, y: box.midY)
                return (v, v.convert(p, to: nil))
            }
            return nil
        }
        guard let (a, pa) = find(args[0], end: false), let (_, pb) = find(args[1], end: true), let w = a.window else {
            return log("text not found among \(leaves.count) blocks")
        }
        func event(_ type: NSEvent.EventType, _ p: NSPoint, _ mods: NSEvent.ModifierFlags = []) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: p, modifierFlags: mods, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                               context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        a.mouseDown(with: event(.leftMouseDown, pa))
        for k in 1...8 {
            let f = CGFloat(k) / 8
            a.mouseDragged(with: event(.leftMouseDragged, NSPoint(x: pa.x + (pb.x - pa.x) * f, y: pa.y + (pb.y - pa.y) * f)))
        }
        a.mouseUp(with: event(.leftMouseUp, pb))
        if args.count > 2, args[2].hasPrefix("shift:"), let (c, pc) = find(String(args[2].dropFirst(6)), end: true) {
            c.mouseDown(with: event(.leftMouseDown, pc, .shift))
            c.mouseUp(with: event(.leftMouseUp, pc, .shift))
        }
        let center = a.center
        let lit = leaves.filter { v in v.key.flatMap { center?.range(for: $0, length: v.textStorage?.length ?? 0) } != nil }.count
        let space = a.enclosingScrollView.map { String(describing: type(of: $0)) } ?? "window"
        log("space=\(space) blocks=\(leaves.count) selected=\(lit) firstResponder=\(w.firstResponder is ChatTextLeaf)")
        log("copied=\((center?.copiedText() ?? "").debugDescription)")
    }

    private static func all(in v: NSView) -> [ChatTextLeaf] {
        (v as? ChatTextLeaf).map { [$0] } ?? v.subviews.flatMap { all(in: $0) }
    }
}
