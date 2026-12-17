import DuoControl
import AppKit
import ObjectiveC
import DuoSearch
import SwiftUI

/// Hands the hosting NSWindow to a closure once the view is in it.
public struct WindowConfigurator: NSViewRepresentable {
    let configure: @MainActor (NSWindow) -> Void

    public init(_ configure: @escaping @MainActor (NSWindow) -> Void) {
        self.configure = configure
    }

    public func makeNSView(context: Context) -> NSView {
        let v = Probe()
        v.onWindow = configure
        return v
    }

    public func updateNSView(_ nsView: NSView, context: Context) {}

    final class Probe: NSView {
        var onWindow: (@MainActor (NSWindow) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, let onWindow else { return }
            self.onWindow = nil
            DispatchQueue.main.async { onWindow(window) }
        }
    }
}

/// Sets the window up for fixture mode and, when asked, captures it and quits.
@MainActor
public enum FixtureHarness {
    /// The chat composer's field in Duo's window, for `chat-type:` and `chat-key:`.
    /// The composer of the session on screen: Home's chat stays in the window under a project
    /// (DL-132 g), so the first composer found isn't always the one you see.
    static func composerView(for key: String? = nil) -> ComposerTextView? {
        func all(_ v: NSView) -> [ComposerTextView] { ((v as? ComposerTextView).map { [$0] } ?? []) + v.subviews.flatMap(all) }
        let found = NSApp.windows.flatMap { $0.contentView.map(all) ?? [] }
        return found.first { key != nil && $0.coordinator?.chat.key == key } ?? found.first
    }

    /// Where the panes start in the targets: the 38 pt toolbar plus its 1 pt bottom border, which
    /// CSS adds on top of the height (findings F-10).
    public static let designContentTop = DuoMetric.toolbarHeight + DuoMetric.borderHairline

    /// Content area under the toolbar at the design size: 1440 × (900 − 39).
    public static let contentSize = CGSize(
        width: DuoMetric.designWindow.width,
        height: DuoMetric.designWindow.height - designContentTop
    )

    /// A capture keeps the peek open when its popover closes on its own (C-35).
    public static var holdsPeek = false

    /// Cleanup the app registers for the capture path's direct exit.
    nonisolated(unsafe) public static var beforeExit: (@MainActor () -> Void)?

    /// A menu as indented text: separators as —, submenus nested, dimmed and checked items marked.
    static func walk(_ menu: NSMenu, _ depth: Int) -> [String] {
        menu.delegate?.menuNeedsUpdate?(menu)
        if Env.isSet("DUO_MENU_UPDATE") { menu.update() }
        return menu.items.flatMap { i -> [String] in
            if i.isHidden { return [] }
            if i.isSeparatorItem { return [String(repeating: "  ", count: depth) + "—"] }
            var mods = ""
            if !i.keyEquivalent.isEmpty {
                let m = i.keyEquivalentModifierMask
                if m.contains(.control) { mods += "⌃" }; if m.contains(.option) { mods += "⌥" }
                if m.contains(.shift) || i.keyEquivalent != i.keyEquivalent.lowercased() { mods += "⇧" }; if m.contains(.command) { mods += "⌘" }
            }
            let key = i.keyEquivalent.isEmpty ? "" : "  \(mods)\(keyName(i.keyEquivalent))"
            let line = String(repeating: "  ", count: depth) + i.title + (i.submenu?.autoenablesItems == true ? " [auto]" : "") + key + (i.isEnabled ? "" : "  (dim)") + (i.state == .on ? "  ✓" : "")
            return [line] + (i.submenu.map { walk($0, depth + 1) } ?? [])
        }
    }

    /// A key equivalent as the menu shows it.
    static func keyName(_ k: String) -> String {
        switch k.unicodeScalars.first.map({ Int($0.value) }) ?? 0 {
        case NSUpArrowFunctionKey: "↑"
        case NSDownArrowFunctionKey: "↓"
        case NSLeftArrowFunctionKey: "←"
        case NSRightArrowFunctionKey: "→"
        case 13, 3: "↩"
        default: k.uppercased()
        }
    }

