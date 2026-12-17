import AppKit

extension ChatTextLeaf {
    /// For `--then chat-drag:<from>|<to>[|shift:<text>]` (F-768): presses at the start of `from`, drags to the end of `to`
    /// in steps, lets go, then (with `shift:`) shift-clicks at the end of that text, as a hand would; writes what Copy would
    /// put on the pasteboard to stderr. The pasteboard itself is left alone.
    /// `send`: through the window's own event dispatch (hit-testing, the view that took the press gets the drags), as
    /// the visible check does (F-768); otherwise straight to the text view.
    static func harnessDrag(_ args: [String], send: Bool = false) {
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
        func deliver(_ v: ChatTextLeaf, _ e: NSEvent) {
            if send { w.sendEvent(e); return }
            switch e.type {
            case .leftMouseDown: v.mouseDown(with: e)
            case .leftMouseDragged: v.mouseDragged(with: e)
            default: v.mouseUp(with: e)
            }
        }
        if send, let cv = w.contentView {
            let hit = cv.hitTest(cv.superview?.convert(pa, from: nil) ?? pa)
            var chain: [String] = []; var x: NSView? = a
            while let v = x, chain.count < 12 { chain.append(String(describing: type(of: v))); x = v.superview }
            let own = a.superview.map { a.hitTest($0.convert(pa, from: nil)) }
            log("hit=\(hit.map { String(describing: type(of: $0)) } ?? "nil") hitIsAncestor=\(hit.map { a.isDescendant(of: $0) } ?? false) leafHit=\(String(describing: own.map { $0.map { type(of: $0) } })) leafFrame=\(a.convert(a.bounds, to: nil)) p=\(pa)")
            log("chain=\(chain)")
            if let h = hit { log("hitFrame=\(h.convert(h.bounds, to: nil)) subviews=\(h.subviews.map { String(describing: type(of: $0)) })") }
        }
        deliver(a, event(.leftMouseDown, pa))
        for k in 1...8 {
            let f = CGFloat(k) / 8
            deliver(a, event(.leftMouseDragged, NSPoint(x: pa.x + (pb.x - pa.x) * f, y: pa.y + (pb.y - pa.y) * f)))
        }
        deliver(a, event(.leftMouseUp, pb))
        if args.count > 2, args[2].hasPrefix("shift:"), let (c, pc) = find(String(args[2].dropFirst(6)), end: true) {
            deliver(c, event(.leftMouseDown, pc, .shift))
            deliver(c, event(.leftMouseUp, pc, .shift))
        }
        let center = a.center
        let lit = leaves.filter { v in v.key.flatMap { center?.range(for: $0, length: v.textStorage?.length ?? 0) } != nil }.count
        if send, lit == 0 {   // a window that isn't key takes the first click to activate: say so, and drag the view itself
            log("dispatch selected nothing (key=\(w.isKeyWindow)); delivering to the view")
            return harnessDrag(args, send: false)
        }
        let space = a.enclosingScrollView.map { String(describing: type(of: $0)) } ?? "window"
        log("space=\(space) blocks=\(leaves.count) selected=\(lit) firstResponder=\(w.firstResponder is ChatTextLeaf)")
        log("copied=\((center?.copiedText() ?? "").debugDescription)")
        log("key=\(w.isKeyWindow) active=\(NSApp.isActive) accent=\(center?.emphasized == true)")
    }

    /// For `--then chat-copy-key`: ⌘C through the app's own menu, into a private pasteboard (never the user's); logs what landed.
    static func harnessCopyKey() {
        // The test's own pasteboard for the rest of the run (the app quits after), so a late menu action can't reach the user's.
        let pb = NSPasteboard(name: NSPasteboard.Name("duo.test.chat-copy"))
        pb.clearContents()
        ChatSelectionCenter.pasteboard = pb
        func log(_ s: String) { FileHandle.standardError.write(Data("chat-copy-key: \(s)\n".utf8)) }
        let w = NSApp.keyWindow ?? NSApp.windows.first { $0.isVisible }
        let item = NSApp.mainMenu?.items.compactMap { $0.submenu }.flatMap { $0.items }.first { $0.keyEquivalent == "c" && $0.keyEquivalentModifierMask == .command }
        let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: ProcessInfo.processInfo.systemUptime,
                                 windowNumber: w?.windowNumber ?? 0, context: nil, characters: "c", charactersIgnoringModifiers: "c", isARepeat: false, keyCode: 8)!
        let handled = NSApp.mainMenu?.performKeyEquivalent(with: e) ?? false
        log("menu item=\(item?.title ?? "none") action=\(item?.action.map { NSStringFromSelector($0) } ?? "nil") handled=\(handled) responder=\(String(describing: w?.firstResponder.map { type(of: $0) }))")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            let viaKey = pb.string(forType: .string) ?? ""
            log("via ⌘C pasted=\(viaKey.debugDescription)")
            if viaKey.isEmpty {
                let sent = NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: item)
                log("via responder chain sent=\(sent) pasted=\((pb.string(forType: .string) ?? "").debugDescription)")
                if !sent, let r = w?.firstResponder {   // no key window (a background run): to the window's own first responder
                    let direct = NSApp.sendAction(#selector(NSText.copy(_:)), to: r, from: item)
                    log("via first responder (not key) sent=\(direct) pasted=\((pb.string(forType: .string) ?? "").debugDescription)")
                }
            }
        }
    }

    /// For `--then chat-menu:<text>`: the right-click menu on the block holding the text, its items logged.
    static func harnessMenu(_ text: String) {
        let leaves = NSApp.windows.flatMap { w in w.contentView.map { all(in: $0) } ?? [] }
        guard let v = leaves.first(where: { $0.plain.contains(text) }), let w = v.window else { return }
        let r = (v.plain as NSString).range(of: text)
        let g = v.layoutManager!.glyphRange(forCharacterRange: NSRange(location: r.location, length: 1), actualCharacterRange: nil)
        let box = v.layoutManager!.boundingRect(forGlyphRange: g, in: v.textContainer!)
        let e = NSEvent.mouseEvent(with: .rightMouseDown, location: v.convert(NSPoint(x: box.midX, y: box.midY), to: nil), modifierFlags: [], timestamp: 0,
                                   windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        let items = v.menu(for: e)?.items.map { "\($0.title)\(v.validateUserInterfaceItem($0) ? "" : " (dim)")" } ?? []
        FileHandle.standardError.write(Data("chat-menu: \(items)\n".utf8))
    }

    /// For `--then chat-key-look`: the selection drawn as in a key window (`ChatSelectionCenter.drawAsKey`), for a capture.
    static func harnessKeyLook() {
        ChatSelectionCenter.drawAsKey = true
        let leaves = NSApp.windows.flatMap { w in w.contentView.map { all(in: $0) } ?? [] }
        for v in leaves { v.selectionChanged() }
        FileHandle.standardError.write(Data("chat-key-look: accent=\(leaves.first?.center?.emphasized == true) color=\(NSColor.selectedTextBackgroundColor.usingColorSpace(.sRGB).map { String(format: "%.2f %.2f %.2f", $0.redComponent, $0.greenComponent, $0.blueComponent) } ?? "?")\n".utf8))
    }

    private static func all(in v: NSView) -> [ChatTextLeaf] {
        (v as? ChatTextLeaf).map { [$0] } ?? v.subviews.flatMap { all(in: $0) }
    }
}