    /// Runs one scripted action (`--then`), as a click or chord would.
    nonisolated(unsafe) static var reviewScreen = AppModel.PromptRead(idle: true, input: "")
    static func perform(_ action: String, on model: AppModel) {
        let parts = action.split(separator: ":", maxSplits: 1).map(String.init)
        switch parts[0] {
        case "open":
            let target = parts.count > 1 ? parts[1].split(separator: "/", maxSplits: 1).map(String.init) : []
            if let project = target.first { model.open(project: project, session: target.count > 1 ? target[1] : nil) }
        case "peek": model.togglePeek()
        case "repo":   // repo:push|latest|update|putback|details|refresh|dump: the Files block's repo state (DL-149)
            switch parts.count > 1 ? parts[1] : "dump" {
            case "push": model.showPush()
            case "new": model.showGitHubProject("acme/website")
            case "create": model.commitGitHubProject()
            case "latest": model.getLatest(from: nil)
            case "update": model.getLatest(from: model.currentRepo?.base)
            case "putback": model.putBack()
            case "details": model.repoDetailsShown = true
            case "refresh": model.refreshRepo(force: true, fetch: true)
            default:
                let v = model.currentRepo
                let line = v.map { RepoLine.of($0) }
                FileHandle.standardError.write(Data("repo: \(v?.status.branch ?? "-") | \(line?.fact ?? "no repo") | \(line?.action?.rawValue ?? "-") | marks \(v?.marks ?? [:])\n".utf8))
            }
        case "deactivate": NSApp.deactivate()   // as when the user clicks into another app (C-35)
        case "down": model.movePeekSelection(by: 1)
        case "up": model.movePeekSelection(by: -1)
        case "jump": model.jumpToPeekSelection()
        case "home": model.goHome()
        case "zoom-out": model.zoomOut()
        case "focus-tile": model.moveTileFocus(dx: 0, dy: 0)
        case "new": model.newSession()
        case "close": model.closeVisibleSession()
        case "cmd-w": DuoCommand.closeSession.perform(in: model)   // ⌘W's command, which closes the tab that has the keyboard (F-495)
        case "newfile": model.newMarkdownFile(near: parts.count > 1 ? parts[1] : nil)
        case "newfolder": model.newFolder(near: parts.count > 1 ? parts[1] : nil)
        case "rename":  // rename:<path>=<new name>
            if parts.count > 1 { let kv = parts[1].split(separator: "=", maxSplits: 1).map(String.init); if kv.count == 2 { model.commitRename(kv[0], to: kv[1]) } }
        case "dup": if parts.count > 1 { model.duplicate(parts[1]) }
        case "trash": if parts.count > 1 { model.moveToTrash(parts[1]) }
        case "projects":
            for p in model.fixture.projects {
                FileHandle.standardError.write(Data("project: \(p.name) [\(p.topic ?? "-")] \(p.isFolderOnly ? "folder" : "project")\(p.hasClaudeMD == true ? " +CLAUDE.md" : "") sessions=\(model.fixture.sessions(inProject: p.name).count) \(p.path)\n".utf8))
            }
        case "move":   // move:<session id prefix>=<project>
            if parts.count > 1 {
                let kv = parts[1].split(separator: "=", maxSplits: 1).map(String.init)
                if kv.count == 2, let id = model.fixture.sessions.first(where: { $0.sessionId?.hasPrefix(kv[0]) == true })?.sessionId { model.moveSessions([id], to: kv[1]) }
            }
        case "merge":  // merge:<source>=<target>
            if parts.count > 1 { let kv = parts[1].split(separator: "=", maxSplits: 1).map(String.init); if kv.count == 2 { model.mergeProject(kv[0], into: kv[1]) } }
        case "makeproject": if parts.count > 1 { model.makeProject(parts[1]) }
        case "notnow": if parts.count > 1 { model.notNowProject(parts[1]) }   // notnow:<folder>: Not Now on its Make a Project notice (DL-110)
        case "sheet-move":   // sheet-move:<project>: Move into Home…'s sheet, up and waiting
            if parts.count > 1 { model.moveIntoHome(parts[1]) }
        case "chat-debug":   // the fallback bar's Debug sheet (DL-234), up and waiting
            if let k = model.consoleTab, let c = model.chat(for: k) {
                if let f = c.fallback { c.fallback = nil; c.fallBack(f, rule: "unknown-screen") }
                model.showFallbackReport(k)
            }
        // Several sessions selected (DL-247, session-multiselect-handoff), by session name, `|` between names.
        case "select":       // select:<name>|<name>…: ⌘-clicks, in that order, in the project pane
            let list = model.projectSelectionList
            for n in (parts.count > 1 ? parts[1].split(separator: "|").map(String.init) : []) {
                if let k = (model.fixture.sessions + (model.fixture.archivedSessions ?? [])).first(where: { $0.name == n })?.tabKey { model.sessionRowClicked(k, .command, list: list) {} }
            }
        case "select-range": // select-range:<from>|<to>: the anchor (as a ⌘-click), then a ⇧-click
            let names = parts.count > 1 ? parts[1].split(separator: "|").map(String.init) : []
            let list = model.projectSelectionList
            let keys = names.compactMap { n in model.fixture.sessions.first { $0.name == n }?.tabKey }
            if keys.count == 2 { model.sessionRowClicked(keys[0], .command, list: list) {}; model.sessionRowClicked(keys[1], .shift, list: list) {} }
        case "select-menu":  // the selection's menu open: every selected row in menuTarget
            model.contextMenuSession = model.sessionSelection.keys.first
        case "select-delete-sheet":   // Delete n Sessions…'s sheet on sample data (board 03; nothing is deleted)
            let rows = model.selectedSessions
            let items = rows.map { DuoQuestion.Item(what: $0.name, path: $0.state.spokenName + ($0.wait.map { " · \($0)" } ?? "")) }
            var q = AppModel.deleteSessionsQuestion(names: rows.map(\.name), items: items, steps: rows.count * 3, bytes: "1.4 MB", outside: [])
            q.choices = [.init(label: "Cancel", isCancel: true) {}, .init(label: "Move to Trash", isDefault: true) {}]
            SheetCenter.shared.ask(q)
        case "sheet-new":    // sheet-new[:<name>]: the New project sheet
            model.showNewProject(name: parts.count > 1 ? parts[1] : "")
        case "sheet-goal": model.newProjectForm?.goal = parts.count > 1 ? parts[1] : ""
        case "sheet-into":   // sheet-into:<folder|path in Home>: pick a place on whichever sheet is up
            if parts.count > 1, let p = model.homePlace(named: parts[1]) {
                if let f = model.newProjectForm, !f.places.contains(p) { f.places.append(p) }
                model.moveIntoHomeForm?.into = p; model.newProjectForm?.into = p
            }
        case "sheet-use-folder": model.newProjectForm?.useFolder = true   // New project's "Make this folder the project" (DL-211)
        case "first-run":   // first-run[:<a|b|c>]: Home with no projects (DL-212), these as its folders (fixture states)
            let homeName = model.fixture.home?.name
            let kept = model.fixture.projects.filter { p in p.isHome == true || p.topic.map(MapLayout.isPath) != false }
            model.fixture.projects = kept
            model.fixture.sessions = model.fixture.sessions.filter { s in kept.contains { $0.name == s.project } || s.project == homeName }
            let base = URL(fileURLWithPath: ((model.fixture.home?.path ?? "~/Home") as NSString).expandingTildeInPath)
            model.homeFolderList = (parts.count > 1 ? parts[1].split(separator: "|").map(String.init) : []).map { base.appending(path: $0) }
        case "notify-hidden":   // notify-hidden:notifications|badges|none: what macOS hides, for Settings (Q-93)
            SettingsInfo.shared.macOSHidesOverride = .some(parts.count > 1 ? MacOSHides(rawValue: parts[1]) : nil)
        case "render-settings":   // render-settings:<png>: the Settings view, drawn to an image at 2x
            if parts.count > 1 {
                SettingsInfo.shared.refresh()
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    MainActor.assumeIsolated {
                        let r = ImageRenderer(content: SettingsView(scrolls: false).environment(model).environment(\.colorScheme, NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .dark : .light))
                        r.scale = 2
                        // The renderer takes the colours of the current drawing appearance, not the app's (DL-224).
                        var image: NSImage?
                        NSApp.effectiveAppearance.performAsCurrentDrawingAppearance { image = r.nsImage }
                        if let img = image, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                           let png = rep.representation(using: .png, properties: [:]) { try? png.write(to: URL(fileURLWithPath: parts[1])) }
                        else { FileHandle.standardError.write(Data("render-settings: nothing drawn (image \(image == nil ? "nil" : "\(image!.size)"))\n".utf8)) }
                    }
                }
            }
        case "render-codecopy":   // render-codecopy:<png>: a chat code block at rest, then just copied (F-756), drawn at 2x
            if parts.count > 1 {
                let code = "swift build --product duo2"
                let flash = CodeCopyFlash.shared
                func draw() -> NSImage? {
                    let r = ImageRenderer(content: ChatBlockView(block: .code(language: nil, text: code)).frame(width: 420).padding(16).background(DuoColor.pane)
                        .environment(\.colorScheme, NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .dark : .light))
                    r.scale = 2
                    var image: NSImage?
                    NSApp.effectiveAppearance.performAsCurrentDrawingAppearance { image = r.nsImage }
                    return image
                }
                let rest = draw()
                flash.copy(code)
                let copied = draw()
                if let a = rest, let b = copied {
                    let out = NSImage(size: NSSize(width: a.size.width, height: a.size.height + b.size.height))
                    out.lockFocus(); b.draw(at: .zero, from: .zero, operation: .copy, fraction: 1); a.draw(at: NSPoint(x: 0, y: b.size.height), from: .zero, operation: .copy, fraction: 1); out.unlockFocus()
                    if let tiff = out.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) { try? png.write(to: URL(fileURLWithPath: parts[1])) }
                }
            }
        case "render-codecopy-board":   // render-codecopy-board:<png>: the chat button just copied, placed as DL-220's code-copied board has it (460 x 380, 2x), for compare.sh
            if parts.count > 1 {
                CodeCopyFlash.shared.copy("x")
                let view = ZStack(alignment: .topLeading) {
                    Color.white
                    RoundedRectangle(cornerRadius: 6).fill(DuoColor.chatGround).frame(width: 411, height: 63).offset(x: 25, y: 117)
                    HStack(spacing: 0) { Spacer(minLength: 0); ChatCopyButton(text: "x") }.frame(width: 405).offset(x: 25, y: 122)
                }.frame(width: 460, height: 380, alignment: .topLeading)
                    .environment(\.colorScheme, NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .dark : .light)
                let r = ImageRenderer(content: view)
                r.scale = 2
                var image: NSImage?
                NSApp.effectiveAppearance.performAsCurrentDrawingAppearance { image = r.nsImage }
                if let img = image, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) { try? png.write(to: URL(fileURLWithPath: parts[1])) }
            }
        case "chat-code-reply":   // a finished reply from Claude with a fenced code block, at the end of the visible chat (F-756's capture)
            if let c = model.visibleSessionId.flatMap(model.chat(for:)) {
                c.log.items.append(.claude(ChatTurn(id: "t-code", uuid: "uuid-code", segments: [.text(ChatText(id: "x-code", markdown: "Build and check it from the work tree:\n\n```bash\nswift build --product duo2\nswift run DuoChecks\n```\n\nThen open the app.", streaming: false))])))
            }
        case "chat-drag":   // chat-drag:<text>|<text>[|shift:<text>]: a mouse drag in the chat from the start of the first text to the end of the second (F-768)
            ChatTextLeaf.harnessDrag(parts.count > 1 ? parts[1].components(separatedBy: "|") : [])
        case "chat-drag-send":   // the same, through the window's event dispatch (the visible check, F-768)
            ChatTextLeaf.harnessDrag(parts.count > 1 ? parts[1].components(separatedBy: "|") : [], send: true)
        case "chat-activate":   // a foreground test launch (DUO_TEST_FOREGROUND=1, Geoff's OK) comes forward and takes key; never a background one
            if !TestBackground.isOn, let w = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeKey }) {
                NSApp.activate(ignoringOtherApps: true)
                w.makeKeyAndOrderFront(nil)
            }
            FileHandle.standardError.write(Data("chat-activate: background=\(TestBackground.isOn) active=\(NSApp.isActive) key=\(NSApp.keyWindow != nil)\n".utf8))
        case "chat-key-look":   // the chat selection drawn as in a key window, for a capture where none can be key
            ChatTextLeaf.harnessKeyLook()
        case "chat-copy-key": ChatTextLeaf.harnessCopyKey()   // ⌘C through the menu into a private pasteboard
        case "chat-menu": ChatTextLeaf.harnessMenu(parts.count > 1 ? parts[1] : "")   // chat-menu:<text>: the text's right-click menu, logged
        case "code-copy":   // code-copy: presses the Copy on the code block `chat-code-reply` added
            let md = "Build and check it from the work tree:\n\n```bash\nswift build --product duo2\nswift run DuoChecks\n```\n\nThen open the app."
            CodeCopyFlash.shared.seconds = 30   // held so the capture, which lands after the 1.5 s, still shows the moment
            for case .code(_, let text) in ChatMarkdown.parse(md) { CodeCopyFlash.shared.copy(text) }
            FileHandle.standardError.write(Data("code-copy: copied=\(CodeCopyFlash.shared.copied.map { $0.debugDescription } ?? "nil")\n".utf8))
        case "trust-notice":   // trust-notice:offer|run|trusted|failed|sheet|failed-sheet: the DL-229 bar on the open tab (a terminal showing a recorded screen, or a chat state's chat)
            model.showTrustNoticeFixture(parts.count > 1 ? parts[1] : "offer")
        case "trust-ask":   // trust-ask: Trust This Folder… on the visible terminal's bar, as the button does (the live proof, DL-229)
            if let k = model.visibleTerminal?.key { model.askToTrust(k) }
        case "trust-fork-again":   // trust-fork-again: Fork Again on that bar
            if let k = model.visibleTerminal?.key { model.forkAgain(k) }
        case "trust-state":   // trust-state: what the bar says, to stderr
            if let k = model.visibleTerminal?.key { FileHandle.standardError.write(Data("trust-state: \(model.trustNotices[k].map { "\($0.path) \($0.phase) fork=\($0.forkLine ?? "-")" } ?? "none")\n".utf8)) }
        case "ask-legacy": LegacyPrompt.run()
        case "voice-sheet":   // voice-sheet: the first-press sheet, its buttons only logged (macOS is never asked)
            func say(_ s: String) -> @MainActor () -> Void { { FileHandle.standardError.write(Data("voice-sheet: \(s)\n".utf8)) } }
            SheetCenter.shared.ask(VoiceInput.firstPressQuestion(notNow: say("Not Now"), proceed: say("Continue")))
        case "voice-state":   // voice-state:denied|restricted|listening|…: a state on the visible session's mic, no microphone
            let state: VoiceState = switch parts.count > 1 ? parts[1] : "" {
            case "listening": .listening
            case "denied": .denied
            case "restricted": .restricted
            case "preparing": .preparing(progress: 0.4)
            default: .idle
            }
            if let k = model.visibleSessionId {
                model.voice.showFixture(state, target: model.terminals.existing(k) != nil && model.fixtureChats[k] == nil ? .terminal(k) : .chat(k))
            }
        case "term-feed":   // term-feed:<file>: the file's text, drawn in the visible terminal as program output (a recorded Claude screen)
            if parts.count > 1, let t = model.visibleTerminal, let text = try? String(contentsOfFile: parts[1], encoding: .utf8) {
                t.view.feed(text: "\u{1b}[2J\u{1b}[H" + text.replacingOccurrences(of: "\n", with: "\r\n"))
            }
        case "voice-press":   // voice-press: ⇧⌘D, as the menu item or `duo2 voice start` does, on the session showing
            model.toggleVoice()
        case "voice-file":    // voice-file:<audio>: dictate a file into the session showing (its composer or prompt), no microphone
            if parts.count > 1, let target = model.voiceFocusTarget {
                model.voice.start(target, source: .file(URL(fileURLWithPath: parts[1])))
            }
        case "window-shot":   // window-shot:[<n>:]<png>: window n (default 1), whole, drawn to <png> now, mid-run
            let sub = parts.count > 1 ? parts[1].split(separator: ":", maxSplits: 1).map(String.init) : []
            let (n, path) = sub.count == 2 && Int(sub[0]) != nil ? (Int(sub[0])!, sub[1]) : (1, parts.count > 1 ? parts[1] : "")
            if !path.isEmpty, let w = FixtureHarness.window(n) ?? (n == 1 ? NSApp.windows.first : nil) {
                WindowCapture.withWebSnapshots(in: w) {
                    do { try WindowCapture.window(w, to: URL(fileURLWithPath: path)) }
                    catch { FileHandle.standardError.write(Data("window-shot failed: \(error.localizedDescription)\n".utf8)) }
                }
            }
        // Multi-window slice 1 (DL-311): more windows in a scripted run, as File › New Window and Open in New Window.
        case "window-new":    // window-new[:<project>]: a new window, at All projects or on the project
            model.core.openWindow(project: parts.count > 1 ? parts[1] : nil)
        case "window-colour", "window-open":   // window-colour:<n>:<colour id|none> (the swatch); window-open:<n>:<project> (DL-308)
            let sub = parts.count > 1 ? parts[1].split(separator: ":", maxSplits: 1).map(String.init) : []
            if sub.count == 2, let m = model.core.model(named: sub[0]) {
                if parts[0] == "window-colour" { m.setWindowColour(sub[1] == "none" ? nil : sub[1]) } else { m.open(project: sub[1]) }
            }
        case "window-run":    // window-run:<n>:<action>: any harness action on window n's model (new, type:…, enter, …)
            let sub = parts.count > 1 ? parts[1].split(separator: ":", maxSplits: 1).map(String.init) : []
            if sub.count == 2, let m = model.core.model(named: sub[0]) { perform(sub[1], on: m) }
        case "window-popover": // window-popover:<n>: the swatch's popover open in window n
            if parts.count > 1, let m = model.core.model(named: parts[1]) { m.colourPopoverOpen = true }
        case "voice-log":     // voice-log: the dictation's state and target, and the composer's text, to stderr
            let field = model.visibleSessionId.flatMap { (model.chats.existing($0) ?? model.fixtureChats[$0])?.composerView }
            FileHandle.standardError.write(Data("voice-log: state=\(model.voice.state) target=\(model.voice.target.map { "\($0)" } ?? "-") level=\(String(format: "%.2f", model.voice.level)) field=\((field?.plainText ?? "-").debugDescription) dictation=\(field?.dictation.map { "\($0.start)+\($0.length)" } ?? "none")\n".utf8))
        case "voice-key":   // voice-key:return|escape: that key, as a person presses it in the session showing (its composer in chat,
                      // its terminal otherwise): voice input's key monitor decides first, then the focused view takes it
            let name = parts.count > 1 ? parts[1] : "return"
            let (code, chars): (UInt16, String) = name == "escape" ? (53, "\u{1b}") : (36, "\r")
            let key = model.visibleSessionId
            let chat = key.flatMap { model.chats.existing($0) ?? model.fixtureChats[$0] }
            let responder: NSView? = chat?.showsChat == true ? chat?.composerView : key.flatMap { model.terminals.existing($0)?.view }
            if let responder, let w = responder.window ?? NSApp.windows.first,
               let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                        windowNumber: w.windowNumber, context: nil, characters: chars, charactersIgnoringModifiers: chars,
                                        isARepeat: false, keyCode: code) {
                w.makeFirstResponder(responder)
                let took = model.voiceTakesKey(e, responder: responder)
                if !took { responder.keyDown(with: e) }
                FileHandle.standardError.write(Data("voice-key: \(name) to the \(chat?.showsChat == true ? "composer" : "terminal"), \(took ? "taken by voice input" : "delivered")\n".utf8))
            }
        case "voice-hover":   // voice-hover:on|off: the terminal mic drawn as under the pointer
            if let t = model.visibleTerminal, let slot = t.view.superview as? TerminalSlot.SlotView { slot.mic.forceHover = parts.count > 1 ? parts[1] == "on" : true; slot.mic.needsDisplay = true }
        case "term-dump":     // term-dump:<file>: the visible terminal's rows as text (a recording of what a program drew)
            if parts.count > 1, let t = model.visibleTerminal {
                try? model.voiceRows(t).joined(separator: "\n").write(toFile: parts[1], atomically: true, encoding: .utf8)
            }
        case "term-scroll":   // term-scroll:up|down: scrolls the visible terminal back
            if let t = model.visibleTerminal {   // term-scroll:up|down[:<lines>]
                let w = (parts.count > 1 ? parts[1] : "up").split(separator: ":").map(String.init)
                let n = w.count > 1 ? Int(w[1]) ?? 10 : 10
                if w.first == "down" { t.view.scrollDown(lines: n) } else { t.view.scrollUp(lines: n) }
            }
        case "term-size":     // term-size:<cols>x<rows>: resizes the visible terminal's emulator
            if parts.count > 1, let t = model.visibleTerminal {
                let w = parts[1].split(separator: "x").compactMap { Int($0) }
                if w.count == 2 { t.view.resize(cols: w[0], rows: w[1]) }
            }
        case "voice-shot":    // voice-shot:<png>: the visible terminal and its mic, drawn to <png>; <png>.bare.png without the mic; the mic's state to stderr
            if parts.count > 1, let t = model.visibleTerminal, let slot = t.view.superview as? TerminalSlot.SlotView {
                // SwiftTerm's pixels don't draw into a bitmap while the window is off screen (the pane captures white, F-25),
                // so the proof draws the terminal's own cell grid: its visible rows, from the live terminal, on `console` in the
                // view's font at its cell size, with the real mic view over it.
                slot.mic.tick()   // what the 20 Hz timer does, once, so the shot is deterministic
                let rows = model.voiceRows(t)
                func draw(_ path: String, mic: Bool) {
                    let size = slot.bounds.size
                    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8, samplesPerPixel: 4,
                                                     hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0), let bctx = NSGraphicsContext(bitmapImageRep: rep) else { return }
                    rep.size = size
                    let cg = bctx.cgContext
                    cg.translateBy(x: 0, y: CGFloat(rep.pixelsHigh)); cg.scaleBy(x: 2, y: -2)
                    let ctx = NSGraphicsContext(cgContext: cg, flipped: true)
                    NSGraphicsContext.saveGraphicsState()
                    NSGraphicsContext.current = ctx
                    DuoNSColor.console.setFill(); NSRect(origin: .zero, size: size).fill()
                    let cell = t.cellSize, tf = t.view.frame
                    let attrs: [NSAttributedString.Key: Any] = [.font: t.view.font, .foregroundColor: DuoNSColor.consoleText]
                    for (i, row) in rows.enumerated() {
                        // One cell per character, so a wide or odd glyph can't push the rest of the row along.
                        for (c, ch) in row.enumerated() where ch != " " {
                            (String(ch) as NSString).draw(at: NSPoint(x: tf.minX + CGFloat(c) * cell.width, y: tf.minY + CGFloat(i) * cell.height), withAttributes: attrs)
                        }
                    }
                    if mic, !slot.mic.isHidden, let mrep = slot.mic.bitmapImageRepForCachingDisplay(in: slot.mic.bounds) {
                        slot.mic.cacheDisplay(in: slot.mic.bounds, to: mrep)
                        let img = NSImage(size: slot.mic.bounds.size); img.addRepresentation(mrep)
                        img.draw(in: slot.mic.frame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                    }
                    // The notice at the mic (a hosted SwiftUI view), when one is up.
                    if mic, let n = slot.subviews.first(where: { $0 is NSHostingView<VoiceNoticeBox> }), let nrep = n.bitmapImageRepForCachingDisplay(in: n.bounds) {
                        n.cacheDisplay(in: n.bounds, to: nrep)
                        let img = NSImage(size: n.bounds.size); img.addRepresentation(nrep)
                        img.draw(in: n.frame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                    }
                    NSGraphicsContext.restoreGraphicsState()
                    if let png = rep.representation(using: .png, properties: [:]) { try? png.write(to: URL(fileURLWithPath: path)) }
                }
                draw(parts[1], mic: true)
                draw(parts[1] + ".bare.png", mic: false)
                let f = slot.mic.frame
                let cells = Int(ceil(TerminalMicView.size.width / t.cellSize.width))
                FileHandle.standardError.write(Data("voice-shot: mic=\(model.voice.microphoneAvailable ? (model.voice.microphoneName ?? "yes") : "none") state=\(model.voice.state) rows=\(rows.count) hasBox=\(InputBoxFinder.hasInputBox(rows: rows)) question=\(InputBoxFinder.questionShowing(rows)) find=\(String(describing: InputBoxFinder.find(rows: rows, micCells: cells))) scroller=\(t.view.subviews.compactMap { $0 as? NSScroller }.first.map { "knob \($0.knobProportion) pos \($0.doubleValue)" } ?? "none") claude=\(t.isClaude) isolated=\(SupportFolder.isIsolated) shellEnv=\(TerminalMicView.onShellForProofs) mic hidden=\(slot.mic.isHidden) frame=\(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height)) terminal=\(Int(t.view.frame.minX)),\(Int(t.view.frame.minY)) \(Int(t.view.frame.width))x\(Int(t.view.frame.height)) cell=\(t.cellSize.width)x\(t.cellSize.height) slot=\(Int(slot.bounds.width))x\(Int(slot.bounds.height))\n".utf8))
            }
        case "ask-update":   // ask-update:writable|admin|no-sparkle|no-notes|real: the update question (DL-114) for 0.1.9 over 0.1.8, its buttons only logged
            let form = parts.count > 1 ? parts[1] : "writable"
            let o = UpdateCheck.Offer(version: "0.1.9", current: "0.1.8", page: UpdateCheck.releasePage("0.1.9"), needsAdmin: form == "admin",
                                      canInstallNow: form != "no-sparkle", folder: "/Applications",
                                      notes: form == "real" ? ((try? String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/release-notes/0.2.21.md"), encoding: .utf8)) ?? "") : form == "no-notes" ? "" : "## What's new\n\n**Tabs**\n- **Closing a tab where Claude is working asks first.** Detail.\n- **Files dropped on the tree move there, with Undo.** Detail.\n- **PowerPoint decks open in the right pane.** Detail.\n- **Narrow windows keep the side panes’ widths.** Detail.\n- **Search finds text inside Word files.** Detail.\n- **Chat remembers its scroll place.** Detail.\n- **Settings has a Updates tab.** Detail.\n- **A fix for the sidebar.** Detail.\n\n## Install\nOpen the DMG.\n")
            func say(_ s: String) -> @MainActor () -> Void { { FileHandle.standardError.write(Data("ask-update: \(s)\n".utf8)) } }
            SheetCenter.shared.ask(UpdateCheck.question(o, openPage: say("Open Releases Page"), installNow: say("Install Now"), later: say("Later")))
        case "sheet-ok": if model.moveIntoHomeForm != nil { model.confirmMoveIntoHome() } else { model.commitNewProject() }
        case "sheet-cancel": model.cancelSheet()
        // Drag and drop of files (DL-117), as the drop delegates hand them over. Paths are split on "|".
        case "drop-files":   // drop-files:<folder or root>=<path>|<path>: files dropped on the tree
            if parts.count > 1 {
                let kv = parts[1].split(separator: "=", maxSplits: 1).map(String.init)
                if kv.count == 2 { model.dropFiles(kv[1].split(separator: "|").map { URL(fileURLWithPath: String($0)) }, onto: kv[0] == "root" ? nil : kv[0]) }
            }
        case "window-width":   // window-width:<pt>: Duo's window that wide, its height kept (F-456's narrowing run)
            if parts.count > 1, let w = Double(parts[1]), let win = FixtureHarness.window() {
                var f = win.frame
                f.size.width = w
                win.setFrame(f, display: true)
            }
        case "term-info":   // the visible session's terminal: cols × rows, whether it is on screen, its longest row as text, hidden resizes (F-456)
            if let t = model.visibleTerminal {
                let d = t.view.terminalStateSnapshot().dimensions
                let longest = t.view.visibleRowsText(0..<d.rows).map(\.count).max() ?? 0
                FileHandle.standardError.write(Data("term-info: \(t.key.prefix(8)) cols=\(d.cols) rows=\(d.rows) onScreen=\(t.view.window != nil) longestRow=\(longest) hiddenResizes=\(t.hiddenResizes) \(t.view.holderInfo)\n".utf8))
            } else { FileHandle.standardError.write(Data("term-info: no terminal\n".utf8)) }
        case "drop-terminal":   // drop-terminal:<path>|<path>: files dropped on the visible terminal
            if parts.count > 1 { model.visibleTerminal?.view.insertPaths(parts[1].split(separator: "|").map { URL(fileURLWithPath: String($0)) }) }
        case "drop-hover":   // drop-hover:<folder>|root|off: a drag of files held over the tree
            model.treeDropTarget = parts.count < 2 || parts[1] == "off" ? nil : parts[1] == "root" ? "" : parts[1]
        case "answer":   // answer:<label>: press that button on Duo's own question sheet
            if let q = SheetCenter.shared.current {
                FileHandle.standardError.write(Data("answer: \(q.title) [\(q.choices.map(\.label).joined(separator: " | "))]\n".utf8))
                if let c = q.choices.first(where: { $0.label == (parts.count > 1 ? parts[1] : "") }) { SheetCenter.shared.answer(c) }
            } else { FileHandle.standardError.write(Data("answer: no question\n".utf8)) }
        case "undo": FixtureHarness.window()?.undoManager?.undo()
        case "tabs":
            FileHandle.standardError.write(Data("tabs: \(model.openDocuments) right=\(model.rightTab ?? "-") renaming=\(model.renamingPath ?? "-") editor=\(model.editorIfLoaded?.url?.lastPathComponent ?? "-")\ntree: \(model.currentProject.flatMap { model.fixture.projectFiles[$0.name] } ?? [])\n".utf8))
        case "resume":
            if parts.count > 1, let s = model.fixture.sessions.first(where: { $0.sessionId?.hasPrefix(parts[1]) == true }), let id = s.sessionId {
                model.open(project: s.project); model.consoleTab = id
                _ = model.terminal(project: s.project, session: id)
            }
        case "ask-close":   // ask-close:<tab key> | ask-close:shell=<command>: the question closing a busy tab asks (Q-71), always shown
            if parts.count > 1 {
                let why: AppModel.TabBusy? = parts[1].hasPrefix("shell=") ? .shellRunning(command: String(parts[1].dropFirst(6))) : model.busy(parts[1])
                if let why { SheetCenter.shared.ask(model.closeQuestion(why) {}) }
            }
        case "memory-pressure":   // memory-pressure:critical|warning|normal: macOS's signal, for DL-192's question
            let level: ParkPressure.Level = parts.count > 1 && parts[1] == "critical" ? .critical : parts.count > 1 && parts[1] == "warning" ? .warning : .normal
            (model.parkPressure ?? model.makeParkPressure()).changed(to: level)
        case "ask-park":   // ask-park[:<n>]: the memory question over the first n sessions (fixture tabs run nothing), always shown
            let n = parts.count > 1 ? Int(parts[1]) ?? 4 : 4
            let list = Array(model.fixture.sessions.filter { $0.state == .idle }.prefix(n))
            if !list.isEmpty { model.ask(model.parkQuestion(list)) }
        case "keep-running":   // keep-running:<tab key>[=off]: Keep Running on a tab, for the pin (DL-192)
            if parts.count > 1 {
                let kv = parts[1].split(separator: "=", maxSplits: 1).map(String.init)
                model.setKeepRunning(kv[0], kv.count < 2 || kv[1] != "off")
            }
        case "hover-tab":   // hover-tab:<tab key or document path>[=close|press]: the pointer over a tab, or on its × (DL-126)
            if parts.count > 1 {
                let kv = parts[1].split(separator: "=", maxSplits: 1).map(String.init)
                let key = kv[0], on = kv.count > 1 ? kv[1] : ""
                model.hoveredTab = key
                model.hoveredTabClose = on == "close" || on == "press" ? key : nil
                model.pressedTabClose = on == "press" ? key : nil
            }
        case "hover-pill":   // hover-pill:<new-claude|new-shell>: the pointer over a half of the new-session pill (DL-253)
            if parts.count > 1 { model.hoveredPill = parts[1] }
        case "move-tab":   // move-tab:<tab key or document path>=<place>: a tab put at a place along its strip, 1-based, as a drag drops it (DL-220)
            if parts.count > 1 {
                let kv = parts[1].split(separator: "=", maxSplits: 1).map(String.init)
                if kv.count == 2, let n = Int(kv[1]), let pane = model.paneOfMovableTab(kv[0]) { model.moveTab(kv[0], in: pane, to: n - 1) }
            }
        case "drag-tab":   // drag-tab:<tab key or document path>[=<dx>x<dy>]: the tab held, lifted that far from its place (tabs-drag, console-drag); drag-tab:off lets go
            if parts.count > 1 {
                let kv = parts[1].split(separator: "=", maxSplits: 1).map(String.init)
                let d = (kv.count > 1 ? kv[1] : "0x0").split(separator: "x").compactMap { Double($0) }
                if kv[0] == "off" { model.tabDrag = nil } else if let pane = model.paneOfMovableTab(kv[0]), let f = model.tabFrames[kv[0]] {
                    let lead = pane == .right ? DuoMetric.tabCloseSize + DuoMetric.tabCloseTitleGap : 0   // a document tab's × slot is before its name
                    model.tabDrag = TabDrag(key: kv[0], pane: pane, location: CGPoint(x: f.midX + lead / 2 + (d.first ?? 0), y: f.midY + (d.count > 1 ? d[1] : 0)), grab: .zero)
                }
            }
        case "file": if parts.count > 1 { model.selectedFile = parts[1]; model.rightTab = parts[1] }
        case "close-doc": if parts.count > 1 { model.closeDocument(parts[1]) }   // close-doc:<path>: a document tab closes as its × does (ENH-144)
        case "tree-click": if parts.count > 1 { model.selectFile(parts[1]) }   // tree-click:<path>: a single click on a file row (selects, F-348)
        case "tree-return": model.openSelectedFile()   // Return on the tree's selection
        // Split view (DL-275): split:<path>[/left|right] opens a file with its preview; split-swap, split-ratio:<r>,
        // split-focus:left|right, split-unfold, split-close, sidebar-peek:on|off.
        case "deck-menu":   // deck-menu:problems|export|off: the deck bar's menu open (Duo Decks P3b)
            if let p = DeckPreviewHub.current { p.menu = parts.count > 1 && parts[1] != "off" ? parts[1] : nil; p.viewer.onChange?() }
        case "deck-hover":  // deck-hover:<row id>: a row of that menu under the pointer
            if let p = DeckPreviewHub.current, parts.count > 1 { p.menuHover = parts[1]; p.viewer.onChange?() }
        case "deck-export": whenDeckReady { $0.exportDeck() }   // once the deck is drawn
        case "deck-edit":   // deck-edit:<find>=><replacement>: on the deck's file on disk, once it is drawn (a user's edit elsewhere)
            let p = (parts.count > 1 ? parts[1] : "").components(separatedBy: "=>")
            whenDeckReady { preview in
                if p.count == 2, let url = preview.file, let text = try? String(contentsOf: url, encoding: .utf8) {
                    try? text.replacingOccurrences(of: p[0], with: p[1]).write(to: url, atomically: true, encoding: .utf8)
                }
            }
        case "deck-probe":   // deck-probe[:<label>]: one stderr line, the deck page's DOM as drawn (visible container, slides, sizes, redraws)
            let label = parts.count > 1 ? parts[1] : ""
            if let p = DeckPreviewHub.current {
                p.viewer.webView.callAsyncJavaScript("return JSON.stringify(window.__duo && __duo.probe ? __duo.probe() : null)", arguments: [:], in: nil, in: .page) { r in
                    let v: String
                    switch r { case .success(let s): v = s as? String ?? "nil"; case .failure(let e): v = "error \(e.localizedDescription)" }
                    FileHandle.standardError.write(Data("deck-probe \(label): state=\(p.viewer.state) \(v)\n".utf8))
                }
            } else { FileHandle.standardError.write(Data("deck-probe \(label): no deck preview\n".utf8)) }
        case "deck-pin-hover":   // deck-pin-hover:<slide>/<shape id>: the slot's outline as under a pin's pointer
            if let p = DeckPreviewHub.current, parts.count > 1 { p.viewer.hover(parts[1]) }
        case "sheet-newdeck": model.showNewDeck(name: parts.count > 1 ? parts[1] : "")   // New Deck…'s sheet
        case "sheet-convert": if parts.count > 1 { model.showConvertDeck(parts[1]) }   // sheet-convert:<pptx>: Convert to Duo Deck…'s sheet
        case "slide-pick":   // slide-pick:3,7: Make Templates…'s tick boxes on the pptx showing, those slides ticked
            let v = model.deckViewer
            v.setSlidePicking(true)
            v.setPickedSlides((parts.count > 1 ? parts[1] : "").split(separator: ",").compactMap { Int($0) })
        case "slide-pick-off": model.deckViewer.setSlidePicking(false)   // Esc / Cancel: back to one slide per row at the same slide
        case "split": if parts.count > 1 { _ = model.openSplitView(parts[1]) }
        case "split-swap": model.swapSplitSides()
        case "split-ratio": if parts.count > 1, let r = Double(parts[1]) { model.setSplitRatio(r) }
        case "split-focus": if parts.count > 1, let side = SplitSide(rawValue: parts[1]) { model.focusSplitSide(side) }
        case "split-unfold": model.unfoldSplit()
        case "split-close": if let t = model.showingSplit { model.closeSplitView(t.source) }
        case "sidebar-peek": model.setSidebarPeek(parts.count > 1 ? parts[1] == "on" : !model.splits.peek)
        case "split-report":
            let win = FixtureHarness.window()
            // The smallest the user can resize it to: what the window's delegate allows for a zero size.
            let size = win.map { w -> String in
                let m = w.delegate?.windowWillResize?(w, to: .zero) ?? w.contentMinSize
                return "window: \(Int(w.frame.width))x\(Int(w.frame.height)), min \(Int(m.width))x\(Int(m.height))"
            } ?? "window: none"
            FileHandle.standardError.write(Data((model.splitReport() + "\n" + size + "\n").utf8))
        case "duo2":   // duo2:<verb and arguments, "double quotes" group words>: the control plane's verb as `duo2` runs it; its answer goes to stderr (captures of PDF states)
            var words: [String] = [], word = "", quoted = false
            for c in parts.count > 1 ? parts[1] : "" {
                if c == "\"" { quoted.toggle() } else if c == " ", !quoted { if !word.isEmpty { words.append(word); word = "" } } else { word.append(c) }
            }
            if !word.isEmpty { words.append(word) }
            guard let verb = words.first else { break }
            let line = parts[1]
            model.handle(ControlRequest(token: "", command: verb, args: Array(words.dropFirst()), session: nil, cwd: model.projectFolder?.path)) { r in
                FileHandle.standardError.write(Data("duo2 \(line): \(r.ok ? "ok" : "FAILED") \(r.output)\n".utf8))
            }
        case "doc": if parts.count > 1 { model.openDocument(parts[1]) }   // doc:<path>: a document tab, as the file tree opens it
        case "convert": if parts.count > 1 { model.convertToMarkdown(parts[1]) }   // convert:<docx>: the bar's Convert to Markdown (DL-123)
        case "converting":   // converting:<docx>: hold the progress bar (C) as drawn, for a capture
            if parts.count > 1 { model.converting[parts[1]] = (0.62, "Images, 3 of 5") }
        case "convert-failed":   // convert-failed:<docx>=password|damaged|scan: the failure bar (F, F2)
            let kv = parts.count > 1 ? parts[1].split(separator: "=", maxSplits: 1).map(String.init) : []
            if kv.count == 2 {
                model.conversionFailures[kv[0]] = kv[1] == "password" ? .passwordProtected : kv[1] == "scan" ? .noText(images: 4) : .damaged
            }
        case "open-file": if parts.count > 1 { model.openFile(at: URL(fileURLWithPath: parts[1])) }   // open-file:<path>: Open File… (DL-106)
        case "tree-fill":   // tree-fill:<n>: the current project gets n more files (z001.md…), so the tree overflows (BUG-053)
            if let p = model.currentProject?.name, parts.count > 1, let n = Int(parts[1]) {
                model.fixture.projectFiles[p, default: []] += (1...max(1, n)).map { String(format: "z%03d.md", $0) }
            }
        case "reveal-tree": if parts.count > 1 { model.revealInTree(parts[1]) }   // reveal-tree:<path>: Reveal in the file tree
        case "hidden": model.setShowHiddenFiles(parts.count > 1 ? parts[1] == "on" : !model.showHiddenFiles)   // hidden:on|off (DL-105)
        case "folder": if parts.count > 1 { withDuoAnimation(.fold) { model.toggleFolder(parts[1]) } }   // folder:<path>: open or close it in the tree
        case "browse":   // browse:up|back|<folder>|open=<path from the browse root>: the Files block above the project's folder (Q-162)
            if parts.count > 1 {
                switch parts[1] {
                case "up": _ = model.browseUp()
                case "back": model.browseBack()
                case let p where p.hasPrefix("open="): model.toggleBrowseFolder(String(p.dropFirst(5)))
                default: _ = model.browse(to: URL(fileURLWithPath: parts[1]))
                }
            }
        case "zoom-out": model.zoomOut()
        case "restore-save": model.saveRestoreState(force: true)
        case "restore-state":
            let s = model.currentRestoreState()
            FileHandle.standardError.write(Data("restore-state: project=\(s.project.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "-") \(s.projects.map { "\(URL(fileURLWithPath: $0.folder).lastPathComponent):\($0.sessions.count)s/\($0.documents.joined(separator: "+"))/\($0.rightTab ?? "-")" }.joined(separator: " "))\n".utf8))
        // The formatting bar's states (DL-266), for captures and live checks in a background instance whose window isn't key.
        case "bar-focus":   // bar-focus[:<ref>]: the editor takes the keyboard as a click would (webFocus), so the bar shows
            let ref = parts.count > 1 && parts[1] == "second" ? EditorRef.second : EditorRef.main
            model.editors.active = ref; model.webFocus = .editor; model.editorRevision += 1
        case "bar-select":   // bar-select:<from>[-<to>]: the caret or selection, as a click or drag leaves it
            let r = (parts.count > 1 ? parts[1] : "0").split(separator: "-").compactMap { Int($0) }
            model.editor.run("duo.select(a, b); return 1", ["a": r.first ?? 0, "b": r.last ?? 0]) { _ in }
        case "caret-at":   // caret-at:<text>[+n]: the caret n characters into the first <text> of the document (`~` for a space)
            let arg = (parts.count > 1 ? parts[1] : "").replacingOccurrences(of: "~", with: " ")
            let plus = arg.range(of: "+", options: .backwards)
            let find = plus.map { String(arg[..<$0.lowerBound]) } ?? arg, n = plus.flatMap { Int(arg[$0.upperBound...]) } ?? 0
            model.editors.active = .main; model.webFocus = .editor; model.editorRevision += 1
            let w = model.editor.webView
            w.window?.makeFirstResponder(w)
            model.editor.run("const i = duo.text().indexOf(f); if (i < 0) return -1; duo.select(i + n); return i + n", ["f": find, "n": n]) { v in
                FileHandle.standardError.write(Data("caret-at: \(v.map { "\($0)" } ?? "nil")\n".utf8)) }
        case "editor-type", "editor-compose":   // F-762: text into the editor the way AppKit hands a keyboard's input to the web view's
            // NSTextInputClient, one step every 80 ms. editor-type:<text> as plain keys (insertText per character; `~` a space,
            // `⏎` Return, `⌫` Backspace); editor-compose:<word> as a composition (macOS inline predictions, accents, an input
            // method): setMarkedText with each longer prefix, then insertText of the word. Needs a key window, so a visible run
            // (Geoff's OK): a background window has no input context and its page takes nothing (F-518).
            let w = model.editor.webView
            guard let win = w.window, let client = w as NSView as? NSTextInputClient else { break }
            if !TestBackground.isOn { NSApp.activate(ignoringOtherApps: true) }; win.makeKey()   // a background launch never activates (F-227)
            win.makeFirstResponder(w)
            FileHandle.standardError.write(Data("\(parts[0]): key=\(win.isKeyWindow) inputContext=\(w.inputContext != nil)\n".utf8))
            let text = (parts.count > 1 ? parts[1] : "").replacingOccurrences(of: "~", with: " ")
            let none = NSRange(location: NSNotFound, length: 0)
            var steps: [() -> Void] = []
            if parts[0] == "editor-compose" {
                for n in 1...max(1, text.count) { let t = String(text.prefix(n)); steps.append { client.setMarkedText(t, selectedRange: NSRange(location: t.utf16.count, length: 0), replacementRange: none) } }
                steps.append { client.insertText(text, replacementRange: none) }
            } else {
                for ch in text {
                    steps.append {
                        if ch == "⏎" { client.doCommand(by: #selector(NSResponder.insertNewline(_:))) }
                        else if ch == "⌫" { client.doCommand(by: #selector(NSResponder.deleteBackward(_:))) }
                        else { client.insertText(String(ch), replacementRange: none) }
                    }
                }
            }
            for (i, step) in steps.enumerated() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.08 * Double(i), execute: step) }
        case "bar-listen":   // the mic listening on the showing document (hint row, filled mic)
            if let u = model.editorIfLoaded?.url { model.voice.showFixture(.listening, target: .document(u.path), level: 0.6, onMicrophone: false) }
        case "bar-nomic":    // no microphone connected: the faint struck mic
            model.voice.deviceSource = VideoTargets.FixedMicrophone(usable: false)
        case "bar-mic":      // a microphone is connected (a fixed device, not the Mac's)
            model.voice.deviceSource = VideoTargets.FixedMicrophone(usable: true)
        case "dictation-probe":   // Q-181: macOS's own Dictation talks to the focused view as NSTextInputClient (marked text, then insertText); does the editor take it?
            let e = model.editor, w = e.webView
            w.window?.makeFirstResponder(w)
            let client = w.inputContext?.client
            let none = NSRange(location: NSNotFound, length: 0)
            var out = "dictation-probe: inputContext=\(w.inputContext != nil) client=\(client.map { String(describing: type(of: $0)) } ?? "nil") firstResponder=\(w.window?.firstResponder === w)\n"
            client?.setMarkedText("hello wor", selectedRange: NSRange(location: 9, length: 0), replacementRange: none)
            client?.insertText("hello world", replacementRange: none)
            e.run("return duo.text()") { v in
                FileHandle.standardError.write(Data((out + "dictation-probe: text now ends with: \(String(((v as? String) ?? "").suffix(40)).debugDescription)\n").utf8))
            }
        case "bar-dictate":   // bar-dictate:<audio file>: a spoken file through voice input into the showing document (as duo2 voice file --doc)
            if let u = model.editorIfLoaded?.url, parts.count > 1 { model.voice.start(.document(u.path), source: .file(URL(fileURLWithPath: parts[1]))) }
        case "bar-text":   // the document's text and undo depth, to stderr
            model.editor.run("return [duo.text(), duo.undoDepth(), duo.dictActive()]") { v in
                let a = v as? [Any] ?? []
                FileHandle.standardError.write(Data("bar-text: depth=\(a.count > 1 ? "\(a[1])" : "?") dictActive=\(a.count > 2 ? "\(a[2])" : "?") text=\(String(describing: a.first ?? "").debugDescription)\n".utf8))
            }
        case "bar-undo": model.editor.run("duo.undo(); return 1") { _ in }
        case "bar-return":   // Return while dictating, as the key monitor takes it: finish, then the editor's Return
            if let ed = model.editorIfLoaded { model.voice.finishWhenDone { _ in ed.dictationEnd { ed.dictationNewline() } } }
        case "bar-js":   // bar-js:<script file>: the file's body runs in the editor's page; its return value goes to stderr
            if parts.count > 1, let code = try? String(contentsOfFile: parts[1], encoding: .utf8) {
                model.editor.run(code) { v in FileHandle.standardError.write(Data("bar-js: \(String(describing: v ?? "nil"))\n".utf8)) }
            }
        case "bar-hide": model.setFormatBarHidden(true)
        case "bar-show": model.setFormatBarHidden(false)
        case "edit-bold": model.editor.run("duo.select(2, 9); duo.exec('bold'); return 1") { _ in }
        case "editor-snapshot":
            let out = parts.count > 1 ? parts[1] : "/tmp/editor.png"
            model.editor.webView.takeSnapshot(with: nil) { image, _ in
                if let tiff = image?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) {
                    try? png.write(to: URL(fileURLWithPath: out))
                }
            }
        case "outside-title":
            if let url = model.editor.url, let text = try? String(contentsOf: url, encoding: .utf8) {
                let lines = text.components(separatedBy: "\n")
                try? (["# PRD v3, renamed outside"] + lines.dropFirst()).joined(separator: "\n").write(to: url, atomically: false, encoding: .utf8)
            }
        case "resolve":   // resolve:mine|theirs: ends a conflict as the bar's buttons do (DL-77)
            model.editor.resolve(keepMine: parts.count > 1 ? parts[1] == "mine" : true) { ok in
                FileHandle.standardError.write(Data("resolve: \(ok ? "done" : "failed")\n".utf8)) }
        case "note-edit":   // note-edit:status=done@2026-10-09 | session=<link> | addref=<link> | rmref=<target>: a property edit on the open task note (DL-167 step 4)
            let arg = parts.count > 1 ? parts[1] : ""
            let kv = arg.split(separator: "=", maxSplits: 1).map(String.init), val = kv.count > 1 ? kv[1] : ""
            let edit: TaskNotes.NoteEdit?
            switch kv.first ?? "" {
            case "status": let v = val.components(separatedBy: "@"); edit = .status(v[0], completed: v.count > 1 ? v[1] : nil)
            case "session": edit = .addSession(link: val)
            case "addref": edit = .addReference(link: val)
            case "rmref": edit = .removeReference(target: val)
            default: edit = nil
            }
            if let edit { model.editor.applyNoteEdit(edit) { ok in FileHandle.standardError.write(Data("note-edit: \(ok ? "applied" : "not applied")\n".utf8)) } }
        case "source":   // source:on|off: Source mode for the document on screen, as View › Source Mode does (DL-167)
            model.setSourceMode(parts.count > 1 && parts[1] == "on")
        case "editor-terminate":   // the editor's web process dies (C-81): the delegate runs as WebKit would call it
            let e = model.editor
            e.webViewWebContentProcessDidTerminate(e.webView)
        case "save-enabled":       // whether File › Save is enabled now (the review's note on editorIfLoaded)
            FileHandle.standardError.write(Data("save-enabled: \(DuoCommand.save.isEnabled(in: model))\n".utf8))
        case "doc-status":
            if let url = model.editor.url { FileHandle.standardError.write(Data("doc-status: \(model.editor.status(of: url))\n".utf8)) }
        // Collisions (DL-77): a person typing, and another writer on disk, at the same time.
        case "user-type":     // user-type:<find>=><replacement> in the editor, unsaved
            let p = (parts.count > 1 ? parts[1] : "").components(separatedBy: "=>")
            if p.count == 2 { model.editor.run("return duo.userReplace(f, t)", ["f": p[0], "t": p[1]]) { v in
                FileHandle.standardError.write(Data("user-type: \(v as? Bool == true ? "typed" : "not found")\n".utf8)) } }
        case "disk-write", "disk-rename":   // disk-write:<find>=><replacement>, in place or by atomic rename
            let p = (parts.count > 1 ? parts[1] : "").components(separatedBy: "=>")
            if p.count == 2, let url = model.editor.url, let text = try? String(contentsOf: url, encoding: .utf8), text.contains(p[0]) {
                try? text.replacingOccurrences(of: p[0], with: p[1]).write(to: url, atomically: parts[0] == "disk-rename", encoding: .utf8)
                FileHandle.standardError.write(Data("\(parts[0]): done\n".utf8))
            } else { FileHandle.standardError.write(Data("\(parts[0]): text not on disk\n".utf8)) }
        case "quit":   // quit as ⌘Q would, mid-script (save-on-quit checks)
            NSApp.terminate(nil)
        case "disk-delete":
            if let url = model.editor.url { try? FileManager.default.moveItem(at: url, to: url.appendingPathExtension("gone")) }
        case "disk-restore":
            if let url = model.editor.url { try? FileManager.default.moveItem(at: url.appendingPathExtension("gone"), to: url) }
        case "review-active":   // review-active:<thread id>: that comment's card made active in the margin, as a click does
            model.editor.run("return duo.reviewActivate(i)", ["i": parts.count > 1 ? parts[1] : NSNull()]) { _ in }
        case "review-comment":   // review-comment:<anchor text>=><comment>: a comment on that text, as the composer posts it
            let p = (parts.count > 1 ? parts[1] : "").components(separatedBy: "=>")
            if p.count == 2 { model.editor.run("const d = view_text(); const at = d.indexOf(a); return at < 0 ? null : duo.reviewComment(t.replace(/~/g, ' '), at, at + a.length)".replacingOccurrences(of: "view_text()", with: "duo.text()"), ["a": p[0].replacingOccurrences(of: "~", with: " "), "t": p[1]]) { _ in } }
        case "review-at":   // review-at:<anchor>=><typed>=><keys, + between: tab down up esc return post>: a comment typed in the margin's composer (~ for spaces); the field and the @ menu go to stderr
            let p = (parts.count > 1 ? parts[1] : "").components(separatedBy: "=>").map { $0.replacingOccurrences(of: "~", with: " ") }
            if p.count == 3 { model.editor.run("return await duo.reviewDrive(a, t, k)", ["a": p[0], "t": p[1], "k": p[2]]) { v in FileHandle.standardError.write(Data("review-at: \(v as? String ?? "nil")\n".utf8)) } }
        case "review-op":   // review-op:<reply|close|reopen|delete>=<thread id>[=<text, ~ for spaces>]: what a margin button does
            let p = (parts.count > 1 ? parts[1] : "").components(separatedBy: "=")
            if p.count >= 2 { model.editor.run("return duo.reviewOp(o, i, t)", ["o": p[0], "i": p[1], "t": p.count > 2 ? p[2].replacingOccurrences(of: "~", with: " ") : ""]) { _ in } }
        case "review-debug":   // review-debug: what the margin layer holds, to stderr
            model.editor.run("const l = document.querySelector('.duo-mg'); const c = document.querySelector('.cm-content'); return l ? ('mg=' + JSON.stringify(window.__mg) + ' layer display=' + l.style.display + ' kids=' + l.children.length + ' h=' + l.style.height + ' contentMarginRight=' + (c && c.style.marginRight) + ' html=' + l.innerHTML.slice(0, 300)) : 'no layer'") { v in
                FileHandle.standardError.write(Data("review-debug: \(v as? String ?? "nil")\n".utf8)) }
        case "review-width":   // review-width:<pt>: the editor page held to that width, as a pane that narrow (the boards are 460 and 360)
            model.editor.run("const e = document.getElementById('editor'); e.style.width = w + 'px'; e.style.borderRight = '1px solid #ccc'; return true", ["w": Int(parts.count > 1 ? parts[1] : "460") ?? 460]) { _ in }
        case "review-io":   // review-io:idle|busy|draft: a scripted screen for the session an @claude comment goes to; what Duo types is printed
            switch parts.count > 1 ? parts[1] : "idle" {
            case "busy": Self.reviewScreen = AppModel.PromptRead(idle: false, input: "")
            case "draft": Self.reviewScreen = AppModel.PromptRead(idle: true, input: "half a thought")
            default: Self.reviewScreen = AppModel.PromptRead(idle: true, input: "")
            }
            model.submitHooks = AppModel.SubmitIO(read: { Self.reviewScreen }, beaconIdle: { Self.reviewScreen.idle }, type: { s in
                FileHandle.standardError.write(Data("review-typed: \(s.replacingOccurrences(of: "\u{1b}[200~", with: "<paste>").replacingOccurrences(of: "\u{1b}[201~", with: "</paste>").replacingOccurrences(of: "\r", with: "<Return>").replacingOccurrences(of: "\n", with: " | "))\n".utf8))
                if s != "\r" { Self.reviewScreen.input = String(SendFormat.clean(s.replacingOccurrences(of: "\u{1b}[200~", with: "").replacingOccurrences(of: "\u{1b}[201~", with: ""))) }
            }, settle: 0.05)
        case "review-send":   // review-send:<thread>: send that @claude comment to the project's first session, as the margin's Post does
            if let id = parts.count > 1 ? parts[1] : nil, let url = model.editor.url, let s = model.fixture.sessions.first(where: { $0.project == model.currentProject?.name && $0.sessionId != nil }) {
                model.sendReviewComment(url, thread: id, to: s) { r in FileHandle.standardError.write(Data("review-send: \(r.text)\n".utf8)) }
            } else { FileHandle.standardError.write(Data("review-send: no session\n".utf8)) }
        case "review-menu": model.reviewMenu = parts.count > 1 ? (parts[1] == "markup" ? "markup" : "mode") : nil   // review-menu:markup|mode (all): the formatting bar's mode menu (DL-317), open for a capture; markup also opens Markup
        case "pdf-select":   // pdf-select:<words~joined>: selects that text in the PDF showing
            if let v = model.visiblePdf { _ = v.select(text: (parts.count > 1 ? parts[1] : "").replacingOccurrences(of: "~", with: " ")) }
        case "pdf-compose":   // pdf-compose: Add Comment (⌘⌥M) on the selection: the composer opens in the margin
            if let v = model.visiblePdf { model.composePdfComment(v) }
        case "pdf-post":   // pdf-post:<words~joined>: the composer's Post, the call the margin's button makes (an @claude comment is sent as it is posted)
            if let v = model.visiblePdf {
                let id = model.postPdfComment(v, text: (parts.count > 1 ? parts[1] : "").replacingOccurrences(of: "~", with: " "))
                FileHandle.standardError.write(Data("pdf-post: \(id ?? "none")\n".utf8))
            }
        case "pdf-type":   // pdf-type:<words~joined>: types into the margin's composer field (an input event, so the @ menu opens)
            let t = (parts.count > 1 ? parts[1] : "").replacingOccurrences(of: "~", with: " ")
            model.visiblePdf?.margin.evaluate("const f = document.querySelector('textarea'); if (!f) return false; f.focus(); f.value = \(String(reflecting: t)); f.setSelectionRange(f.value.length, f.value.length); f.dispatchEvent(new Event('input')); return true") { _ in }
        case "pdf-activate":   // pdf-activate:<thread id>: opens that card in the margin (a click on it)
            model.visiblePdf?.margin.activate(parts.count > 1 ? parts[1] : nil)
        case "pdf-width":   // pdf-width:<points>: the pane width the margin lays out for (under 420 is the narrow gutter)
            model.visiblePdf?.paneWidth = CGFloat(Double(parts.count > 1 ? parts[1] : "") ?? 1000)
        case "office-select":   // office-select:<words~joined>: selects that text in the Word document or deck showing (DL-337)
            let t = (parts.count > 1 ? parts[1] : "").replacingOccurrences(of: "~", with: " ")
            let js = "const w = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT); for (let n; (n = w.nextNode());) { const i = n.data.indexOf(t); if (i >= 0) { const r = document.createRange(); r.setStart(n, i); r.setEnd(n, i + t.length); const s = getSelection(); s.removeAllRanges(); s.addRange(r); return true; } } return false;"
            (model.visibleDocx?.webView ?? model.visibleDeck?.webView)?.callAsyncJavaScript(js, arguments: ["t": t], in: nil, in: .page, completionHandler: nil)
        case "office-compose": _ = model.composeOfficeComment()   // Add Comment (⌘⌥M) on the selection (a deck: else the slide): the composer opens in the margin
        case "office-post":   // office-post:<words~joined>: the composer's Post (an @claude comment is sent as it is posted)
            if let o = model.visibleOfficeMargins.first {
                let reload: () -> Void = { model.visibleDocx?.reload(); model.visibleDeck?.reload() }
                let id = model.officePost(o, text: (parts.count > 1 ? parts[1] : "").replacingOccurrences(of: "~", with: " "), reload: reload)
                FileHandle.standardError.write(Data("office-post: \(id ?? "none")\n".utf8))
            }
        case "office-type":   // office-type:<words~joined>: types into the margin's composer field (an input event, so the @ menu opens)
            let t = (parts.count > 1 ? parts[1] : "").replacingOccurrences(of: "~", with: " ")
            model.visibleOfficeMargins.first?.margin.evaluate("const f = document.querySelector('textarea'); if (!f) return false; f.focus(); f.value = \(String(reflecting: t)); f.setSelectionRange(f.value.length, f.value.length); f.dispatchEvent(new Event('input', { bubbles: true })); return true;") { _ in }
        case "office-activate":   // office-activate:<thread id>: that card active, its anchor lit (a click on it)
            if let o = model.visibleOfficeMargins.first { let id = parts.count > 1 ? parts[1] : nil; o.margin.activate(id); o.lightAnchor(id) }
        case "office-width":   // office-width:<points>: the pane width the margin lays out for (under 420 is the narrow gutter)
            model.visibleOfficeMargins.first?.paneWidth = CGFloat(Double(parts.count > 1 ? parts[1] : "") ?? 1000)
        case "office-hover":   // office-hover:<thread id>|none: the pointer over that card (its anchor lights)
            model.visibleOfficeMargins.first?.hoverAnchor(parts.count > 1 && parts[1] != "none" ? parts[1] : nil)
        case "office-closed":   // office-closed:on|off: Show Closed Comments
            model.visibleOfficeMargins.first?.showClosed = parts.count > 1 ? parts[1] == "on" : true
        case "office-step": FileHandle.standardError.write(Data("office-step: \(model.visibleOfficeMargins.first?.step(parts.count > 1 && parts[1] == "previous" ? -1 : 1) ?? "none")\n".utf8))
        case "office-dump":   // the margin's cards as laid out, one stderr line
            model.visibleOfficeMargins.first?.margin.evaluate("return JSON.stringify(duoSideMargin.dump())") { v in FileHandle.standardError.write(Data("office-dump: \(v ?? "nil")\n".utf8)) }
        case "verb":   // verb:<duo2 words>[ --as name]: a duo2 verb through the control handler, as `duo2` sends it (from a Claude session); its reply to stderr
            let words = (parts.count > 1 ? parts[1] : "").split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            guard let command = words.first else { break }
            let args = words.dropFirst().map { $0.replacingOccurrences(of: "~", with: " ") }   // a text argument joins its words with ~ (the action list splits on commas)
            model.handle(ControlRequest(token: "", command: command, args: Array(args), session: "check-session", cwd: model.projectFolder?.path)) { r in
                FileHandle.standardError.write(Data("verb \(command): ok=\(r.ok) \(r.output.replacingOccurrences(of: "\n", with: " | "))\n".utf8))
            }
        case "editor-state":
            let e = model.editor
            e.run("return duo.text()") { v in
                let disk = e.url.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "<none>"
                FileHandle.standardError.write(Data("editor-state: event=\(e.lastEvent) dirty=\(e.dirty) conflict=\(e.conflict) removed=\(e.removedOnDisk)\n  buffer=\((v as? String ?? "").debugDescription)\n  disk=\(disk.debugDescription)\n  status=\(e.url.map { e.status(of: $0) } ?? "-")\n".utf8))
            }
        case "outside":
            if let url = model.editor.url, var text = try? String(contentsOf: url, encoding: .utf8) {
                text += "\nA line added by another app.\n"
                try? text.write(to: url, atomically: false, encoding: .utf8)
            }
        case "editor":
            let e = model.editor
            e.run("""
                const c = document.querySelector('.cm-content'), cs = c && getComputedStyle(c), h = document.querySelector('.duo-h');
                return JSON.stringify({ length: duo.text().length, head: duo.text().slice(0, 60), font: cs && cs.fontSize, line: cs && cs.lineHeight,
                  padding: cs && cs.padding, bg: getComputedStyle(document.body).backgroundColor, color: cs && cs.color,
                  heading: h && getComputedStyle(h).fontSize + ' ' + getComputedStyle(h).fontWeight, added: duo.addedCount() })
                """) { v in
                FileHandle.standardError.write(Data("editor: \(e.url?.lastPathComponent ?? "-") event=\(e.lastEvent) readOnly=\(e.readOnlyReason ?? "no") conflict=\(e.conflict) \(v ?? "nil")\n".utf8))
            }
        case "type": model.visibleTerminal?.view.send(txt: parts.count > 1 ? parts[1] : "")
        case "enter": model.visibleTerminal?.view.send(txt: "\r")
        case "key":   // key:down|up|esc|tab|enter: one key into the visible terminal (menus such as the trust prompt)
            let codes = ["down": "\u{1b}[B", "up": "\u{1b}[A", "esc": "\u{1b}", "tab": "\t", "enter": "\r"]
            if parts.count > 1, let c = codes[parts[1]] { model.visibleTerminal?.view.send(txt: c) }
        case "event":  // event:esc|return|cmd-v: a real key event through the app's queue (local monitors, key window, field editor); cmd-v reads the real clipboard
            let codes: [String: (UInt16, String)] = ["esc": (53, "\u{1b}"), "return": (36, "\r"), "cmd-v": (9, "v"), "ctrl-tab": (48, "\t"), "ctrl-shift-tab": (48, "\t")]
            if parts.count > 1, let (code, chars) = codes[parts[1]], let w = FixtureHarness.window() {
                if !TestBackground.isOn { NSApp.activate(ignoringOtherApps: true) }; w.makeKey()   // a background launch never activates (F-227)
                for type in [NSEvent.EventType.keyDown, .keyUp] {
                    guard let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: parts[1] == "cmd-v" ? .command : parts[1] == "ctrl-tab" ? .control : parts[1] == "ctrl-shift-tab" ? [.control, .shift] : [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: w.windowNumber, context: nil, characters: chars,
                                                   charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code) else { continue }
                    NSApp.postEvent(e, atStart: false)
                    // With the screen locked the window can't become key and the queue drops key events after
                    // the monitors; deliver keyDown as NSApp would: key equivalents first, then the first responder.
                    // ⌃Tab is Duo's own monitor's (DL-165), which sees posted events; replaying it here would step twice.
                    if type == .keyDown, !w.isKeyWindow, !parts[1].hasPrefix("ctrl-") {
                        DispatchQueue.main.async { if !w.performKeyEquivalent(with: e) { w.sendEvent(e) } }
                    }
                }
            }
        case "template-preview": model.toggleTemplatePreview()   // the template bar's Preview (DL-146, board A2)
        case "new-task": if let p = model.currentProject?.name { model.newTask(in: p) }   // + New task in the open project
        case "explain-tasks": model.explainTasks()   // Help › Explain Tasks (DL-172)
        case "explain": if parts.count > 1, let id = ExplainerID(rawValue: parts[1]) { model.explainOpen(id) }   // explain:<projects|modes|tasks|home|director> (DL-348)
        case "show-me": if parts.count > 1, let step = GettingStartedStep(rawValue: parts[1]) { model.gettingStartedShowMe(step) }   // Show me on the card's step (DL-348, B3)
        case "getting-started": if parts.count > 1 { GettingStartedTargets.hold(parts[1]) }   // getting-started:<0|1|2|3|hidden|notice|none>: the card's state, held in memory
        case "hover-new-task": if let p = model.currentProject?.name { model.hoveredTaskRow = "\(p)/new-task-row" }   // the pointer on + New task (DL-172)
        case "board": model.showBoard(parts.count < 2 || parts[1] != "off")   // board[:off]: Sessions | Tasks (DL-148)
        case "issue-link":   // issue-link:<path>=<n>:<open|closed>[:<labels>]: a task tracks an acme/checkout issue, its state as read (DL-226; no gh)
            if parts.count > 1, let p = model.currentProject?.name {
                let kv = parts[1].split(separator: "=", maxSplits: 1).map(String.init)
                let f = (kv.count > 1 ? kv[1] : "1").split(separator: ":").map(String.init)
                if let n = Int(f[0]) {
                    let ref = IssueRef(owner: "acme", name: "checkout", number: n)
                    model.setShownTask(p, kv[0]) { $0.issue = ref.url }
                    model.issueStates[ref.url] = .info(IssueInfo(ref: ref, title: "Checkout spinner never ends on slow networks", open: (f.count > 1 ? f[1] : "open") == "open",
                                                                 labels: f.count > 2 ? f[2].split(separator: ",").map(String.init) : []))
                    model.issueFetched[ref.url] = Date()
                }
            }
        case "card": if parts.count > 1, let p = model.currentProject?.name { model.selectCard(project: p, path: parts[1]) }   // card:<path>: a click on a card
        case "hover-card":   // hover-card:<path>[=<session title>]: the pointer over a card, or one of its session rows
            if parts.count > 1, let p = model.currentProject?.name {
                let kv = parts[1].split(separator: "=", maxSplits: 1).map(String.init)
                model.hoveredCard = TaskRowHover.key(project: p, path: kv[0])
                if kv.count > 1, let s = model.fixture.sessions.first(where: { $0.project == p && $0.name == kv[1] }) {
                    model.hoveredCardSession = "\(p)/\(kv[0])#\(s.sessionId ?? "")"
                }
            }
        case "move-card":   // move-card:<path>=<status>: a card dropped on that lane
            if parts.count > 1, let p = model.currentProject?.name {
                let kv = parts[1].split(separator: "=", maxSplits: 1).map(String.init)
                if kv.count == 2 { _ = model.moveCard(project: p, path: kv[0], to: kv[1]) }
            }
        case "drag-card":   // drag-card:<path>=<lane>: hold a card over a lane, mid-drag (board 7)
            if parts.count > 1, let p = model.currentProject?.name {
                let kv = parts[1].split(separator: "=", maxSplits: 1).map(String.init)
                model.dragging = AppModel.dragPayload(card: p, path: kv[0])
                model.boardDropLane = kv.count > 1 ? kv[1] : nil
            }
        case "ask-remove-column":   // ask-remove-column:<status>: Remove Column… on that lane (its question)
            if parts.count > 1, let p = model.currentProject?.name { model.askRemoveColumn(parts[1], project: p) }
        case "add-column":   // add-column[:<after>]: the name field, as + Add Column or Add Column After… opens it
            model.addingColumn = parts.count > 1 ? parts[1] : ""
        case "hover-lane": model.hoveredLane = parts.count > 1 ? parts[1] : nil   // hover-lane:<status>: its ⋯
        case "board-filter": model.boardFilter = parts.count > 1 ? parts[1] : ""
        case "task-session":   // task-session:<path>: New Session in Task on a task in the open project
            if parts.count > 1, let p = model.currentProject?.name { model.startSession(inTask: parts[1], project: p) }
        case "hover-task":   // hover-task:<path>: the pointer over a task's row (its +, DL-112); in the open project, else the first with that note
            if parts.count > 1, let p = model.currentProject?.name ?? model.fixture.tasks?.first(where: { $0.path == parts[1] })?.project {
                model.hoveredTaskRow = TaskRowHover.key(project: p, path: parts[1])
            }
        case "keys":   // keys:<text>: real key events to whatever has the keyboard (no focusing first)
            if parts.count > 1, let w = FixtureHarness.window() {
                if !TestBackground.isOn { NSApp.activate(ignoringOtherApps: true) }; w.makeKey()   // a background launch never activates (F-227)
                for ch in parts[1] {
                    for type in [NSEvent.EventType.keyDown, .keyUp] {
                        guard let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: w.windowNumber, context: nil, characters: String(ch),
                                                       charactersIgnoringModifiers: String(ch), isARepeat: false, keyCode: 0) else { continue }
                        if w.isKeyWindow { NSApp.postEvent(e, atStart: false) } else if type == .keyDown { w.sendEvent(e) }
                    }
                }
            }
        case "focus":   // what has the keyboard, and the editor's selection
            let w = FixtureHarness.window()
            let e = model.editor
            e.run("const s = duo.selection(); return s ? s.text : ''") { v in
                FileHandle.standardError.write(Data("focus: responder=\(w?.firstResponder.map { String(describing: type(of: $0)) } ?? "nil") editor=\(e.hasFocus) selected=\(String(describing: v ?? "nil").debugDescription)\n".utf8))
            }
        case "editor-js":   // editor-js:<js>: run in the editor page (focused first), print what it returns
            let e = model.editor
            e.webView.window?.makeFirstResponder(e.webView)
            // `--then` splits on commas: write ⸴ for a comma inside the script.
            e.run(parts.count > 1 ? parts[1].replacingOccurrences(of: "⸴", with: ",") : "return null") { v in
                FileHandle.standardError.write(Data("editor-js: \(String(describing: v ?? "nil"))\n".utf8))
            }
        case "sheet":   // sheet:<button title>: press that button on the sheet attached to Duo's window
            if let w = FixtureHarness.window(), let sheet = w.attachedSheet {
                func buttons(_ v: NSView) -> [NSButton] { (v as? NSButton).map { [$0] } ?? v.subviews.flatMap(buttons) }
                let all = sheet.contentView.map(buttons) ?? []
                FileHandle.standardError.write(Data("sheet: [\(all.map(\.title).joined(separator: " | "))]\n".utf8))
                all.first(where: { $0.title == (parts.count > 1 ? parts[1] : "") })?.performClick(nil)
            } else { FileHandle.standardError.write(Data("sheet: none\n".utf8)) }
        case "search":   // search:<query>: open the modal (⇧⌘A) and type the query
            if !model.search.isOpen { model.openSearch() }
            model.searchQueryChanged(parts.count > 1 ? parts[1] : "", immediate: true)
        case "search-kind":   // search-kind:file|session|memory|any (the Kind pop-up)
            model.setSearchKind(parts.count > 1 ? SearchItem.Kind(rawValue: parts[1]) : nil)
        case "search-close": model.closeSearch()
        case "shell": model.newShell()
        case "archived": model.archivedOpen.toggle()
        case "click":   // click:<x> <y>: a real mouse click at that point of the window, from its top left
            if parts.count > 1, let w = FixtureHarness.window() {
                let xy = parts[1].split(separator: " ").compactMap { Double($0) }
                if xy.count == 2, let content = w.contentView {
                    let p = NSPoint(x: xy[0], y: content.bounds.height - xy[1])
                    for (i, type) in [NSEvent.EventType.leftMouseDown, .leftMouseUp].enumerated() {
                        if let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime + Double(i) * 0.05,
                                                      windowNumber: w.windowNumber, context: nil, eventNumber: i, clickCount: 1, pressure: 1) { w.sendEvent(e) }
                    }
                }
            }
        case "pointer":   // pointer:<x> <y>: a real mouse move to that point of the window, from its top left (hover, F-738)
            if parts.count > 1, let w = FixtureHarness.window() {
                let xy = parts[1].split(separator: " ").compactMap { Double($0) }
                if xy.count == 2, let content = w.contentView {
                    w.acceptsMouseMovedEvents = true
                    let p = NSPoint(x: xy[0], y: content.bounds.height - xy[1])
                    if let e = NSEvent.mouseEvent(with: .mouseMoved, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0) { NSApp.postEvent(e, atStart: false) }
                }
            }
        case "pointer-click":   // pointer-click:<x> <y>: a mouse down and up there, through the app's event queue as a real click comes (F-738)
            if parts.count > 1, let w = FixtureHarness.window() {
                let xy = parts[1].split(separator: " ").compactMap { Double($0) }
                if xy.count == 2, let content = w.contentView {
                    let p = NSPoint(x: xy[0], y: content.bounds.height - xy[1])
                    for (i, type) in [NSEvent.EventType.leftMouseDown, .leftMouseUp].enumerated() {
                        if let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime + Double(i) * 0.05,
                                                      windowNumber: w.windowNumber, context: nil, eventNumber: i, clickCount: 1, pressure: 1) { NSApp.postEvent(e, atStart: false) }
                    }
                }
            }
        case "ax-press":   // ax-press:<x> <y>: the button under that point of the window (top-left points), found in the accessibility tree and pressed (F-738)
            if parts.count > 1, let w = FixtureHarness.window() {
                let xy = parts[1].split(separator: " ").compactMap { Double($0) }
                guard xy.count == 2 else { break }
                let hits = Anchors.buttons(window: w, at: CGPoint(x: xy[0], y: xy[1]))
                FileHandle.standardError.write(Data("ax-press: \(hits.map { "\($0.label)@\(Int($0.frame.minX)),\(Int($0.frame.minY)) \(Int($0.frame.width))x\(Int($0.frame.height))" })\n".utf8))
                if let b = hits.last, let el = b.node as? NSAccessibilityElementProtocol { _ = (el as AnyObject).accessibilityPerformPress?() }
            }
        case "turn-state":   // turn-state[:<label>]: one line on stderr: the turn under the pointer, the row's turn, Copy's turn, the clipboard (F-738)
            if let c = model.visibleSessionId.flatMap(model.chat(for:)) {
                let n = { (id: String?) in id.flatMap { id in c.turnList.first { $0.id == id }.map { String($0.n) } } ?? "-" }
                let clip = FileActions.pasteboard.string(forType: .string).map { String($0.prefix(40)).debugDescription } ?? "-"
                FileHandle.standardError.write(Data("turn-state\(parts.count > 1 ? " " + parts[1] : ""): hover=\(n(c.ui.hoverTurn)) selected=\(n(c.ui.selectedTurn)) copied=\(n(c.ui.copiedTurn)) clip=\(clip)\n".utf8))
            }
        case "where":
            FileHandle.standardError.write(Data("where: \(model.altitude.isAllProjects ? "all" : model.currentProject?.name ?? "?") console=\(model.consoleTab ?? "-")\n".utf8))
        case "fork":   // fork:<session id prefix>: Resume as a Fork (DB-3)
            if parts.count > 1, let s = model.fixture.sessions.first(where: { $0.sessionId?.hasPrefix(parts[1]) == true }), let id = s.sessionId {
                model.open(project: s.project); model.resumeAsFork(id, in: s.project)
            }
        case "idle": model.toggleIdleList()
        case "console-state":
            let p = model.currentProject?.name ?? "-"
            FileHandle.standardError.write(Data("console-state: project=\(p) tab=\(model.consoleTab ?? "-") shells=\(model.shells(inProject: p).map { model.consoleTitle($0) }) ended=\(model.consoleTab.flatMap { model.terminals.existing($0)?.ended.map { "exit \($0.status ?? -1)" } } ?? "-") empty=\(model.consoleEmpty(project: p).map { $0.title } ?? "-") idleRows=\(model.idleRows().count)\n".utf8))
        case "similar-file": if parts.count > 1 { model.findSimilar(file: parts[1]) }   // the tree's Find Similar
        case "search-archived": model.setIncludeArchived(true)
        case "search-turns":
            if let it = model.search.selectedItem { FileHandle.standardError.write(Data("search-turns: \(it.title) \(it.turns.map { "\($0.number)\($0.matched ? "*" : "")" }) archived=\(it.archived) actions=\(model.search.actions(for: it).map(\.title))\n".utf8)) }
        case "search-scope": model.setSearchScope(parts.count > 1 && parts[1] != "all" ? parts[1] : nil)
        case "search-pick":   // search-pick:<n>: select row n
            if parts.count > 1, let n = Int(parts[1]) { model.selectSearchRow(n) }
        case "search-action":   // search-action:<SearchAction.ID raw value>
            if parts.count > 1, let id = SearchAction.ID(rawValue: parts[1]) { model.runSearchAction(id) }
        case "search-key":   // search-key:down|up|return|tab|esc|exact|narrow|send
            let keys: [String: SearchKey] = ["down": .down, "up": .up, "return": .returnKey, "tab": .tab, "esc": .escape,
                                             "exact": .toggleExact, "narrow": .narrow, "send": .chord(.sendToClaude), "extend": .extendDown,
                                             "readonly": .chord(.readOnly), "copypath": .chord(.copyPath)]
            if parts.count > 1, let k = keys[parts[1]] { model.searchKey(k) }
        case "search-state":
            let st = model.search
            var lines = ["search-state: open=\(st.isOpen) phase=\(st.phase) query=\(st.query.debugDescription) exact=\(st.exact) scope=\(st.scopeProject ?? "all") selected=\(st.selected) menu=\(st.menuOpen) coverage=\(st.coverage ?? "-")"]
            lines += st.items.prefix(12).enumerated().map { i, it in "  \(i == st.selected ? ">" : " ") \(it.goTo ? "goto" : it.kind.rawValue) \(it.project ?? "Unfiled") · \(it.title) · \(it.location) · \(it.matchedBy) \(it.date ?? "")" }
            if case .empty = st.phase { lines.append("  recents: \(st.recents.map(\.query))") }
            lines.append("  footer: ↩ \(st.returnLabel) · similar=\(st.similarTo?.title ?? "-") · at=\(model.altitude.isAllProjects ? "all" : model.currentProject?.name ?? "?") rightTab=\(model.rightTab ?? "-") console=\(model.consoleTab ?? "-")")
            FileHandle.standardError.write(Data((lines.joined(separator: "\n") + "\n").utf8))
        case "ui-state":
            let w = FixtureHarness.window()
            let fr = w?.firstResponder.map { String(describing: type(of: $0)) } ?? "-"
            FileHandle.standardError.write(Data("ui-state: renaming=\(model.renamingPath ?? "-") picking=\(model.visiblePage?.picking ?? false) picked=\(model.visiblePage?.picked?.selector ?? "-") send=\((try? model.sendTarget.get()).map { "ok \($0.key.prefix(12))" } ?? { if case .failure(let e) = model.sendTarget { return e.reason }; return "-" }()) key=\(w?.isKeyWindow ?? false) firstResponder=\(fr)\n".utf8))
        case "menus":   // the menu bar as text, to compare with the walk's mockups (DL-108): window captures don't draw it
            if let bar = NSApp.mainMenu {
                FileHandle.standardError.write(Data(("---- menus ----\n" + Self.walk(bar, 0).joined(separator: "\n") + "\n---- end menus ----\n").utf8))
            }
        case "task-menu":   // task-menu:<path>: a task's right-click menu as text (DL-115, board A or B), in the open project
            if parts.count > 1, let p = model.currentProject?.name ?? model.fixture.tasks?.first(where: { $0.path == parts[1] })?.project {
                let menu = NSHostingMenu(rootView: TaskMenuItems(model: model, project: p, path: parts[1]).environment(model))
                menu.update()
                FileHandle.standardError.write(Data(("---- task menu \(parts[1]) ----\n" + Self.walk(menu, 0).joined(separator: "\n") + "\n---- end menus ----\n").utf8))
            }
        case "expand":   // expand:<key>: open a fold (`<project>/archived`, a group's name), as a click does
            if parts.count > 1 { withDuoAnimation(.fold) { _ = model.expandedGroups.insert(parts[1]) } }
        case "collapse":   // collapse:<key>: close it again
            if parts.count > 1 { withDuoAnimation(.fold) { _ = model.expandedGroups.remove(parts[1]) } }
        case "open-sessions":   // open-sessions:<name>+<name>: as if a terminal were open for each in Duo (ENH-7, DL-133)
            let names = parts.count > 1 ? Set(parts[1].split(separator: "+").map(String.init)) : []
            model.fixtureActive = Set(model.fixture.sessions.filter { names.contains($0.name) }.map(\.tabKey))
        case "session-state":   // session-state:<name>=<needsYou|readyForReview|working|idle|resolved>[@<wait>]: as a snapshot would bring it
            let f = parts.count > 1 ? parts[1].split(separator: "=", maxSplits: 1).map(String.init) : []
            guard f.count == 2 else { break }
            let sw = f[1].split(separator: "@", maxSplits: 1).map(String.init)
            let states: [String: SessionState] = ["needsYou": .needsYou, "readyForReview": .readyForReview, "working": .working, "idle": .idle, "resolved": .resolved]
            guard let st = states[sw[0]], let i = model.fixture.sessions.firstIndex(where: { $0.name == f[0] }) else {
                FileHandle.standardError.write(Data("session-state: no session \(f[0]) or state \(sw[0])\n".utf8)); break
            }
            model.fixture.sessions[i].state = st
            if sw.count > 1 { model.fixture.sessions[i].wait = sw[1] }
        case "session-add":   // session-add:<name>=<state>@<wait>: a new session in the open project, as a snapshot would bring it
            let f = parts.count > 1 ? parts[1].split(separator: "=", maxSplits: 1).map(String.init) : []
            guard f.count == 2, let p = model.currentProject?.name, var s = model.fixture.sessions.first(where: { $0.project == p }) else { break }
            let sw = f[1].split(separator: "@", maxSplits: 1).map(String.init)
            s.name = f[0]; s.forkOf = nil; s.question = nil; s.options = nil; s.sessionId = nil; s.document = nil
            s.state = ["needsYou": .needsYou, "working": .working, "idle": .idle][sw[0]] ?? .working
            s.wait = sw.count > 1 ? sw[1] : "now"
            model.fixture.sessions.append(s)
        case "session-remove":   // session-remove:<name>: gone from the list (archived), as a snapshot would bring it
            if parts.count > 1 { model.fixture.sessions.removeAll { $0.name == parts[1] } }
        case "task-complete":   // task-complete:<path>: Mark Complete on a task in the open project (DL-130)
            if parts.count > 1, let p = model.currentProject?.name { model.completeTask(project: p, path: parts[1]) }
        case "task-open":   // task-open:<path>: Status ▸ Open, as Mark Open would (keeps a completing task)
            if parts.count > 1, let p = model.currentProject?.name { model.setTaskStatus(project: p, path: parts[1], "open") }
        case "archive-session":   // archive-session:<name>: Archive Session on its row
            if parts.count > 1, let s = model.fixture.sessions.first(where: { $0.name == parts[1] }) {
                if let why = model.setSessionArchived(s.tabKey, true) { FileHandle.standardError.write(Data("archive-session: \(why)\n".utf8)) }
            }
        case "refresh":   // refresh: start reading a snapshot now, as the 2 s timer would
            model.refreshLive()
        case "sidebar-hover":   // sidebar-hover:on|off: the pointer in the session list or out of it (Q-80)
            model.hoverSidebar(parts.count > 1 && parts[1] == "on")
        case "task-archive", "task-delete":   // task-archive:<path>, task-delete:<path>: the task's question, up and waiting (board C)
            if parts.count > 1, let p = model.currentProject?.name {
                if parts[0] == "task-archive" { model.askArchiveTask(project: p, path: parts[1]) } else { model.askDeleteTask(project: p, path: parts[1]) }
            }
        case "task-move":   // task-move:<path>=<project>: Move to Project's question (board C)
            if parts.count > 1, let p = model.currentProject?.name {
                let kv = parts[1].split(separator: "=", maxSplits: 1).map(String.init)
                if kv.count == 2 { model.askMoveTask(project: p, path: kv[0], to: kv[1]) }
            }
        // Chat mode (DL-118): the visible Claude session's chat.
        case "chat-prompt":   // chat-prompt:<text>: your message arriving in the fixture chat, as its hook brings it
            if parts.count > 1, let tab = model.consoleTab, let c = model.fixtureChats[tab] { c.log.prompt(parts[1], time: Date(), fromHook: true) }
        case "chat-screen":   // chat-screen:idle|permission|…: the fixture chat's screen, as if the dialog came or went
            if parts.count > 1, let k = ChatScreen.Kind(rawValue: parts[1]), let tab = model.consoleTab, let c = model.fixtureChats[tab] {
                c.harnessScreenKind(k)
            }
        case "chat-cwd":   // chat-cwd:<folder>: the fixture chat's folder, for the composer's @ menu (DL-133)
            if parts.count > 1, let c = model.consoleTab.flatMap({ model.fixtureChats[$0] }) { c.log.cwd = parts[1] }
        case "chat-type":   // chat-type:<text>: typed into the composer, as keys would (its menus follow)
            if parts.count > 1, let v = Self.composerView(for: model.visibleSessionId) {
                v.window?.makeFirstResponder(v)
                v.insertText(parts[1], replacementRange: v.selectedRange())
            }
        case "chat-select":   // chat-select:<substring> | chat-select:end: the composer's selection on that text, or the caret at its end
            if parts.count > 1, let v = Self.composerView(for: model.visibleSessionId) {
                let ns = v.string as NSString
                if parts[1] == "end" { v.setSelectedRange(NSRange(location: ns.length, length: 0)) }
                else {
                    let r = ns.range(of: parts[1])
                    if r.location != NSNotFound { v.setSelectedRange(r) } else { FileHandle.standardError.write(Data("chat-select: no '\(parts[1])' in the composer\n".utf8)) }
                }
            }
        case "chat-paste":   // chat-paste:text=<s>|lines=<n>|image|file=<path>: ⌘V in the composer through the menu, from a private pasteboard (never the user's)
            if parts.count > 1, let v = Self.composerView(for: model.visibleSessionId), let w = v.window {
                let pb = HarnessPasteboard.take()
                pb.clearContents()
                let kv = parts[1].split(separator: "=", maxSplits: 1).map(String.init)
                switch kv[0] {
                case "text": pb.setString(kv.count > 1 ? kv[1] : "", forType: .string)
                case "lines": pb.setString((1...(Int(kv.count > 1 ? kv[1] : "20") ?? 20)).map { "line \($0) of the pasted text" }.joined(separator: "\n"), forType: .string)
                case "image": pb.setData(HarnessPasteboard.png, forType: .png)
                case "file": pb.writeObjects([URL(fileURLWithPath: kv.count > 1 ? kv[1] : "/tmp/x.png") as NSURL])
                case "textfile": pb.setString((try? String(contentsOfFile: kv.count > 1 ? kv[1] : "", encoding: .utf8)) ?? "", forType: .string)   // the file's text, as copied from an editor
                default: break
                }
                w.makeFirstResponder(v)
                w.makeKey()
                let item = NSApp.mainMenu?.items.compactMap(\.submenu).flatMap(\.items).first { $0.action == #selector(NSText.paste(_:)) && $0.keyEquivalent == "v" }
                let enabled = item.map { v.validateUserInterfaceItem($0) }
                let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: w.windowNumber,
                                         context: nil, characters: "v", charactersIgnoringModifiers: "v", isARepeat: false, keyCode: 9)!
                var byMenu = NSApp.mainMenu?.performKeyEquivalent(with: e) ?? false
                // A window drawn in the background is never key, so the menu finds no target: send
                // the item's action to the window's first responder, as it would in the key window.
                if !w.isKeyWindow, let item, enabled == true { byMenu = NSApp.sendAction(item.action!, to: w.firstResponder, from: item) }
                let chat = v.coordinator?.chat
                FileHandle.standardError.write(Data("chat-paste: \(kv[0]) key=\(w.isKeyWindow) firstResponder=\(w.firstResponder.map { String(describing: type(of: $0)) } ?? "nil") pasteItem=\(item != nil) enabled=\(enabled.map(String.init) ?? "-") menuHandled=\(byMenu) composer=\(v.plainText.prefix(40).debugDescription) chatComposer=\((chat?.ui.composer ?? "").prefix(40).debugDescription) fallback=\(chat?.fallback.map { "\($0)" } ?? "nil")\n".utf8))
            }
        case "chat-key":   // chat-key:up|down|tab|shift-tab|return|esc: a key in the composer
            let codes: [String: UInt16] = ["up": 126, "down": 125, "tab": 48, "shift-tab": 48, "return": 36, "esc": 53]
            if parts.count > 1, let code = codes[parts[1]], let v = Self.composerView(for: model.visibleSessionId),
               let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: parts[1] == "shift-tab" ? .shift : [], timestamp: 0, windowNumber: v.window?.windowNumber ?? 0,
                                        context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code) {
                v.keyDown(with: e)
            }
        // C-73: real key events through the app's own key monitor, into a task note's references field.
        case "proof-task":   // proof-task:<root>: <root>/tasks/t.md opened as the open project's task note, the root its folder
            if parts.count > 1, let p = model.currentProject?.name {
                let root = URL(fileURLWithPath: parts[1])
                model.liveFolders[p] = root
                model.terminalsMode = .live   // the editor only opens a project's files in live mode
                model.openDocument("tasks/t.md")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { MainActor.assumeIsolated { model.pushNoteContext() } }
            }
        case "ref-focus":   // the references field takes the keyboard, as a click in it would
            // The window has to be key for the menu's Paste to have a target: this takes the focus (an approved, visible run).
            if let w = model.editor.webView.window { NSApp.setActivationPolicy(.regular); NSRunningApplication.current.activate(options: [.activateAllWindows]); if !TestBackground.isOn { NSApp.activate(ignoringOtherApps: true) }; w.makeKeyAndOrderFront(nil); w.makeFirstResponder(model.editor.webView) }
            model.editor.run("document.querySelector('.duo-fm-reffield input').focus(); return 1") { _ in }
        case "real-key":   // real-key:cmd-v=<text> (the text on the private pasteboard, then ⌘V) or key:return: a real keyDown through NSApp.sendEvent, so the local key monitor sees it as a typed key
            if parts.count > 1, let w = model.editor.webView.window ?? FixtureHarness.window() {
                let kv = parts[1].split(separator: "=", maxSplits: 1).map(String.init)
                let (chars, code, mods): (String, UInt16, NSEvent.ModifierFlags) = kv[0] == "return" ? ("\r", 36, []) : ("v", 9, .command)
                if kv[0] == "cmd-v" {
                    // WebKit reads the clipboard in its own process, by the general pasteboard's name, so the harness's
                    // private board is never seen by a web view's paste. Use the real one: every item and type is saved
                    // first and put back a second later (the paste has been read by then), whatever it held.
                    let pb = NSPasteboard.general
                    let saved = (pb.pasteboardItems ?? []).map { item in item.types.compactMap { t in item.data(forType: t).map { (t, $0) } } }
                    pb.clearContents(); pb.setString(kv.count > 1 ? kv[1] : "", forType: .string)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                        MainActor.assumeIsolated {
                            pb.clearContents()
                            let items = saved.map { entries -> NSPasteboardItem in
                                let i = NSPasteboardItem(); for (t, d) in entries { i.setData(d, forType: t) }; return i
                            }
                            if !items.isEmpty { pb.writeObjects(items) }
                            FileHandle.standardError.write(Data("key: pasteboard restored (\(saved.count) item\(saved.count == 1 ? "" : "s"))\n".utf8))
                        }
                    }
                }
                if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: mods, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                                            context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code) {
                    FileHandle.standardError.write(Data("real-key: \(kv[0]) key=\(w.isKeyWindow) active=\(NSApp.isActive) firstResponder=\(w.firstResponder.map { String(describing: type(of: $0)) } ?? "nil")\n".utf8))
                    NSApp.sendEvent(e)
                }
            }
        case "proof-report":   // where the paste went: the note's references, the field, the chat composer
            let key = model.visibleSessionId, chat = key.flatMap { model.chat(for: $0) }
            let w = model.editor.webView.window
            model.editor.run("return JSON.stringify({refs: [...document.querySelectorAll('.duo-fm-ref-name')].map(e => e.textContent), field: document.querySelector('.duo-fm-reffield input')?.value, editing: document.activeElement?.tagName, text: duo.text().split('---')[1]})") { v in
                FileHandle.standardError.write(Data("proof-report: composer=\((chat?.ui.composer ?? "").debugDescription) composerView=\((Self.composerView(for: key)?.plainText ?? "").debugDescription) firstResponder=\(w?.firstResponder.map { String(describing: type(of: $0)) } ?? "nil") note=\(v as? String ?? "?")\n".utf8))
            }
        case "chat-hover":   // chat-hover:<x>x<y>: the pointer at that point of the content (top-left origin), as the link monitor reads it (DL-132 g)
            if parts.count > 1, let w = FixtureHarness.window(), let c = w.contentView,
               let k = model.visibleSessionId, let chat = model.chat(for: k) {
                let xy = parts[1].split(separator: "x").compactMap { Double($0) }
                if xy.count == 2 {
                    let p = c.convert(NSPoint(x: xy[0], y: c.isFlipped ? xy[1] : c.bounds.height - xy[1]), to: nil)
                    chat.ui.hoverLink = ChatLinkHover.Probe.link(in: w, at: p)
                    FileHandle.standardError.write(Data("chat-hover: \(chat.ui.hoverLink?.absoluteString ?? "no link")\n".utf8))
                }
            }
        case "home-chat":   // Home's session in chat (DL-142 (6)), as the boards draw it, whatever is on screen: C-47's two composers
            model.fixtureChats["Morning triage"] = HomeListTargets.homeChat()
            model.homeTab = "Morning triage"
            model.fixtureChats["Morning triage"]?.focusComposer += 1   // as an interrupted turn does (ChatSession): Home's composer asks for the keyboard
        case "focus-check":   // C-47, F-183: only the chat on screen has a composer that can hold the keyboard
            func all(_ v: NSView) -> [ComposerTextView] { ((v as? ComposerTextView).map { [$0] } ?? []) + v.subviews.flatMap(all) }
            let visible = model.altitude.isAllProjects ? model.homeTab : model.consoleTab
            var bad: [String] = []
            for w in NSApp.windows {
                for c in w.contentView.map(all) ?? [] where c.coordinator?.chat.key != visible {
                    bad.append("composer of a chat not on screen: \(c.coordinator?.chat.key ?? "-")\(w.firstResponder === c ? " (has the keyboard)" : " (in the window)")")
                }
            }
            // And the other way round: a chat on screen that asked for the keyboard (an interrupted
            // turn, Chat about this, a board's `focusComposer`) has it, so its caret shows.
            if let visible, model.chat(for: visible)?.focusComposer ?? 0 > 0 {
                let shown = NSApp.windows.flatMap { w in (w.contentView.map(all) ?? []).filter { $0.coordinator?.chat.key == visible }.map { (w, $0) } }
                if let (w, c) = shown.first {
                    if w.firstResponder !== c, (w.firstResponder as? PasteBlockEditor)?.owner?.host !== c { bad.append("the composer on screen asked for the keyboard; \(w.firstResponder.map { String(describing: type(of: $0)) } ?? "nothing") has it") }
                } else { bad.append("the chat on screen asked for the keyboard but has no composer") }
            }
            FileHandle.standardError.write(Data("focus-check: \(bad.isEmpty ? "ok" : "FAIL: \(bad.joined(separator: "; "))")\n".utf8))
        case "focus-away":   // the window's keyboard to nothing, as a control that takes it would: focus-check must fail
            FixtureHarness.window()?.makeFirstResponder(nil)
        case "composers":   // every composer in the windows: its session, whether it's on screen, and which has the keyboard
            func all(_ v: NSView) -> [ComposerTextView] { ((v as? ComposerTextView).map { [$0] } ?? []) + v.subviews.flatMap(all) }
            for w in NSApp.windows {
                for c in w.contentView.map(all) ?? [] {
                    let shown = !c.isHiddenOrHasHiddenAncestor && c.visibleRect.width > 0
                    FileHandle.standardError.write(Data("composer: chat=\(c.coordinator?.chat.key.prefix(8) ?? "-") shown=\(shown) first=\(w.firstResponder === c) text=\(c.string.debugDescription) frame=\(c.convert(c.bounds, to: nil))\n".utf8))
                }
            }
        case "turn-uuids", "turn-hover", "turn-select", "turn-copy", "turn-rewind", "turn-fork":
            // DL-338's boards: turn-uuids stamps the fixture chat's turns with ids (the fixtures have none, so Rewind and Fork are
            // offered as they are on a real session); turn-hover:<n> / turn-select:<n> show turn n's row; turn-copy:<n> presses its Copy;
            // turn-rewind:<n> opens the Rewind sheet; turn-fork:<n> reports the fork plan (no tab is made in a fixture).
            guard let c = model.visibleSessionId.flatMap(model.chat(for:)) else { break }
            // Stamped on every action: the fixture chat's log is rebuilt now and then, which drops ids put on it earlier.
            do {
                for (i, item) in c.log.items.enumerated() {
                    switch item {
                    case .you(var y): y.uuid = "uuid-you-\(i)"; c.log.items[i] = .you(y)
                    case .claude(var t): t.uuid = "uuid-turn-\(i)"; c.log.items[i] = .claude(t)
                    default: break
                    }
                }
                FileHandle.standardError.write(Data("\(parts[0]): \(c.turnList.map { "\($0.role):\($0.uuid ?? "-")" }) rewind=\(c.turnList.first.map { c.canRewind($0.id) } ?? false) screen=\(c.screen.kind)\n".utf8))
            }
            if parts.count > 1, let n = Int(parts[1]), let t = c.turnList.first(where: { $0.n == n }) {
                switch parts[0] {
                case "turn-hover": c.ui.hoverTurn = t.id
                case "turn-select": c.ui.selectedTurn = t.id
                case "turn-copy": c.copyTurn(t.id)
                case "turn-rewind": FileHandle.standardError.write(Data("turn-rewind: \(c.askRewind(t.id) ? "asked" : "refused")\n".utf8))
                default: FileHandle.standardError.write(Data("turn-fork: \(String(describing: c.forkPlan(t.id)))\n".utf8))
                }
            }
        case "chat-clear":   // the composer emptied, as select-all and delete would
            if let c = model.visibleSessionId.flatMap(model.chat(for:)) { c.ui.composer = "" }
        case "chat-fallback":   // the visible chat falls back to the terminal with the bar, as a screen it can't show does (F-640's run)
            if let c = model.visibleSessionId.flatMap(model.chat(for:)) { c.persistsFallbackLog = false; c.fallBack(.unknownScreen, rule: "harness") }
        case "chat":   // chat:on|off
            if let k = model.visibleSessionId { model.setChatMode(parts.count > 1 && parts[1] == "off" ? .terminal : .chat, for: k) }
        case "chat-send":   // chat-send:<text>: the composer's Return
            if let c = model.visibleSessionId.flatMap(model.chat(for:)), parts.count > 1 {
                let text = parts[1]
                Task { let r = await c.send(text); FileHandle.standardError.write(Data("chat-send: \(r.ok ? "ok" : "refused: \(r.why ?? "")")\n".utf8)) }
            }
        case "chat-answer":   // chat-answer:<n>: a permission or plan card's option
            if let c = model.visibleSessionId.flatMap(model.chat(for:)), parts.count > 1, let n = Int(parts[1]),
               let o = c.screen.options.first(where: { $0.n == n }) {
                let sig = c.screen.sig
                Task { let r = await c.answerOption(n, label: o.label, sig: sig); FileHandle.standardError.write(Data("chat-answer: \(r.ok ? "ok" : "refused: \(r.why ?? "")")\n".utf8)) }
            }
        case "chat-ask":   // chat-ask:pick=<label> | toggle=<label> | next | submit | decline
            if let c = model.visibleSessionId.flatMap(model.chat(for:)), parts.count > 1 {
                let kv = parts[1].split(separator: "=", maxSplits: 1).map(String.init)
                let intent: ChatAskIntent? = switch kv[0] {
                case "pick": .pick(kv.count > 1 ? kv[1] : ""); case "toggle": .toggle(kv.count > 1 ? kv[1] : "")
                case "other": .other(kv.count > 1 ? kv[1] : ""); case "next": .next; case "submit": .submit; case "decline": .decline
                default: nil
                }
                if let intent { let sig = c.screen.sig; Task { let r = await c.ask(intent, sig: sig); FileHandle.standardError.write(Data("chat-ask: \(r.ok ? "ok" : "refused: \(r.why ?? "")")\n".utf8)) } }
            }
        case "chat-working":   // one line: what chat reads, the spinner, and the working line it draws (F-539)
            if let k = model.visibleSessionId, let c = model.chat(for: k) {
                c.reread()
                FileHandle.standardError.write(Data("chat-working: screen=\(c.screen.kind.rawValue) showing=\(c.showsChat ? "chat" : "terminal") line=\(c.workingLine ?? "-") status=\(c.screen.status ?? "-")\n".utf8))
            } else { FileHandle.standardError.write(Data("chat-working: no chat\n".utf8)) }
        case "chat-state":   // what the chat shows, for a scripted run's log
            if let k = model.visibleSessionId, let c = model.chat(for: k) {
                var lines = ["chat-state: \(k.prefix(8)) mode=\(c.mode.rawValue) showing=\(c.showsChat ? "chat" : "terminal") screen=\(c.screen.kind.rawValue) card=\(c.cardUp) fallback=\(c.fallback?.message ?? "-") version=\(c.cliVersion ?? "-") hooks=\(c.log.hooksSeen) streams=\(c.log.streams) compose=\(c.usesExternalEditor)",
                             "  mode=\(c.screen.mode?.rawValue ?? "-") composer=\(c.ui.composer.debugDescription) input=\((c.screen.input ?? "-").debugDescription) menu=\(c.screen.commands.map { ($0.selected ? "❯" : "") + $0.name })"]
                for item in c.log.items {
                    switch item {
                    case .you(let y): lines.append("  you: \(y.text.prefix(80))\(y.queued ? " (queued)" : "")")
                    case .claude(let t):
                        for seg in t.segments {
                            switch seg {
                            case .text(let x): lines.append("  claude: \(x.markdown.replacingOccurrences(of: "\n", with: " ⏎ ").prefix(120))\(x.streaming ? " …" : "")")
                            case .tools(_, let st): for s in st { lines.append("  step: \(s.verb) \(s.object.prefix(60)) [\(s.status)]\(s.detail.map { " · \($0)" } ?? "")") }
                            case .thinking(_, let secs, _): lines.append("  thought \(secs ?? 0)s")
                            case .asked(_, let q): lines.append("  asked: \(q.map(\.header))")
                            }
                        }
                    case .answer(let n): lines.append("  answer: \(n.text)")
                    case .note(let n), .divider(let n), .interrupted(let n): lines.append("  line: \(n.text)")
                    case .result(let r): lines.append("  result: \(r.summary.replacingOccurrences(of: "\n", with: " ⏎ ").prefix(140))")
                    case .side(let x): lines.append("  side: \(x.question) → \(x.answer.prefix(80))")
                    }
                }
                FileHandle.standardError.write(Data((lines.joined(separator: "\n") + "\n").utf8))
            }
        case "chat-watch":   // chat-watch:<s>[:<png>]: every 0.1 s for s seconds, the chat's state and whether its composer is drawn (F-329)
            // The card takes the composer's place, so a composer still drawn while `card=true` is a card the view
            // wasn't told about (F-328). With a png, the window is captured 1 s after the question is first read.
            guard let k = model.visibleSessionId, let c = model.chat(for: k) else { break }
            let args = parts.count > 1 ? parts[1].split(separator: ":", maxSplits: 1).map(String.init) : []
            let secs = args.first.flatMap(Double.init) ?? 10
            let png = args.count > 1 ? args[1] : nil
            let start = Date()
            var asked: Date?, drawn: Date?, captured = false
            func composerDrawn() -> Bool {
                func all(_ v: NSView) -> [ComposerTextView] { ((v as? ComposerTextView).map { [$0] } ?? []) + v.subviews.flatMap(all) }
                return NSApp.windows.contains { w in (w.contentView.map(all) ?? []).contains { $0.coordinator?.chat.key == k && !$0.isHiddenOrHasHiddenAncestor && $0.visibleRect.width > 0 } }
            }
            func ms(_ d: Date?) -> String { d.map { String(Int($0.timeIntervalSince(start) * 1000)) } ?? "-" }
            func tick() {
                let now = Date(), composer = composerDrawn()
                if asked == nil, [.question, .questionReview].contains(c.screen.kind) { asked = now }
                if asked != nil, drawn == nil, !composer, c.showsChat { drawn = now }   // chat on screen, its composer gone: the card
                FileHandle.standardError.write(Data("chat-watch: t=\(ms(now)) screen=\(c.screen.kind.rawValue) pending=\(c.pendingRequest?.tool ?? "-") card=\(c.cardUp) composerDrawn=\(composer) showing=\(c.showsChat ? "chat" : "terminal")\n".utf8))
                if let png, let a = asked, !captured, now.timeIntervalSince(a) >= 1, let w = FixtureHarness.window() {
                    captured = true
                    try? WindowCapture.content(of: w, to: URL(fileURLWithPath: png))
                    FileHandle.standardError.write(Data("chat-watch: captured \(png) at t=\(ms(now)) composerDrawn=\(composer)\n".utf8))
                }
                guard now.timeIntervalSince(start) < secs else {
                    let lag = asked.flatMap { a in drawn.map { Int($0.timeIntervalSince(a) * 1000) } }
                    FileHandle.standardError.write(Data("chat-watch: done asked=\(ms(asked)) cardDrawn=\(ms(drawn)) lagMs=\(lag.map(String.init) ?? "never")\n".utf8))
                    return
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { MainActor.assumeIsolated { tick() } }
            }
            tick()
        // Blocks the main thread for n seconds: the hang log's own check (F-208).
        case "freeze": Thread.sleep(forTimeInterval: Double(parts.count > 1 ? parts[1] : "5") ?? 5)
        case "dump":
            for t in model.terminals.all.sorted(by: { $0.key < $1.key }) {
                t.view.selectAll()
                let text = (t.view.getSelection() ?? "").split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                t.view.selectNone()
                FileHandle.standardError.write(Data("---- \(t.key) frame=\(t.view.frame.size) window=\(t.view.window != nil) ----\n\(text.prefix(12).joined(separator: "\n"))\n".utf8))
            }
            for s in model.fixture.sessions where s.sessionId != nil {
                FileHandle.standardError.write(Data("== \(s.sessionId!.prefix(8)) \(s.project)/\(s.name) [\(s.state)] wait=\(s.wait ?? "-") q=\(s.question ?? "-") opts=\(s.options ?? []) summary=\(s.summary ?? "-")\n".utf8))
            }
        // Send to Claude (DL-67): each source, into the visible session.
        case "send-file": if parts.count > 1, let p = model.filePayload(parts[1], for: model.visibleSessionId) { model.send(p) }
        case "send-session":
            if parts.count > 1, let s = model.fixture.sessions.first(where: { $0.name == parts[1] }), let p = model.sessionPayload(s.tabKey) { model.send(p) }
        case "send-project": if parts.count > 1, let p = model.projectPayload(parts[1]) { model.send(p) }
        case "doc-select":   // doc-select:<from>-<to> (character offsets)
            let r = (parts.count > 1 ? parts[1] : "0-0").split(separator: "-").compactMap { Int($0) }
            model.editor.run("duo.select(a, b); return 1", ["a": r.first ?? 0, "b": r.last ?? 0]) { _ in }
        case "send-doc-selection": model.documentSelectionPayload { if let p = $0 { model.send(p) } }
        case "html-select":  // html-select:<css selector>: select that element's contents
            model.htmlViewer.webView.callAsyncJavaScript(
                "const r = document.createRange(); r.selectNodeContents(document.querySelector(s)); getSelection().removeAllRanges(); getSelection().addRange(r); return 1",
                arguments: ["s": parts.count > 1 ? parts[1] : "body"], in: nil, in: .page, completionHandler: nil)
        case "html-click":   // html-click:<css selector>: a real mouse click at that element's centre in the page
            let wv = model.htmlViewer.webView
            wv.callAsyncJavaScript("const r = document.querySelector(s).getBoundingClientRect(); return [r.x + r.width / 2, r.y + r.height / 2]",
                                   arguments: ["s": parts.count > 1 ? parts[1] : "a"], in: nil, in: .page) { r in
                guard case .success(let v) = r, let xy = v as? [Double], xy.count == 2, let w = wv.window else { return }
                let inView = NSPoint(x: xy[0], y: wv.isFlipped ? xy[1] : wv.bounds.height - xy[1])
                let p = wv.convert(inView, to: nil)
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    if let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { w.sendEvent(e) }
                }
            }
        case "html-js-click":   // html-js-click:<css selector>: the page's own click() on it (when real mouse events can't reach WebKit)
            model.htmlViewer.webView.callAsyncJavaScript("document.querySelector(s).click(); return 1",
                arguments: ["s": parts.count > 1 ? parts[1] : "a"], in: nil, in: .page, completionHandler: nil)
        case "send-html-selection": model.htmlSelectionPayload { if let p = $0 { model.send(p) } }
        case "html-pick": if parts.count > 1 { model.htmlViewer.pick(selector: parts[1]) }
        // Direct editing (DL-354): page-edit, page-type:<selector>=><word>=><new> (as typed), page-hover:<selector>.
        case "page-edit": model.togglePageEdit()
        case "page-comment": model.addPageComment()   // Add Comment on the picked element
        case "page-compose-text":   // page-compose-text:<text>: typed into the composer (spaces as ~)
            let t = (parts.count > 1 ? parts[1] : "").replacingOccurrences(of: "~", with: " ")
            model.htmlViewerIfLoaded?.office?.margin.run("const f = document.querySelector('.duo-mg-field'); if (f) { f.value = \(PdfMargin.literal(t)); f.dispatchEvent(new Event('input')); }")
        case "page-sent":   // page-sent:<thread>:<session name>:<status>: that thread shown as sent to a session at 14:02 (spaces as ~)
            let f = (parts.count > 1 ? parts[1] : "").split(separator: ":").map(String.init)
            if f.count > 2, let o = model.htmlViewerIfLoaded?.office {
                let name = f[1].replacingOccurrences(of: "~", with: " "), status = f[2].replacingOccurrences(of: "~", with: " ")
                o.margin.setDelivery([f[0]: ["state": "sent", "name": name, "status": status, "at": "14:02", "session": "x"]], ["name": name, "status": status, "session": "x"])
            }
        case "page-thread": if let o = model.htmlViewerIfLoaded?.office, parts.count > 1 { o.activeID = parts[1]; o.margin.activate(parts[1]); o.lightAnchor(parts[1]) }
        case "page-type":
            let p = (parts.count > 1 ? parts[1] : "").components(separatedBy: "=>")
            if p.count == 3 { model.htmlViewer.webView.callAsyncJavaScript(
                "if (!__duoEdit.selectWord(s, w)) return false; document.activeElement.dispatchEvent(new InputEvent('beforeinput', {inputType: 'insertText', data: n, bubbles: true, cancelable: true})); return true",
                arguments: ["s": p[0], "w": p[1], "n": p[2]], in: nil, in: .page) { r in
                    if case .success(let v) = r { FileHandle.standardError.write(Data("page-type: \(v)\n".utf8)) } else { FileHandle.standardError.write(Data("page-type: failed\n".utf8)) } } }
        case "page-hover": if parts.count > 1 { model.htmlViewer.webView.callAsyncJavaScript("__duoEdit.hover(s); return 1", arguments: ["s": parts[1]], in: nil, in: .page) { _ in } }
        // The PowerPoint viewer (pptx-handoff): slide-go:<n>, slide-picking, slide-hover:<slide>/<id>
        // (the picker's dashed outline, B), slide-pick:<slide>/<id> (a shape picked, C).
        case "right":   // right:hidden|shown, or toggle: the right pane (DL-129), as ⌥⌘0
            model.rightCollapsed = parts.count > 1 ? parts[1] == "hidden" : !model.rightCollapsed
        case "left-width":   // left-width:<pt>: the left pane's width, as if its divider were dragged
            if let w = Double(parts.count > 1 ? parts[1] : ""), let split = NSApp.windows.lazy.compactMap({ $0.contentView.map { paneSplits($0) } }).first(where: { !$0.isEmpty }).map({ $0[model.altitude.isAllProjects ? 0 : min(1, $0.count - 1)] }),
               split.arrangedSubviews.count >= 2 {
                split.setPosition(w, ofDividerAt: 0)
                split.adjustSubviews()
                FileHandle.standardError.write(Data("left-width: \(split.arrangedSubviews.map { Int($0.frame.width) })\n".utf8))
            } else { FileHandle.standardError.write(Data("left-width: no split\n".utf8)) }
        case "right-width":   // right-width:<pt>: the right pane's width, as if its divider were dragged
            if let w = Double(parts.count > 1 ? parts[1] : ""), let split = NSApp.windows.lazy.compactMap({ $0.contentView.map { paneSplits($0) } }).first(where: { !$0.isEmpty }).map({ $0[model.altitude.isAllProjects ? 0 : min(1, $0.count - 1)] }),
               split.arrangedSubviews.count >= 2 {
                split.setPosition(split.bounds.width - w - split.dividerThickness, ofDividerAt: split.arrangedSubviews.count - 2)
                split.adjustSubviews()
                FileHandle.standardError.write(Data("right-width: \(split.arrangedSubviews.map { Int($0.frame.width) })\n".utf8))
            } else { FileHandle.standardError.write(Data("right-width: no split\n".utf8)) }
        // The Word viewer (docx-viewer-handoff): docx-menu:open|close, docx-markup:<all|simple|none|original>,
        // docx-person:<name>, docx-hover:<change id or text> (the label above a change), docx-ask-convert
        // (the question Convert to Markdown… asks), docx-dump (the viewer's state on stderr).
        case "docx-menu": model.docxMenuOpen = parts.count > 1 ? parts[1] == "open" : !model.docxMenuOpen
        case "docx-markup": model.setMarkup(mode: parts.count > 1 ? parts[1] : "all")
        case "docx-person": model.setMarkup(person: .some(parts.count > 1 ? parts[1] : nil))
        case "docx-hover": if parts.count > 1 { model.docxViewer.hover(parts[1]) }
        case "docx-picking": model.docxViewer.startPicking()   // Select Text on
        case "docx-pick-hover": if parts.count > 1 { model.docxViewer.hoverPicker(parts[1]) }   // docx-pick-hover:<paraId or c:id>
        case "docx-pick": if parts.count > 1 { model.docxViewer.pick(selector: parts[1]) }   // a paragraph or comment picked
        case "docx-send-picked": if let d = model.visiblePage as? DocxViewer, let p = d.pickedParagraph { FileHandle.standardError.write(Data("docx payload:\n\(SendFormat.paragraph(p, path: d.url?.path ?? "", thread: d.pickedThread))\n".utf8)) }
        case "docx-ask-convert": if let t = model.rightTab { model.askConvertToMarkdown(t) }
        case "docx-dump":
            let v = model.docxViewer
            FileHandle.standardError.write(Data("docx: \(v.url?.lastPathComponent ?? "-") state=\(v.state) people=\(v.people.map { "\($0.name):\($0.count)" }) changes=\(v.changeCount) comments=\(v.comments.count) drawMillis=\(v.drawMillis) frameChanges=\(v.frameChanges) blocked=\(v.blocked)\n".utf8))
            v.pageStats { st in FileHandle.standardError.write(Data("docx page: \(st)\n".utf8)) }
        case "slide-go": model.deckViewer.go(Int(parts.count > 1 ? parts[1] : "1") ?? 1)
        case "slide-picking": model.deckViewer.startPicking()
        case "slide-hover": if parts.count > 1 { model.deckViewer.hover(parts[1]) }
        case "slide-pick": if parts.count > 1 { model.deckViewer.pick(selector: parts[1]) }
        case "html-snapshot":   // html-snapshot:<png path>: what the page web view draws
            let path = parts.count > 1 ? parts[1] : "/tmp/duo-html.png"
            model.htmlViewer.webView.takeSnapshot(with: nil) { image, _ in
                if let t = image?.tiffRepresentation, let png = NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:]) {
                    try? png.write(to: URL(fileURLWithPath: path))
                }
                FileHandle.standardError.write(Data("html-snapshot: \(image != nil ? path : "failed")\n".utf8))
            }
        case "send-picked": model.sendPickedElement(to: model.visibleSessionId)
        case "send-picked-new": model.sendPickedElement(to: nil)   // Send To ▸ New Session
        case "dump-tail":   // the visible terminal's last lines
            if let t = model.visibleTerminal {
                t.view.selectAll()
                let lines = (t.view.getSelection() ?? "").split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                t.view.selectNone()
                FileHandle.standardError.write(Data("---- tail \(t.key) ----\n\(lines.suffix(30).joined(separator: "\n"))\n".utf8))
            }
            if let l = model.lastSent { FileHandle.standardError.write(Data("---- lastSent to \(l.key.prefix(8)) ----\n\(l.text)\n----\n".utf8)) }
            if let l = model.lastDrafted { FileHandle.standardError.write(Data("---- lastDrafted into \(l.key.prefix(8)) ----\n\(l.text.debugDescription)\n----\n".utf8)) }
        case "browser":   // browser:<url>: a browser tab on that address (duo2 browser open)
            if parts.count > 1, let u = AllowedSites.url(from: parts[1]) { model.newBrowserTab(u) }
        case "browser-cookies":   // the visible tab's store: persistent or not, and each cookie's domain and name (never values; C-32)
            guard let store = model.visibleWebTab?.webView.configuration.websiteDataStore else {
                FileHandle.standardError.write(Data("browser-cookies: no browser tab\n".utf8)); break
            }
            store.httpCookieStore.getAllCookies { cookies in
                let names = cookies.map { "\($0.domain) \($0.name)" }.sorted()
                let google = names.filter { $0.contains("google.") }
                FileHandle.standardError.write(Data("browser-cookies: persistent=\(store.isPersistent) count=\(cookies.count) google=\(google.count)\n\(names.map { "  " + $0 }.joined(separator: "\n"))\n".utf8))
            }
        case "browser-click":   // browser-click:<css selector>: duo2 browser click, real mouse events (DL-124)
            if parts.count > 1 { model.visibleWebTab?.click(selector: parts[1]) { FileHandle.standardError.write(Data("browser-click: \($0 ?? "no match")\n".utf8)) } }
        case "download-notice":   // download-notice:<file name>[=<error>]: the visible tab's download notice, with nothing downloaded (Q-66)
            if parts.count > 1, let t = model.visibleWebTab {
                let kv = parts[1].split(separator: "=", maxSplits: 1).map(String.init)
                let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
                t.download = DownloadRecord(file: downloads.appending(path: kv[0]), error: kv.count > 1 ? kv[1] : nil, tab: t.id)
            }
        case "download-running":   // download-running:<file name>=<done>/<total bytes>: the visible tab's running-download notice (DL-132 h)
            if parts.count > 1, let t = model.visibleWebTab {
                let kv = parts[1].split(separator: "=", maxSplits: 1).map(String.init)
                let n = (kv.count > 1 ? kv[1] : "0/0").split(separator: "/").map { Int64($0) ?? 0 }
                t.running = .init(name: kv[0], done: n.first ?? 0, total: n.count > 1 ? n[1] : 0)
            }
        case "browser-key":   // browser-key:=|-|0|p: ⌘ and the key, with the page holding the keyboard, as NSApp delivers it (no activation)
            if parts.count > 1, let t = model.visibleWebTab, let w = t.webView.window,
               let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: ProcessInfo.processInfo.systemUptime,
                                        windowNumber: w.windowNumber, context: nil, characters: parts[1], charactersIgnoringModifiers: parts[1], isARepeat: false, keyCode: 0) {
                w.makeFirstResponder(t.webView)
                let handled = w.performKeyEquivalent(with: e) || NSApp.mainMenu?.performKeyEquivalent(with: e) == true
                FileHandle.standardError.write(Data("browser-key: ⌘\(parts[1]) handled=\(handled) zoom=\(t.zoom)\n".utf8))
            }
        case "drag-lift":   // drag-lift:<project>: a tile picked up on the map (it sinks), as a real drag starts
            model.dragging = parts.count > 1 ? AppModel.dragPayload(project: parts[1]) : nil
        case "drag-over":   // drag-over:<project>: the dragged tile held over another (it rises)
            model.dropTarget = parts.count > 1 ? parts[1] : nil
        case "drag-land":   // drag-land:<project>=<note>: the drag ends and that tile shows what arrived
            let f = parts.count > 1 ? parts[1].split(separator: "=", maxSplits: 1).map(String.init) : []
            model.dragging = nil; model.dropTarget = nil
            if let name = f.first { model.landedNote = f.count > 1 ? f[1] : "2 sessions moved in"; model.landed = name }
        case "video": if parts.count > 1 { VideoTargets.act(parts[1], on: model) }   // video:<verb>=<arg>: the intro video's scene 7 (VideoTargets+S7)
        case "anchors":   // anchors:<path.json>: every named element's frame in window points (H2)
            if parts.count > 1, let window = FixtureHarness.window() {
                do { try Anchors.write(window: window, to: URL(fileURLWithPath: parts[1])) }
                catch { FileHandle.standardError.write(Data("anchors: failed: \(error.localizedDescription)\n".utf8)) }
            }
        case "film", "filmw":   // film:<png prefix>:<ms>|<ms>|…: frames at those offsets from now, <prefix>-<ms>.png (Q-77); filmw: with the toolbar
            let f = parts.count > 1 ? parts[1].split(separator: ":", maxSplits: 1).map(String.init) : []
            guard f.count == 2, let window = FixtureHarness.window() else { break }
            let started = CACurrentMediaTime()
            for ms in f[1].split(separator: "|").compactMap({ Int($0) }) {
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(ms) / 1000) {
                    MainActor.assumeIsolated {
                        let path = "\(f[0])-\(ms).png"
                        let late = Int(((CACurrentMediaTime() - started) * 1000).rounded()) - ms
                        // Web views (the editor, the deck) draw from their own snapshots, as the capture does.
                        WindowCapture.withWebSnapshots(in: window) {
                            do {
                                if parts[0] == "filmw" { try WindowCapture.window(window, to: URL(fileURLWithPath: path)) }
                                else { try WindowCapture.content(of: window, to: URL(fileURLWithPath: path)) }
                            } catch {
                                FileHandle.standardError.write(Data("film: \(path) failed: \(error.localizedDescription)\n".utf8))
                            }
                            FileHandle.standardError.write(Data("film: \(path) (\(late) ms late)\n".utf8))
                        }
                    }
                }
            }
        case "menu-open": model.contextMenuSession = parts.count > 1 ? parts[1] : nil   // a session row as its context menu leaves it (Q-147)
        case "pane":   // pane:left|middle|right|next|previous: the active pane (DL-165)
            switch parts.count > 1 ? parts[1] : "" {
            case "next": model.nextPane()
            case "previous": model.previousPane()
            case let n: if let pane = DuoPane(rawValue: n) { model.activate(pane) }
            }
        case "tab":   // tab:next|previous: the active pane's tabs (⌃Tab, ⌃⇧Tab)
            if parts.count > 1, ["next", "previous"].contains(parts[1]) { model.cycleTab(forward: parts[1] == "next") }
        case "pane-state":   // one line on stderr: the active pane, the tabs, and what has the keyboard
            let r = FixtureHarness.window()?.firstResponder
            FileHandle.standardError.write(Data("pane=\(model.activePane.rawValue) console=\(model.consoleTab ?? "-") right=\(model.rightTab ?? "-") home=\(model.homeTab ?? "-") responder=\(r.map { String(describing: type(of: $0)) } ?? "nil")\n".utf8))
        case let a where a.hasPrefix("wait"): break
        case let a where a.hasPrefix("perf-"): ChatPerf.perform(parts, on: model)   // chat mode's performance runs (F-157)
        default: FileHandle.standardError.write(Data("Unknown action '\(action)'\n".utf8))
        }
    }

    /// Runs `then` on the deck preview once it has drawn its slides (polls for up to two minutes).
    static func whenDeckReady(_ then: @escaping @MainActor (DeckPreview) -> Void) {
        Task { @MainActor in
            for _ in 0..<240 {
                if let p = DeckPreviewHub.current, p.viewer.state == .ready, p.viewer.count > 0 { return then(p) }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    /// Window `n` (1 is the primary), by its model: never by title, though window 1 keeps "Duo" as its
    /// title so captures and scripts are unchanged (multi-window slice 0).
    @MainActor public static func window(_ n: Int = 1) -> NSWindow? {
        let models = AppCore.current?.models ?? []
        if models.indices.contains(n - 1), let w = models[n - 1].window { return w }
        return n == 1 ? NSApp.windows.first { $0.title == "Duo" } : nil
    }

    /// A second or later window in a scripted run (multi-window slice 1): drawn as window 1 is (sRGB, the design
    /// size), 22 pt down and right; the actions and the capture stay window 1's.
    public static func configureMore(_ window: NSWindow, options: LaunchOptions) {
        window.isRestorable = false
        window.tabbingMode = .disallowed
        guard options.state != nil || options.capturing else { return }
        window.colorSpace = .sRGB
        let chrome = window.frame.height - window.contentLayoutRect.height
        let size = options.windowSize.map { CGSize(width: $0.width, height: $0.height - designContentTop) } ?? contentSize
        let top = window.frame.maxY
        window.setFrame(CGRect(x: window.frame.minX, y: top - size.height - chrome, width: size.width, height: size.height + chrome), display: true)
    }

    public static func configure(_ window: NSWindow, model: AppModel, options: LaunchOptions) {
        if options.capturing { FileHandle.standardError.write(Data("trace configure\n".utf8)) }
        window.isRestorable = false
        window.tabbingMode = .disallowed
        guard options.state != nil || options.capturing else { return }

        // Render in sRGB so captured pixels are the token values exactly. Otherwise the window
        // draws in the display's colour space and the capture is off by a unit after conversion.
        window.colorSpace = .sRGB

        // The system toolbar may not be 38 high; the panes start below whatever it is (§0.4),
        // so size the area below it to exactly the design's.
        let chrome = window.frame.height - window.contentLayoutRect.height
        let contentSize = options.windowSize.map { CGSize(width: $0.width, height: $0.height - designContentTop) } ?? contentSize
        let height = contentSize.height + chrome
        let screen = window.screen?.visibleFrame ?? .zero
        let origin = CGPoint(x: max(screen.minX, screen.midX - contentSize.width / 2),
                             y: max(screen.minY, screen.maxY - height))
        window.setFrame(CGRect(origin: origin, size: CGSize(width: contentSize.width, height: height)), display: true)

        // Scripted actions, one every 0.6 s, so each change renders before the next; `wait:<s>`
        // holds the rest (and the capture) back, for a session's turn to finish.
        var at = 0.0
        for action in options.thenActions {
            if action.hasPrefix("wait:") { at += Double(action.dropFirst(5)) ?? 0; continue }
            // `+<action>` runs a beat after the one before it, not 0.6 s later: `film:` right after its trigger.
            let together = action.hasPrefix("+")
            let act = together ? String(action.dropFirst()) : action
            at += together ? 0.02 : 0.6
            DispatchQueue.main.asyncAfter(deadline: .now() + at) { perform(act, on: model) }
        }

        guard options.capturing else { return }
        holdsPeek = true
        // Give SwiftUI and the split view a moment to settle at the new size. When the peek
        // should be open, also wait for its popover to be on screen and done animating: a fixed
        // delay sometimes caught it half-drawn or not yet there (F-44).
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5 + at) {
            whenPopoverSettled(model: model) { capture() }
        }

        // The peek is a transient popover: it closes when Duo stops being the active app, as when a
        // background launch is activated and the user's own app takes focus back (C-35). A capture
        // holds `peekOpen` (`holdsPeek`), so SwiftUI keeps it up.
        func whenPopoverSettled(model: AppModel, tries: Int = 0, then: @escaping @MainActor () -> Void) {
            let shown = NSApp.windows.contains { $0.isVisible && $0.className.contains("Popover") }
            if !model.peekOpen || (shown && tries > 0) || tries >= 30 {
                // One more beat after it appears, for the fade-in.
                DispatchQueue.main.asyncAfter(deadline: .now() + (model.peekOpen ? 0.4 : 0)) { MainActor.assumeIsolated { then() } }
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                MainActor.assumeIsolated { whenPopoverSettled(model: model, tries: shown ? max(tries, 1) : tries + 1, then: then) }
            }
        }

        // Web views are drawn from their own snapshots, so they show even when the window is
        // covered or the screen is locked (F-120). The trace says whether the window was on screen.
        func capture() {
            FileHandle.standardError.write(Data("trace capture onScreen=\(window.occlusionState.contains(.visible)) active=\(NSApp.isActive) background=\(TestBackground.isOn) editorReady=\(model.editor.isPageReady)\n".utf8))
            WindowCapture.withWebSnapshots(in: window) { captureNow() }
        }

        func captureNow() {
            var failed = false
            do {
                if let path = options.capturePath {
                    try WindowCapture.content(of: window, to: URL(fileURLWithPath: path))
                    print("captured content \(path)")
                }
                if let path = options.captureWindowPath {
                    try WindowCapture.window(window, to: URL(fileURLWithPath: path))
                    print("captured window \(path)")
                }
            } catch {
                FileHandle.standardError.write(Data("capture failed: \(error.localizedDescription)\n".utf8))
                failed = true
            }
            fflush(stdout)
            beforeExit?()  // exit() skips willTerminate: end sessions, remove the endpoint
            exit(failed ? 1 : 0)
        }
    }
}

/// The window's three-pane splits, All projects' then the project's (for `right-width:`). Both
/// altitudes stay alive, so the first alone is often the wrong one (DL-129).
@MainActor func paneSplits(_ v: NSView) -> [NSSplitView] {
    if let s = v as? NSSplitView, s.arrangedSubviews.count >= 3 { return [s] }
    return v.subviews.flatMap(paneSplits)
}

/// A private pasteboard standing in for the general one in harness runs, so a scripted paste never
/// reads or changes the user's clipboard.
@MainActor enum HarnessPasteboard {
    static let name = NSPasteboard.Name("com.dudgeon.duo.harness-paste")
    /// By name, never through the swapped method (after the swap that one is the general board).
    static var board: NSPasteboard { NSPasteboard(name: name) }
    private static var swapped = false
    static func take() -> NSPasteboard {
        if !swapped, let a = class_getClassMethod(NSPasteboard.self, #selector(getter: NSPasteboard.general)),
           let b = class_getClassMethod(NSPasteboard.self, #selector(NSPasteboard.duoHarnessGeneral)) {
            method_exchangeImplementations(a, b); swapped = true
        }
        precondition(NSPasteboard.general.name == name, "the harness paste must never reach the user's clipboard")
        return board
    }
    /// A 64×48 red PNG.
    static var png: Data {
        let img = NSImage(size: NSSize(width: 64, height: 48), flipped: false) { r in NSColor.systemRed.setFill(); r.fill(); return true }
        let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
        return rep.representation(using: .png, properties: [:])!
    }
}

extension NSPasteboard {
    @objc class func duoHarnessGeneral() -> NSPasteboard { NSPasteboard(name: NSPasteboard.Name("com.dudgeon.duo.harness-paste")) }   // HarnessPasteboard.name
}
