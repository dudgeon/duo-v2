import AppKit
import DuoControl
import DuoSearch
import Foundation

/// What each `duo2` verb does in the app (DL-71, DL-72). The verbs and their help are the action
/// registry (`DuoAction.all`); this is their behaviour, calling the same model methods the UI
/// uses. `DuoChecks` fails if an app verb has no case here.
extension AppModel {
    public struct Reply {
        public var ok: Bool
        public var text: String
        public var json: Any?
        public var code: Int32?
        public static func ok(_ text: String, _ json: Any? = nil) -> Reply { Reply(ok: true, text: text, json: json) }
        public static func fail(_ text: String, code: Int32? = nil) -> Reply { Reply(ok: false, text: text, json: nil, code: code) }
    }

    /// Verbs the app answers (everything not `local`); for the check.
    public static let appVerbs: Set<ActionID> = Set(DuoAction.all.filter { !$0.local }.map(\.id))

    public func handle(_ req: ControlRequest, done: @escaping @MainActor (ControlResponse) -> Void) {
        guard let (action, rest) = DuoAction.resolve([req.command] + req.args) else {
            return done(.init(ok: false, output: "unknown command '\(req.command)'. Run `duo2 help`. If this duo2 is newer than the Duo that is running, update Duo (Duo › Check for Updates…)."))
        }
        let inv = Invocation(rest)
        perform(action.id, inv, req) { r in
            if r.ok, inv.json, let j = r.json ?? (r.text as Any?),
               let data = try? JSONSerialization.data(withJSONObject: j is String ? ["result": j] : j, options: [.prettyPrinted, .sortedKeys, .fragmentsAllowed]) {
                done(.init(ok: true, output: String(decoding: data, as: UTF8.self)))
            } else {
                done(.init(ok: r.ok, output: r.text, code: r.ok ? nil : r.code))
            }
        }
    }

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func perform(_ id: ActionID, _ inv: Invocation, _ req: ControlRequest, _ done: @escaping @MainActor (Reply) -> Void) {
        switch id {
        // MARK: Windows (multi-window slice 1)
        case .windowList, .windowNew, .windowFocus, .windowClose, .windowColour:
            windowVerb(id, inv, done)

        // MARK: Duo
        case .ping:
            done(.ok("Duo \(getpid()), \(terminalsMode == .live ? "live" : "fixture"), \(fixture.projects.count) projects"))
        case .status:
            done(statusReply())
        case .needsYou:
            let list = fixture.needsYou
            let lines = list.map { s in "\(s.project) / \(s.name)" + (s.wait.map { " · \($0)" } ?? "") + (s.question.map { "\n  \($0)" } ?? "") }
            done(.ok(lines.isEmpty ? "Nothing needs you." : lines.joined(separator: "\n"), list.map { sessionJSON($0) }))
        case .undo:
            guard let m = window?.undoManager, m.canUndo else { return done(.fail("nothing to undo")) }
            let name = m.undoActionName
            m.undo()
            done(.ok("Undid \(name.isEmpty ? "the last change" : name)."))

        // MARK: What's on screen
        case .goAll: zoomOut(); done(.ok("Showing All projects."))
        case .goHome: guard fixture.home != nil else { return done(.fail("No Home folder is set.")) }; goHome(); done(.ok("Showing Home's page."))
        case .open:
            guard let name = inv[0] else { return done(.fail("usage: \(id.action.usage)")) }
            guard let p = project(named: name) else { return done(noProject(name)) }
            var session: String?
            if let s = inv[1] { guard let found = findSession(s, in: p.name) else { return done(.fail("no session '\(s)' in \(p.name)")) }; session = found.name }
            let m = open(project: p.name, session: session)   // another window may show it (DL-308)
            if let f = inv.flags["file"] {
                guard let rel = relativePath(f, project: p.name, cwd: req.cwd) else { return done(.fail("'\(f)' isn't in \(p.name)")) }
                m.openDocument(rel)
            }
            // A project lives in one window (DL-308): say so when its window came forward instead (F-582).
            done(.ok(m === self ? "Opened \(p.name)." : "\(p.name) is in window \(m.windowNumber); brought it forward."))
        case .peek:
            let want = inv[0].map { $0 == "open" } ?? !peekOpen
            if want != peekOpen { togglePeek() }
            done(.ok(peekOpen ? "Peek open." : "Peek closed."))
        case .peekJump:
            guard peekOpen else { return done(.fail("the peek isn't open")) }
            jumpToPeekSelection(); done(.ok("Jumped."))
        case .viewSidebar:
            guard !altitude.isAllProjects else { return done(.fail("All projects has no sidebar", code: 64)) }   // DL-336
            if inv[0] == "peek" {
                guard splits.sidebarFolded else { return done(.fail("the sidebar isn't folded by a split view; use show, hide or toggle")) }
                splits.peek.toggle()
                return done(.ok(splits.peek ? "Sidebar peeking over the console." : "Peek closed."))
            }
            switch inv[0] { case "show": leftCollapsed = false; case "hide": leftCollapsed = true; default: toggleSidebarOrPeek() }
            done(.ok(leftCollapsed ? "Left pane hidden." : "Left pane showing."))
        case .split:
            if let w = inv.flags["with"] {
                // Slice 2 (DL-278): two documents, both editable; with no <file>, beside the showing tab.
                guard let (p, other) = locate(w, inv, req) else { return done(.fail("'\(w)' isn't a file in a project Duo knows")) }
                if currentProject?.name != p { open(project: p) }
                let source: String
                if let f = inv[0] {
                    guard let (p2, rel) = locate(f, inv, req), p2 == p else { return done(.fail("'\(f)' isn't a file in \(p)")) }
                    source = rel
                } else {
                    guard let t = rightTab, t.contains("."), !t.hasPrefix("web:") else { return done(.fail("no document is showing to open \(other) beside; name one: `duo2 split <file> --with \(other)`")) }
                    source = t
                }
                guard openSplitView(source, with: other) else {
                    return done(.fail("can't open \(other) beside \(source): both must be text files that exist, different, and \(source) not already in a split"))
                }
                return done(.ok("Split view: \(splitTab(rightTab).map { "\($0.source) and \($0.with ?? $0.kind.sideName)" } ?? other).\n" + splitReport()))
            }
            guard let f = inv[0] else { return done(.ok(splitReport())) }
            guard let (p, rel) = locate(f, inv, req) else { return done(.fail("'\(f)' isn't a file in a project Duo knows")) }
            if currentProject?.name != p { open(project: p) }
            let side = inv.flags["side"].flatMap(SplitSide.init(rawValue:))
            guard previewKind(forTab: rel) != nil else { return done(.fail("\(rel) has no preview to show beside it")) }
            guard openSplitView(rel, side: side) else { return done(.fail("can't open \(rel) in split view (live mode, and a file that exists)")) }
            done(.ok("Split view: \(rel) with its preview.\n" + splitReport()))
        case .splitClose:
            guard showingSplit != nil else { return done(.fail("no split view is showing")) }
            if let s = inv.flags["side"] {
                guard let side = SplitSide(rawValue: s) else { return done(.fail("usage: \(id.action.usage)")) }
                closeSplitSide(side)
            } else if let t = showingSplit { closeSplitView(t.source) }
            done(.ok("Closed."))
        case .splitSeparate:
            guard let t = showingSplit, t.isDocPair else { return done(.fail("no split view of two documents is showing")) }
            separateDocPair(t.source)
            done(.ok("Both documents are ordinary tabs again."))
        case .splitFocus:
            guard showingSplit != nil else { return done(.fail("no split view is showing")) }
            guard let side = inv[0].flatMap(SplitSide.init(rawValue:)) else { return done(.fail("usage: \(id.action.usage)")) }
            focusSplitSide(side)
            done(.ok("Active side: \(side.rawValue)."))
        case .splitUnfold:
            guard showingSplit != nil else { return done(.fail("no split view is showing")) }
            unfoldSplit(); done(.ok(splitReport()))
        case .splitSwap:
            guard showingSplit != nil else { return done(.fail("no split view is showing")) }
            swapSplitSides(); done(.ok(splitReport()))
        case .splitRatio:
            guard showingSplit != nil else { return done(.fail("no split view is showing")) }
            guard let r = inv[0].flatMap(Double.init), SplitGeometry.ratioRange.contains(r) else { return done(.fail("usage: \(id.action.usage)")) }
            setSplitRatio(r); done(.ok(splitReport()))
        case .viewRight:
            switch inv[0] { case "show": rightCollapsed = false; case "hide": rightCollapsed = true; default: rightCollapsed.toggle() }
            done(.ok(rightCollapsed ? "Right pane hidden." : "Right pane showing."))
        case .viewSort:
            guard let s = inv[0].flatMap(MapSort.init(rawValue:)) else { return done(.fail("usage: \(id.action.usage)")) }
            setMapSort(s)
            done(.ok("All projects sorted by \(s.title.lowercased())."))
        case .viewFilter:
            let text = inv.positional.joined(separator: " ")
            if altitude.isAllProjects, homeView == .list {
                // Answered once search has: the matches, best first, as the List shows them.
                listFilter = text
                return listFilterChanged { m in
                    guard !text.isEmpty else { return done(.ok("Filter cleared.")) }
                    let lines = m.prefix(20).map { "  \($0.row.session.name) · \($0.row.project)" + ($0.passage.map { " — \($0.prefix(100))" } ?? "") }
                    done(.ok((["\(m.count) session\(m.count == 1 ? " matches" : "s match") '\(text)'."] + lines).joined(separator: "\n")))
                }
            }
            mapFilter = text
            let m = mapLayout
            done(.ok(mapFilter.isEmpty ? "Filter cleared." : "\(m.shown) of \(m.total) match '\(mapFilter)'."))
        case .gettingStarted:
            // The card (DL-348): shared by every window, kept in Duo's state.
            let g = GettingStarted.shared
            switch inv[0] ?? "state" {
            case "show": showGettingStarted()
            case "hide":
                guard g.visible else { return done(.fail("the Getting started card isn't showing")) }
                g.hide()
            case "undo":
                guard g.state?.phase == .hidden else { return done(.fail("nothing was hidden")) }
                g.undoHide()
            case "done":
                guard g.allDone else { return done(.fail("Done comes after all three steps are ticked (\(g.count) of 3)")) }
                g.done()
            case "state": break
            default: return done(.fail("usage: \(id.action.usage)"))
            }
            done(.ok(gettingStartedReport))
        case .explain:
            guard let word = inv[0], let which = ExplainerID(rawValue: word == "chat" || word == "terminal" ? "modes" : word) else { return done(.fail("usage: \(id.action.usage)")) }
            explainOpen(which)
            done(.ok("Explaining \(ExplainerContent.content(which).title)."))
        case .viewHome:
            switch inv[0] {
            case "board": setHomeView(.board)
            case "list": setHomeView(.list)
            case "toggle": setHomeView(homeView == .list ? .board : .list)
            case nil: break
            default: return done(.fail("usage: \(id.action.usage)"))
            }
            if let a = inv.flags["archived"] {
                guard a == "on" || a == "off" else { return done(.fail("usage: \(id.action.usage)")) }
                listShowsArchived = a == "on"
            }
            done(.ok("All projects shows the \(homeView.title)\(homeView == .list && !listShowsArchived ? ", archived sessions hidden" : "")."))
        case .viewList:
            guard inv[0] == "group", let g = inv[1].flatMap(ListGroup.init(rawValue:)) else { return done(.fail("usage: \(id.action.usage)")) }
            setListGroup(g)
            done(.ok("The List is grouped by \(g.rawValue)."))
        case .viewFormatBar:
            switch inv[0] { case "show": setFormatBarHidden(false); case "hide": setFormatBarHidden(true); default: setFormatBarHidden(!formatBarHidden) }
            done(.ok(formatBarHidden ? "Formatting bar hidden." : "Formatting bar on (it shows while a Markdown document has the keyboard)."))
        case .viewHidden:
            switch inv[0] { case "on": setShowHiddenFiles(true); case "off": setShowHiddenFiles(false); default: setShowHiddenFiles(!showHiddenFiles) }
            done(.ok(showHiddenFiles ? "Hidden files showing." : "Hidden files hidden."))
        case .viewFolder:
            guard let f = inv[0], currentProject != nil else { return done(.fail(currentProject == nil ? "no project is open" : "usage: \(id.action.usage)")) }
            let path = f.hasSuffix("/") ? String(f.dropLast()) : f
            if (inv[1] == "open") != isFolderOpen(path) { toggleFolder(path) }
            done(.ok("\(path)/ \(isFolderOpen(path) ? "open" : "closed")."))
        case .viewFiles:
            guard terminalsMode == .live, currentProject != nil else { return done(.fail("no project is open")) }
            switch inv[0] { case "expand": setFilesFolded(false); case "collapse": setFilesFolded(true); default: return done(.fail("usage: \(id.action.usage)")) }
            done(.ok("Files \(isFilesFolded ? "folded" : "showing")."))
        case .viewPane:
            guard let arg = inv[0] else { return done(.fail("usage: \(id.action.usage)")) }
            switch arg {
            case "next": nextPane()
            case "previous": previousPane()
            default:
                guard let pane = DuoPane(rawValue: arg) else { return done(.fail("usage: \(id.action.usage)")) }
                guard visiblePanes().contains(pane) else { return done(.fail("The \(pane.rawValue) pane is hidden. Panes showing: \(visiblePanes().map(\.rawValue).joined(separator: ", ")).")) }
                activate(pane)
            }
            done(.ok("Active pane: \(activePane.rawValue).", ["pane": activePane.rawValue]))
        case .viewTab:
            guard let tab = inv[0] else { return done(.fail("usage: \(id.action.usage)")) }
            if tab == "next" || tab == "previous" {
                let pane = activePane
                guard tabCount(in: pane) > 0 else { return done(.fail("The \(pane.rawValue) pane has no tabs.")) }
                cycleTab(forward: tab == "next")
                let title = currentTabTitle(in: pane) ?? ""
                return done(.ok("Showing \(title) in the \(pane.rawValue) pane.", ["pane": pane.rawValue, "tab": currentTabKey(in: pane) ?? "", "title": title]))
            }
            guard currentProject != nil else { return done(.fail("no project is open")) }
            if tab == "Project" { rightTab = "Project" } else if openDocuments.contains(tab) || fixture.groups.contains(where: { $0.name == tab }) {
                rightTab = tab; if openDocuments.contains(tab) { selectedFile = tab }
            } else { return done(.fail("no tab '\(tab)'. Tabs: \((["Project"] + openDocuments).joined(separator: ", "))")) }
            done(.ok("Showing \(tab)."))
        case .viewTabMove:
            guard let to = inv[0] else { return done(.fail("usage: \(id.action.usage)")) }
            guard currentProject != nil, !altitude.isAllProjects else { return done(.fail("no project is open")) }
            let named = inv[1].map { n in currentProject.flatMap { p in tabSessions(inProject: p.name).first { $0.name == n }?.tabKey } ?? n }
            var pane: DuoPane = activePane == .right ? .right : .middle
            if let p = inv.flags["pane"] {
                guard let pp = DuoPane(rawValue: p), pp != .left else { return done(.fail("--pane is middle or right")) }
                pane = pp
            } else if let named, let p = paneOfMovableTab(named) { pane = p }
            let keys = movableTabKeys(in: pane)
            guard let key = named ?? currentTabKey(in: pane), keys.contains(key) else {
                return done(.fail("no tab '\(named ?? currentTabKey(in: pane) ?? "")' that moves in the \(pane.rawValue) pane. Tabs that move: \(keys.joined(separator: ", "))"))
            }
            let moved: Bool
            switch to {
            case "left": moved = moveTab(key, in: pane, by: -1)
            case "right": moved = moveTab(key, in: pane, by: 1)
            default:
                guard let n = Int(to), n >= 1, n <= keys.count else { return done(.fail("place is 1 to \(keys.count), left or right")) }
                moved = keys.firstIndex(of: key) == n - 1 || moveTab(key, in: pane, to: n - 1)
            }
            guard moved else { return done(.fail("'\(key)' is already the \(to == "left" ? "first" : "last") tab that moves in the \(pane.rawValue) pane.")) }
            let order = movableTabKeys(in: pane)
            done(.ok("Moved \(key) to place \((order.firstIndex(of: key) ?? 0) + 1) of \(order.count) in the \(pane.rawValue) pane.", ["pane": pane.rawValue, "tab": key, "order": order]))
        case .viewGroup:
            guard let g = inv[0] else { return done(.fail("usage: \(id.action.usage)")) }
            if inv[1] == nil, let b = BoardGroup(rawValue: g) {   // DL-347: the Board's grouping
                setBoardGroup(b)
                return done(.ok("The Board is grouped by \(b.rawValue)."))
            }
            // Anything else is a group to expand or collapse; without one of those, say what's valid.
            guard inv[1] == "expand" || inv[1] == "collapse" else {
                return done(.fail("'\(g)\(inv[1].map { " \($0)" } ?? "")': use `view group activity|folder|none` for the Board, or `view group <group|original id> expand|collapse`."))
            }
            if g == "earlier", inv[1] == "expand" || inv[1] == "collapse", homeView == .board, boardGroup == .activity {
                if inv[1] == "collapse" { expandedGroups.remove(Self.boardEarlierKey) } else { expandedGroups.insert(Self.boardEarlierKey) }
                return done(.ok("\(inv[1] == "collapse" ? "Collapsed" : "Expanded") the Board's Earlier."))
            }
            // Later and Earlier keep their fold per project (DL-217): the current project's, unless it's already there.
            let key = expandedGroups.first { $0.hasSuffix(g) } ?? (g == "later" || g == "earlier" ? currentProject.map { "\($0.name)/\(g)" } : nil)
                ?? findSession(g, in: nil).flatMap { s in s.sessionId.map { threadFoldKey(project: s.project, original: $0) } } ?? g   // a thread, by its original's id (DL-228)
            if inv[1] == "collapse" { expandedGroups.remove(key) } else { expandedGroups.insert(key) }
            done(.ok(inv[1] == "collapse" ? "Collapsed \(g)." : "Expanded \(g)."))
        case .viewSelect:
            viewSelect(inv, done)

        // MARK: Projects
        case .projects:
            let ps = fixture.projects
            let lines = ps.map { p in
                (p.isHome == true ? "★ " : "") + p.name
                    + (p.isMissing ? " (missing: \(p.missing ?? "folder not found"); was at \(p.path))" : p.isFolderOnly ? " (folder, no project file)" : "")
                    + (p.staleSessions.map { " (\($0) session(s) still filed under \(p.movedFrom ?? "its old place"): duo2 project reconnect \(p.name))" } ?? "")
                    + (isArchived(p.name) ? " [archived]" : "") + (p.goal.isEmpty ? "" : " — \(p.goal)")
                    + ([p.health, p.next].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ").nonEmptyOrNil.map { " (\($0))" } ?? "")
            }
            done(.ok(lines.joined(separator: "\n"), ps.map(projectJSON)))
        case .projectShow:
            guard let name = inv[0] ?? projectFor(cwd: req.cwd)?.name, let p = project(named: name) else { return done(noProject(inv[0] ?? "")) }
            let sessions = fixture.sessions(inProject: p.name)
            var j = projectJSON(p)
            j["sessions"] = sessions.map { sessionJSON($0) }
            let text = (projectPayload(p.name) ?? p.name) + "\(sessions.count) sessions: " + sessions.prefix(10).map(\.name).joined(separator: ", ")
            done(.ok(text, j))
        case .projectMake:
            // A folder in Home with no sessions yet (All projects' folders, DL-212): by name or path in Home.
            // Each starts a session that interviews the user and fills _PROJECT.md in, unless --no-interview (DL-223).
            let interview = !inv.has("no-interview")
            let made: (String) -> Reply = { name in
                guard let id = self.lastInterview else { return .ok("\(name) is now a project (_PROJECT.md written and opened). Undo: duo2 undo") }
                return .ok("\(name) is now a project (_PROJECT.md written and opened); Claude session \(id) is interviewing you to fill it in. Undo: duo2 undo",
                           ["project": name, "session": id])
            }
            if let name = inv[0], project(named: name) == nil, !inv.has("not-now"), let place = homePlace(named: name), place.folder != liveRoot?.standardizedFileURL {
                if let why = useFolderProblem(place.folder) ?? makeProject(folder: place.folder, interview: interview) { return done(.fail(why)) }
                return done(made(place.folder.lastPathComponent))
            }
            guard let name = inv[0], let p = project(named: name) else { return done(.fail("no folder '\(inv[0] ?? "")'")) }
            guard p.isFolderOnly else { return done(.fail("\(p.name) is already a project")) }
            if inv.has("not-now") {
                notNowProject(p.name)
                return done(.ok("\(p.name)'s Make a Project notice is hidden; its Project tab still offers it. Undo: duo2 undo"))
            }
            guard let folder = liveFolders[p.name] else { return done(.fail("no folder '\(p.name)'")) }
            if let why = makeProject(folder: folder, interview: interview) { return done(.fail(why)) }
            done(made(p.name))
        case .projectMerge:
            guard let s = inv[0], let target = inv.flags["into"] ?? inv[1], let src = project(named: s), let dst = project(named: target) else {
                return done(.fail("usage: \(id.action.usage)"))
            }
            let count = fixture.sessions(inProject: src.name).filter { $0.sessionId != nil }.count
            mergeProject(src.name, into: dst.name) { ok in
                done(ok ? .ok("Merged \(count) session(s) from \(src.name) into \(dst.name). Undo: duo2 undo") : .fail("Not merged: the user clicked Cancel in Duo, or there was nothing to move. Nothing changed and nothing is pending."))
            }

        // MARK: Sessions
        case .sessions:
            let project = inv.flags["project"].flatMap { project(named: $0)?.name }
            if inv.flags["project"] != nil, project == nil { return done(.fail("no project '\(inv.flags["project"]!)'")) }
            let list = (project.map { fixture.sessions(inProject: $0) } ?? fixture.sessions).filter { $0.sessionId != nil }
            let sections = sidebarSectionMap(projects: Set(list.map(\.project)))
            let lines = list.map { s in
                let mark = (directorSlotInfo(project: s.project)?.sessionId == s.tabKey ? " director" : "") + (sections["\(s.project)/\(s.tabKey)"] == "pinned" ? " pinned" : "")
                    + (forkFacts(s).map { " \($0.kind) of \($0.parent.prefix(8))" } ?? "")
                return "\(s.sessionId!.prefix(8))  \(stateWord(s.state).padding(toLength: 9, withPad: " ", startingAt: 0)) \(sessionKind(s).rawValue.padding(toLength: 9, withPad: " ", startingAt: 0)) \(s.project) / \(s.name)\(mark)"
            }
            done(.ok(lines.isEmpty ? "No sessions." : lines.joined(separator: "\n"), list.map { sessionJSON($0, sections: sections) }))
        case .sessionShow:
            guard let key = inv[0] ?? req.session, let s = findSession(key, in: nil), let sid = s.sessionId else { return done(.fail("no session '\(inv[0] ?? "")'")) }
            var j = sessionJSON(s)
            var text = sessionPayload(s.tabKey) ?? s.name
            if trustNotices[s.tabKey] != nil { text += "\nfork blocked: folder not trusted"; j["forkBlocked"] = "folder not trusted" }
            text += "\nRemote Control: " + (s.remoteControl.map { "on, as \"\($0)\"" } ?? "off")
            if let folder = liveFolders[s.project], let t = ClaudeStorage.transcript(sessionId: sid, cwd: folder.path) ?? (FileManager.default.fileExists(atPath: SessionArchive.copyURL(sid).path) ? SessionArchive.copyURL(sid) : nil) {
                let turns = SessionSource.read(t.path).turns
                let recent = turns.suffix(Int(inv.flags["turns"] ?? "3") ?? 3)
                j["turns"] = turns.count
                j["recent"] = recent.map { ["turn": $0.index, "text": String($0.text.prefix(1500))] }
                text += "\n\(turns.count) turns. Most recent:\n" + recent.map { "— turn \($0.index)\n\(String($0.text.prefix(1500)))" }.joined(separator: "\n")
            }
            done(.ok(text, j))
        case .sessionNew:
            if let raw = inv.flags["folder"] {
                // A plain folder (DL-262): same trust check as the row; a project's own folder is that project.
                if inv.flags["project"] != nil { return done(.fail("Pass --project or --folder, not both.")) }
                if raw.trimmingCharacters(in: .whitespaces).isEmpty { return done(.fail("--folder needs a path.")) }
                let url = URL(fileURLWithPath: (raw as NSString).expandingTildeInPath, relativeTo: req.cwd.map { URL(fileURLWithPath: $0) }).standardizedFileURL
                var isDir: ObjCBool = false
                guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { return done(.fail("no folder '\(raw)'")) }
                if let owner = fixture.projects.first(where: { !$0.isFolderOnly && liveFolders[$0.name]?.realPath == url.realPath }) {
                    startSession(in: StartPlace(kind: owner.isHome == true ? .home : .project, label: owner.name, folder: url, project: owner.name))
                    return done(.ok("Started a session in \(owner.name).", ["project": owner.name]))
                }
                guard let sid = startFolderSession(url) else { return done(.fail("couldn't start a session in \(Self.tilde(url.path))")) }
                return done(.ok("Starting session \(sid) in \(Self.tilde(url.path)); macOS may ask once for access to the folder.", ["id": sid, "folder": url.path]))
            }
            if inv.flags["project"] == nil, projectFor(cwd: req.cwd) == nil, currentProject == nil, altitude.isAllProjects {
                // At All projects with nothing to go on: the New session row's default (DL-262).
                guard let d = startDefault else { return done(.fail("Choose where it starts: --project <name> or --folder <path>")) }
                if d.kind == .folder { guard let sid = startFolderSession(d.folder) else { return done(.fail("couldn't start a session in \(d.label)")) }
                    return done(.ok("Starting session \(sid) in \(d.label).", ["id": sid, "folder": d.folder.path])) }
            }
            let name = inv.flags["project"] ?? projectFor(cwd: req.cwd)?.name ?? currentProject?.name ?? fixture.home?.name
            guard let name, let p = project(named: name) else { return done(name.map { noProject($0) } ?? .fail("no project ''")) }
            // Remote Control (DL-128): only for a claude that takes the flag; otherwise it starts without.
            let sid = UUID().uuidString.lowercased()
            var remote: String?, off: String?
            if let asked = inv.flags["remote-control"] {
                if let claude = ClaudeLocator.resolve(), RemoteControl.supported(claude) {
                    remote = asked.isEmpty ? RemoteControl.defaultName(project: p.name, sessionID: sid) : asked
                } else {
                    let v = ClaudeLocator.resolve().flatMap(ClaudeVersion.known).map { "Claude Code \($0)" } ?? "This Claude Code"
                    off = "\(v) doesn't take --remote-control, so the session started without Remote Control."
                }
            }
            let given = inv.flags["name"].flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
            guard newSession(in: p.name, prompt: inv.flags["prompt"], id: sid, remoteControl: remote, name: given) != nil else { return done(.fail("couldn't start a session in \(p.name)")) }
            if p.isHome == true, altitude.isAllProjects { homeTab = sid } else if currentProject?.name == p.name { consoleTab = sid }
            var j: [String: Any] = ["id": sid, "project": p.name]
            var text = "Started session \(sid) in \(p.name)."
            if let remote { j["remoteControl"] = remote; text += " Remote Control is on as \"\(remote)\"." }
            if let off { j["remoteControlUnavailable"] = off; text += " " + off }
            done(.ok(text, j))
        case .sessionOpen:
            guard let k = inv[0], let s = findSession(k, in: nil) else { return done(.fail("no session '\(inv[0] ?? "")'")) }
            open(project: s.project).openConsoleTab(s.tabKey)   // a Home session opens Home's page, as any project's session (DL-336)
            done(.ok("Showing \(s.name)."))
        case .sessionClose:
            guard let k = inv[0] ?? visibleSessionId, let s = findSession(k, in: nil) ?? session(tabKey: k) else { return done(.fail("no session to close")) }
            if parkedTabs.contains(s.tabKey), terminals.existing(s.tabKey) == nil {
                closeSession(s.tabKey)
                return done(.ok("Closed \(s.name)'s tab; it hadn't resumed since launch. It stays listed and resumable."))
            }
            guard terminals.existing(s.tabKey) != nil else {
                // Duo's own child with no terminal (C-30): end it.
                if let id = s.sessionId, let pid = orphanPid(id) {
                    endOrphan(pid)
                    refreshLive()
                    return done(.ok("Ended \(s.name), which Duo was running without a tab. It stays listed and resumable."))
                }
                return done(.fail("\(s.name) isn't running in Duo"))
            }
            // A working session isn't closed by surprise: the UI asks, duo2 needs --force (Q-71).
            if !inv.has("force"), busy(s.tabKey) != nil {
                return done(.fail("Claude is still working in \(s.name). Pass --force to close it anyway."))
            }
            closeSession(s.tabKey)
            done(.ok("Closed \(s.name). It stays listed and resumable."))
        case .sessionPark:
            if inv.has("background") {
                let r = parkBackground(notify: false)
                var j: [String: Any] = ["parked": r.parked.map { $0.sessionId ?? $0.tabKey }]
                j["kept"] = r.kept.map { ["id": $0.session.sessionId ?? $0.session.tabKey, "title": $0.session.name, "why": $0.block.why] }
                return done(.ok(r.text, j))
            }
            if inv.positional.count > 1 {
                let (found, missing) = sessionsNamed(inv.positional)
                guard !found.isEmpty else { return done(.fail(Self.noSessions(missing))) }
                let refused = parkSessions(found.map(\.tabKey))
                let parked = found.count - refused.count
                var msg = "Parked \(parked) of \(found.count) sessions\(parked > 0 ? ": " + found.filter { s in !refused.contains { $0.hasPrefix(ParkCheck.quoted(s.name)) } }.map(\.name).joined(separator: ", ") : "")."
                if !refused.isEmpty { msg += " Not parked: " + refused.joined(separator: "; ") + "." }
                if !missing.isEmpty { msg += " " + Self.noSessions(missing) }
                return done(parked > 0 ? .ok(msg, ["parked": found.map { $0.sessionId ?? $0.tabKey }]) : .fail(msg))
            }
            guard let k = inv[0], let s = findSession(k, in: nil) ?? session(tabKey: k) else {
                return done(.fail(inv[0].map { "no session '\($0)'" } ?? "usage: \(id.action.usage)"))
            }
            if let why = park(s.tabKey) {
                let shown = why == .onScreen ? "\(s.name) is on screen and is the only tab in its pane, so there is no other tab to show instead." : "\(s.name) \(why.why), so it isn't parked."
                return done(.fail(shown))
            }
            done(.ok("Parked \(s.name). Its tab stays; it picks up where it left off when shown (duo2 session open \(s.sessionId ?? s.tabKey)).", ["parked": s.sessionId ?? s.tabKey]))
        case .sessionKeepRunning:
            guard let k = inv[0], let s = findSession(k, in: nil) ?? session(tabKey: k), !isShell(s.tabKey) else {
                return done(.fail(inv[0].map { "no session '\($0)'" } ?? "usage: \(id.action.usage)"))
            }
            switch inv[1]?.lowercased() {
            case nil:
                let on = isKeepRunning(s.tabKey)
                done(.ok("\(s.name) \(on ? "is set to Keep Running: never parked, and started at launch." : "is not set to Keep Running."))", ["keepRunning": on]))
            case "on"?, "off"?:
                let on = inv[1]?.lowercased() == "on"
                let waking = on && parkedTabs.contains(s.tabKey) && terminals.existing(s.tabKey) == nil
                setKeepRunning(s.tabKey, on)
                done(.ok(on ? "\(s.name) keeps running: never parked, and started at launch\(waking ? " (resuming it now)" : "")."
                         : "\(s.name) can be parked again.", ["keepRunning": on]))
            default:
                done(.fail("usage: \(id.action.usage)"))
            }
        case .projectArchive, .projectUnarchive:
            guard let name = inv[0], let p = project(named: name) else { return done(inv[0].map { noProject($0) } ?? .fail("usage: \(id.action.usage)")) }
            let on = id == .projectArchive
            guard isArchived(p.name) != on else { return done(.ok("\(p.name) is already \(on ? "archived" : "in its column").")) }
            setArchived(p.name, on)
            done(.ok(on ? "Archived \(p.name): it's in the Archived rollup under the map. Undo: duo2 undo" : "\(p.name) is back in its column."))
        case .projectPin:
            guard let name = inv[0], let p = project(named: name) else { return done(inv[0].map { noProject($0) } ?? .fail("usage: \(id.action.usage)")) }
            let current = isPinned(p)
            let on: Bool
            switch inv[1] {
            case "on": on = true
            case "off": on = false
            case nil: on = !current
            default: return done(.fail("usage: \(id.action.usage)"))
            }
            guard current != on else { return done(.ok("\(p.name) is already \(on ? "pinned" : "unpinned").")) }
            setPinned(p.name, on)
            done(.ok(on ? "Pinned \(p.name): it's in the Board's first row. Undo: duo2 undo" : "Unpinned \(p.name). Undo: duo2 undo", ["pinned": on]))
        case .browserTabs, .browserRead, .browserClick, .browserFill, .browserWait, .browserScreenshot, .browserGo, .browserBack, .browserForward, .browserClose,
             .browserZoom, .browserPrint, .browserUpload, .browserDownloads, .browserScroll:
            browserVerb(id, inv, cwd: req.cwd, done)
        case .browserOpen:
            let u = inv[0].flatMap { AllowedSites.url(from: $0) }
            if inv[0] != nil, u == nil { return done(.fail("'\(inv[0]!)' isn't an address")) }
            guard let id = newBrowserTab(u), let tab = webTabs[id] else { return done(.fail("open a project first: browser tabs sit in its right pane")) }
            done(.ok(tab.blocked != nil ? "\(u!.host ?? "") isn't on the allow list: the tab offers Allow or Open in Browser (duo2 browser allow \(u!.host ?? ""))."
                     : u.map { "Opened \($0.absoluteString) in a browser tab." } ?? "Opened a new browser tab.", ["tab": id]))
        case .browserAllow:
            guard let h = inv[0] else { return done(.fail("usage: \(id.action.usage)")) }
            let host = URL(string: h)?.host ?? h
            func add() { done(.ok(AllowedSites.add(host) ? "\(host) is allowed: its pages open in Duo." : "\(host) was already allowed.")) }
            // A session can't widen the list unasked (DL-178): the user answers on a Duo sheet.
            if Env.autoconfirm || AllowedSites.load().contains(host) { return add() }
            SheetCenter.shared.ask(from: self, DuoQuestion(
                title: "Allow \(host) in Duo’s browser?",
                paragraphs: ["A Claude session asked to let pages from `\(host)` and its subdomains open in Duo’s browser tabs. They stay signed in there, and their pages can be sent to Claude."],
                note: "The list is a plain file you can edit: \(Self.short(AllowedSites.file.path)).",
                choices: [.init(label: "Don’t Allow", isCancel: true) { done(.fail("\(host) was not allowed: the user declined.")) },
                          .init(label: "Allow", isDefault: true) { add() }]))
        case .browserSites:
            let list = AllowedSites.load()
            done(.ok((list.isEmpty ? "No sites allowed yet (localhost always is)." : list.joined(separator: "\n")) + "\nThe list: \(AllowedSites.file.path)", ["sites": list]))
        case .update:
            checkForUpdates(userInitiated: true, open: inv.has("open")) { done(.ok($0, $1)) }
        case .repoStatus, .repoCheck, .repoLatest, .repoUpdate, .repoPutBack, .repoPush, .repoPR, .repoDraft, .repoMoveToBranch, .repoSignin, .repoOpen:
            repoVerb(id, inv, req, done)
        case .tasks, .taskMake, .taskAdd, .taskNew, .taskSession, .taskStatus,
             .taskRename, .taskArchive, .taskUnarchive, .taskDelete, .taskMove, .taskLink, .taskReveal:
            taskVerb(id, inv, req, done)
        case .issueShow, .issueOpen, .issueClose, .issueReopen, .issueNew, .taskIssue:
            issueVerb(id, inv, req, done)
        case .taskBoard, .taskColumn, .taskReference, .taskBase:
            boardVerb(id, inv, req, done)
        case .directorStatus, .directorStart, .directorSend, .directorCheck, .directorRetire, .directorGuide, .directorWatch:
            directorVerb(id, inv, req, done)
        case .sessionTask:
            sessionTaskVerb(inv, req, done)
        case .sessionLink:
            guard let k = inv[0], let s = findSession(k, in: nil), let link = sessionLink(s.tabKey) else { return done(.fail(inv[0].map { "no session '\($0)'" } ?? "usage: \(id.action.usage)")) }
            done(.ok(link, ["link": link, "url": Self.sessionURL(s.sessionId ?? "")]))
        case .homeSet:
            guard let path = inv[0] else { return done(.fail("usage: \(id.action.usage)")) }
            let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath, relativeTo: req.cwd.map { URL(fileURLWithPath: $0) })
            if let why = setHome(url) { return done(.fail(why)) }
            done(.ok("Home is \(Self.short(url.standardizedFileURL.path)). Projects in it show on the map by the folder they sit in; everything else is still listed. Undo: duo2 undo"))
        case .projectMoveIntoHome:
            guard let name = inv[0], project(named: name) != nil else { return done(inv[0].map { noProject($0, what: "project or folder") } ?? .fail("usage: \(id.action.usage)")) }
            let into = inv.flags["into"]
            guard let place = homePlace(named: into) else {
                return done(.fail(liveRoot == nil ? "There's no Home folder yet: duo2 home set <folder>" : "Home has no topic folder '\(into ?? "")'. Choose from: \(homePlaces().map(\.label).joined(separator: ", "))"))
            }
            moveIntoHome(name, into: place) { r in
                switch r { case .success(let m): done(.ok(m)); case .failure(let e): done(.fail("\(e)")) }
            }
        case .settings:
            let st = DuoState.load()
            func show() -> String {
                let c = ClaudeLocator.resolve()
                return ["claude-path: \(st.claudePath ?? "auto") (runs \(c ?? "nothing found"))",
                        "notify: \(DuoState.load().notifyNeedsYou ? "on" : "off")",
                        "dock-badge: \(DuoState.load().dockBadge ? "on" : "off") (showing \(NSApp.dockTile.badgeLabel ?? "nothing"))",
                        "appearance: \(AppearanceSetting.current.rawValue)",
                        "model: \(ModelSetting.saved ?? "default") (sessions Duo starts or resumes use \(ModelSetting.saved.map { "ANTHROPIC_MODEL=\($0)" } ?? "Claude's own default"))",
                        "explanations dismissed: \(DuoState.load().dismissedExplainers.isEmpty ? "none" : DuoState.load().dismissedExplainers.joined(separator: ", "))",
                        "home: \(liveRoot.map { Self.short($0.path) } ?? "none")"].joined(separator: "\n")
            }
            // What macOS allows decides whether the badge is drawn at all (DL-138).
            func reply() { Task { @MainActor in done(.ok(([show()] + [await Notifier.shared.permission()].compactMap { $0 }).joined(separator: "\n"))) } }
            guard let key = inv[0] else { return reply() }
            if key == "macos" { openNotificationSettings(); return done(.ok("Opened System Settings › Notifications › Duo.")) }
            guard let value = inv[1] else { return done(.fail("usage: \(id.action.usage)")) }
            switch key {
            case "claude-path":
                if value == "auto" { setClaudePath(nil) }
                else {
                    let path = (value as NSString).expandingTildeInPath
                    guard FileManager.default.isExecutableFile(atPath: path) else { return done(.fail("\(value) isn't a program Duo can run")) }
                    setClaudePath(path)
                }
            case "notify", "dock-badge":
                guard value == "on" || value == "off" else { return done(.fail("usage: \(id.action.usage)")) }
                DuoState.update { if key == "notify" { $0.notifyNeedsYou = value == "on" } else { $0.dockBadge = value == "on" } }
                updateDockBadge()
                SettingsInfo.shared.revision += 1
            case "appearance":
                guard let a = AppearanceSetting(rawValue: value) else { return done(.fail("usage: \(id.action.usage)")) }
                do { try AppearanceSetting.set(a) } catch { return done(.fail((error as? DuoState.WriteError)?.reason ?? error.localizedDescription)) }
                SettingsInfo.shared.revision += 1
            case "model":
                guard value == "default" || ModelSetting.aliases.contains(value) else { return done(.fail("usage: \(id.action.usage)")) }
                DuoState.update { $0.sessionModel = value == "default" ? nil : value }
                SettingsInfo.shared.revision += 1
            case "explainers":
                guard value == "reset" else { return done(.fail("usage: \(id.action.usage)")) }
                explainer.resetDismissed()
            default: return done(.fail("no setting '\(key)'. Settings: claude-path, notify, dock-badge, appearance, model, explainers"))
            }
            reply()
        case .projectReconnect:
            guard let name = inv[0], let p = project(named: name) else { return done(inv[0].map { noProject($0, what: "project or folder") } ?? .fail("usage: \(id.action.usage)")) }
            let to = inv.flags["to"].map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
            let from = p.isMissing ? p.path : p.movedFrom
            let target = to ?? (p.isMissing ? p.movedTo.map { URL(fileURLWithPath: $0) } : liveFolders[p.name])
            guard let from, let target else {
                return done(.fail(p.isMissing ? "Duo hasn't found where \(p.name) went; pass --to <folder>" : "\(p.name)'s sessions are all where it is"))
            }
            reconnect(from: from, to: target, name: p.name) { r in
                switch r { case .success(let m): done(.ok(m)); case .failure(let e): done(.fail("\(e)")) }
            }
        case .projectForget:
            guard let name = inv[0], let p = project(named: name) else { return done(.fail("usage: \(id.action.usage)")) }
            guard p.isMissing else { return done(.fail("\(p.name)'s folder is there; only a missing folder can be removed from Duo")) }
            forgetFolder(p.name)
            done(.ok("Removed \(p.name) from Duo; its sessions stay in Claude's storage and search. Undo: duo2 undo"))
        case .projectNew where inv.flags["from-github"] != nil:
            projectFromGitHub(inv, done)
        case .projectNew:
            let into = inv.flags["into"]
            guard let place = homePlace(named: into) else {
                return done(.fail(liveRoot == nil ? "There's no Home folder yet: duo2 home set <folder>" : "Home has no folder '\(into ?? "")'. Choose from: \(homePlaces().map(\.label).joined(separator: ", ")), or a path inside Home"))
            }
            if inv.has("use-folder") {
                // DL-211: the --into folder itself becomes the project; <name> titles it.
                guard into != nil else { return done(.fail("--use-folder needs --into <folder in Home>")) }
                if let why = useFolderProblem(place.folder) ?? makeProject(folder: place.folder, title: inv[0] ?? "", goal: inv.flags["goal"] ?? "", interview: inv.has("session")) {
                    return done(.fail(why))
                }
                return done(.ok("Made \(Self.short(place.folder.path)) a project\(inv.has("session") ? ", with a Claude session in it interviewing you to fill in _PROJECT.md" : ""). Undo: duo2 undo"))
            }
            guard let name = inv[0] else { return done(.fail("usage: \(id.action.usage)")) }
            if let why = createProject(named: name, goal: inv.flags["goal"] ?? "", in: place.folder, moving: [], startSession: inv.has("session")) { return done(.fail(why)) }
            done(.ok("Made the project \(name) at \(Self.short(place.folder.appending(path: name).path))\(inv.has("session") ? ", with a Claude session in it interviewing you to fill in _PROJECT.md" : ""). Undo: duo2 undo"))
        case .docRevert:
            guard editor.url != nil else { return done(.fail("no document is open in Duo")) }
            let finish: @MainActor (Int) -> Void = { n in done(n > 0 ? .ok("Reverted \(n) of Claude's change(s).") : .fail("no change of Claude's there to revert")) }
            if inv.has("all") { editor.revertAll(finish) }
            else if let line = inv.flags["line"].flatMap(Int.init) {
                editor.run("return duo.revertAtLine(n)", ["n": line]) { v in finish((v as? Int) ?? 0) }
            } else { editor.revertAtCaret(finish) }
        case .migrations, .migratePlan, .migrateApply, .migrateUndo:
            migrateVerb(id, inv, done)
        case .inventory:
            // Reads every transcript's head: off the main thread, so Duo keeps answering.
            Task.detached(priority: .userInitiated) {
                let r = Inventory.build()
                await MainActor.run { self.inventoryReply(r, done) }
            }
        case .evidence:
            guard let name = inv[0], let folder = liveFolders[name] ?? (FileManager.default.fileExists(atPath: (name as NSString).expandingTildeInPath) ? URL(fileURLWithPath: (name as NSString).expandingTildeInPath) : nil) else {
                return done(.fail("usage: \(id.action.usage)"))
            }
            let cwd = folder.realPath
            let ids = Set(fixture.sessions.filter { $0.project == name }.compactMap(\.sessionId))
            let titles = Dictionary(fixture.sessions.compactMap { s in s.sessionId.map { ($0, s.name) } }, uniquingKeysWith: { a, _ in a })
            Task.detached(priority: .userInitiated) {
                let transcripts = ClaudeStorage.history().filter { ids.contains($0.id) || $0.cwd == cwd }
                let evidence = transcripts.map { Inventory.evidence($0.transcript, cwd: $0.cwd) }
                await MainActor.run { self.evidenceReply(name, evidence, titles, done) }
            }
        case .sessionArchive where inv.positional.count > 1, .sessionUnarchive where inv.positional.count > 1:
            let on = id == .sessionArchive
            let (found, missing) = sessionsNamed(inv.positional)
            guard !found.isEmpty else { return done(.fail(Self.noSessions(missing))) }
            let refused = archiveSessions(found.map(\.tabKey), on)
            let n = found.count - refused.count
            var msg = n > 0 ? (on ? "Archived \(n) of \(found.count) sessions: they're in their projects' Archived folds, still searchable. Undo: duo2 undo"
                                  : "\(n) of \(found.count) sessions are back in their projects' lists. Undo: duo2 undo") : (on ? "Nothing archived." : "Nothing unarchived.")
            if !refused.isEmpty { msg += " Not " + (on ? "archived" : "unarchived") + ": " + refused.joined(separator: "; ") + "." }
            if !missing.isEmpty { msg += " " + Self.noSessions(missing) }
            done(n > 0 ? .ok(msg) : .fail(msg))
        case .sessionArchive, .sessionUnarchive:
            guard let k = inv[0], let s = findSession(k, in: nil) else { return done(.fail(inv[0].map { "no session '\($0)'" } ?? "usage: \(id.action.usage)")) }
            let on = id == .sessionArchive
            if let why = setSessionArchived(s.tabKey, on) { return done(.fail(why)) }
            done(.ok(on ? "Archived \(s.name): it's in \(s.project)'s Archived fold, still searchable. Undo: duo2 undo" : "\(s.name) is back in \(s.project)'s list."))
        case .sessionDelete where inv.positional.count > 1:
            let (found, missing) = sessionsNamed(inv.positional)
            guard !found.isEmpty else { return done(.fail(Self.noSessions(missing))) }
            deleteSessions(found.map(\.tabKey)) { r in
                let note = missing.isEmpty ? "" : " " + Self.noSessions(missing)
                switch r { case .success(let m): done(.ok(m + note)); case .failure(let e): done(.fail("\(e)" + note)) }
            }
        case .sessionDelete:
            guard let k = inv[0], let s = findSession(k, in: nil) else { return done(.fail(inv[0].map { "no session '\($0)'" } ?? "usage: \(id.action.usage)")) }
            deleteSession(s.tabKey) { r in
                switch r { case .success(let m): done(.ok(m)); case .failure(let e): done(.fail("\(e)")) }
            }
        case .idle:
            let b = idleGroups()
            let text = b.isEmpty ? "Nothing idle." : b.map { bucket in
                "\(bucket.label) · \(bucket.rows.count)\n" + bucket.rows.map { r in
                    "  \(r.id.prefix(8))  \(r.name)  \(r.unfiled ? "Unfiled" : r.project ?? "")  \(r.openIn.map { "open in \($0)" } ?? r.age)"
                }.joined(separator: "\n")
            }.joined(separator: "\n")
            done(.ok(text, b.map { ["label": $0.label, "sessions": $0.rows.map { ["id": $0.id, "title": $0.name, "project": $0.project ?? "", "age": $0.age] }] as [String: Any] }))
        case .sessionTurns, .sessionCopyTurn, .sessionRewind:
            chatTurnVerb(id, inv, done)
        case .sessionFork:
            guard let k = inv[0], let s = findSession(k, in: nil), let sid = s.sessionId else { return done(.fail("usage: \(id.action.usage)")) }
            if let at = inv.flags["at"] {
                guard let chat = chat(for: s.tabKey) else { return done(.fail("\(s.name) has no chat yet: open it in Duo first")) }
                guard let turn = chat.turnID(for: at) else { return done(.fail("no turn '\(at)' in \(s.name): `duo2 session turns \(k)` lists them")) }
                guard chat.forkPlan(turn) != nil else { return done(.fail("that turn can't be forked from yet: the transcript doesn't have the next message's id")) }
                guard chat.screen.kind != .busy else { return done(.fail("Claude is working in \(s.name); fork from a turn when it finishes")) }
                guard forkFromTurn(sessionKey: s.tabKey, turnId: turn) else { return done(.fail("couldn't fork \(s.name) there")) }
                return done(.ok("Forked \(s.name) in \(s.project) at turn \(at); the copy rewinds to that point once Claude Code is up in it (the tab shows the terminal if it can't)."))
            }
            open(project: s.project).resumeAsFork(sid, in: s.project)
            done(.ok("Forked \(s.name) in \(s.project) as a new session with the same history."))
        case .sessionTrustFolder:
            guard let k = inv[0], let s = findSession(k, in: nil) else { return done(.fail("usage: \(id.action.usage)")) }
            // Claude Code's own question at the session's start (F-444): the same kind of sheet, answered on its screen.
            if let c = chats.existing(s.tabKey), let t = terminals.existing(s.tabKey), c.reread().kind == .trust, ChatScreenReader.wellFormed(c.screen) {
                guard askTrustAtStart(c, folder: t.cwd, path: c.screen.title ?? "", source: "duo2", done: { answer in
                    if answer.hasPrefix("trusted ") { done(.ok(answer)) }
                    else if answer.hasPrefix("not trusted ") { done(.fail("not trusted: the user clicked Don’t Trust in Duo, so Claude Code exits. Nothing changed.")) }
                    else { done(.fail(answer)) }
                }) else { return done(.fail("Claude Code is asking about a folder that isn’t \(s.name)’s; answer it in the terminal.")) }
                return
            }
            guard let n = trustNotices[s.tabKey], n.canAsk else {
                return done(.fail("\(s.name) has no blocked /fork waiting on a trust question Duo can offer."))
            }
            // Always asks: the sheet, in Duo, and this waits for the user's answer (DL-229).
            askToTrust(s.tabKey, source: "duo2") { answer in
                if answer.hasPrefix("trusted ") { done(.ok(answer)) }
                else if answer == "cancelled" { done(.fail("cancelled: the user clicked Cancel in Duo. Nothing changed.")) }
                else { done(.fail(answer)) }
            }
        case .sessionForkAgain:
            guard let k = inv[0], let s = findSession(k, in: nil), trustNotices[s.tabKey]?.forkLine != nil else { return done(.fail("no blocked /fork to run again in that session")) }
            guard canForkAgain(s.tabKey) else { return done(.fail("Claude isn't at an empty prompt in \(s.name): finish what's typed first.")) }
            forkAgain(s.tabKey)
            done(.ok("Typed the /fork line again in \(s.name)."))
        case .shellNew:
            newShell(); done(.ok("Opened a shell in \(currentProject?.name ?? fixture.home?.name ?? "the console")."))
        case .groups, .groupNew, .groupAdd, .groupRemove, .groupRename, .groupDelete:
            groupVerb(id, inv, req, done)
        case .sessionMove where inv.has("new"):
            let (ids, target) = moveTargets(inv)
            let (found, missing) = sessionsNamed(ids)
            guard let name = target, let s = found.first else { return done(.fail(found.isEmpty && !missing.isEmpty ? Self.noSessions(missing) : "usage: \(id.action.usage)")) }
            let sids = found.compactMap(\.sessionId)
            if let why = newProjectProblem(name) { return done(.fail(why)) }
            let what = found.count == 1 ? "“\(s.name)”" : "\(found.count) sessions"
            confirm(title: "Move \(what) to a new project “\(name)”?",
                    detail: "Duo makes \(name)'s folder in Home with a starter _PROJECT.md. Files stay where they are; the session moves to the new folder the next time you resume it. You can undo this.",
                    button: "Create and Move") { [weak self] ok in
                guard let self else { return }
                guard ok else { return done(.fail("Not moved: the user clicked Cancel in Duo. Nothing changed and nothing is pending.")) }
                if let why = self.createProject(named: name, moving: sids) { return done(.fail(why)) }
                let note = missing.isEmpty ? "" : " " + Self.noSessions(missing)
                done(.ok("Made the project \(name) in Home and filed \(found.count == 1 ? s.name : "\(found.count) sessions") in it; \(found.count == 1 ? "it moves" : "they move") there on their next resume. Undo: duo2 undo" + note))
            }
        case .sessionMove:
            let (ids, target) = moveTargets(inv)
            let (found, missing) = sessionsNamed(ids)
            guard let to = target, let s = found.first, let dst = project(named: to) else {
                return done(.fail(found.isEmpty && !missing.isEmpty ? Self.noSessions(missing) : "usage: \(id.action.usage)"))
            }
            let note = missing.isEmpty ? "" : " " + Self.noSessions(missing)
            moveSessions(found.compactMap(\.sessionId), to: dst.name) { ok in
                done(ok ? .ok((found.count == 1 ? "Filed \(s.name) in \(dst.name); it moves there on its next resume." : "Filed \(found.count) sessions in \(dst.name); they move there on their next resume.") + " Undo: duo2 undo" + note) : .fail("Not moved: the user clicked Cancel in Duo. Nothing changed and nothing is pending."))
            }
        case .sessionNote, .sessionNext:
            guard let sid = req.session else { return done(.fail("not run from a Claude session (no session id)")) }
            let text = inv.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return done(.fail("usage: \(id.action.usage)")) }
            done(setNarration(sid, kind: id == .sessionNote ? "note" : "next", text: text) ? .ok("Noted.") : .fail("Duo doesn't know session \(sid.prefix(8)) yet"))
        case .sessionChat:
            chatVerb(inv, req, done)
        case .sessionCarryOn:
            guard let old = inv[0] else { return done(.fail("usage: \(id.action.usage)")) }
            guard let new = carryOn(findSession(old, in: nil)?.sessionId ?? old) else { return done(.fail("no archived copy of session \(old)")) }
            done(.ok("Started session \(new.prefix(8)), carrying on from \(old.prefix(8)).", ["id": new]))

        // MARK: Templates (DL-146)
        case .templateShow, .templateEdit, .templateCopy, .templateReset, .templatePreview:
            templateVerb(id, inv, done)

        // MARK: Files
        case .filesBrowse:
            guard let p = inv.flags["project"].flatMap({ project(named: $0) }) ?? currentProject, p.name == currentProject?.name else {
                return done(.fail("browsing is for the project on screen: open it, or pass its --project"))
            }
            switch inv[0] {
            case nil: break
            case "up": if !browseUp() { return done(.fail("can't go higher")) }
            case "back": browseBack()
            case let f?:
                guard browse(to: URL(fileURLWithPath: (f as NSString).expandingTildeInPath)) else { return done(.fail("no folder '\(f)'")) }
            }
            let showing = browsingFolder ?? liveFolders[p.name]
            done(.ok("The Files block shows \(showing?.path ?? "the project") (" + (browsingFolder == nil ? "the project's folder" : "above it, read-only") + ").",
                     ["path": showing?.path ?? "", "browsing": browsingFolder != nil] as [String: Any]))
        case .files, .fileNew, .fileNewFolder, .fileTemplate, .fileTemplates, .fileRename, .fileDuplicate, .fileMove, .fileTrash,
             .fileReveal, .fileOpenWith, .filePath, .fileConvert:
            fileVerb(id, inv, req, done)

        // MARK: Documents
        case .docOpen:
            guard let f = inv[0] else { return done(.fail("usage: \(id.action.usage)")) }
            guard let (p, rel) = locate(f, inv, req) else {
                // A file outside every project opens as a tab in the project asked for, or on screen (DL-106).
                let url = URL(fileURLWithPath: (f as NSString).expandingTildeInPath, relativeTo: req.cwd.map { URL(fileURLWithPath: $0, isDirectory: true) }).absoluteURL
                guard let target = inv.flags["project"] ?? currentProject?.name, FileManager.default.fileExists(atPath: url.path) else {
                    return done(.fail("'\(f)' isn't a file in a project Duo knows; to open a file from elsewhere, open a project or pass --project"))
                }
                if currentProject?.name != target { open(project: target) }
                guard openFile(at: url) != nil else { return done(.fail("'\(f)' is a folder, not a file")) }
                return done(.ok("Opened \(url.path) in \(target)."))
            }
            if currentProject?.name != p { open(project: p) }
            openDocument(rel)
            done(.ok("Opened \(rel) in \(p)."))
        case .docClose:
            // An outside file's tab is named by its path (DL-106).
            let outsideTab = inv[0].flatMap { f -> String? in
                let t = Self.outsideFilePrefix + URL(fileURLWithPath: (f as NSString).expandingTildeInPath).standardizedFileURL.path
                return openDocuments.contains(t) ? t : nil
            }
            if inv.has("others") {
                guard let keep = outsideTab ?? inv[0].flatMap({ relativePath($0, project: currentProject?.name, cwd: req.cwd) }) ?? rightTab else { return done(.fail("no document showing")) }
                closeOtherDocuments(than: keep); return done(.ok("Closed every tab but \(keep)."))
            }
            guard let path = outsideTab ?? inv[0].flatMap({ relativePath($0, project: currentProject?.name, cwd: req.cwd) }) ?? rightTab, openDocuments.contains(path) else {
                return done(.fail("that document isn't open"))
            }
            closeDocument(path); done(.ok("Closed \(path)."))
        case .docTabs:
            let tabs = ["Project"] + openDocuments
            done(.ok(tabs.map { ($0 == (rightTab ?? "Project") ? "▸ " : "  ") + $0 }.joined(separator: "\n"), ["tabs": tabs, "showing": rightTab ?? "Project"]))
        case .docStatus:
            guard let path = inv[0] else { return done(.fail("usage: \(id.action.usage)")) }
            // A project path first (as Claude names files), then the caller's folder.
            let url = locate(path, inv, req).flatMap { l in liveFolders[l.project]?.appending(path: l.rel) }
                ?? URL(fileURLWithPath: (path as NSString).expandingTildeInPath, relativeTo: req.cwd.map { URL(fileURLWithPath: $0, isDirectory: true) }).absoluteURL
            done(.ok(editorIfLoaded?.status(of: url) ?? "not open in Duo"))
        case .docRead:
            if let f = inv[0], let (p, rel) = locate(f, inv, req), let folder = liveFolders[p] {
                let url = folder.appending(path: rel)
                if editorIfLoaded?.url?.standardizedFileURL == url.standardizedFileURL {
                    editor.run("return duo.text()") { v in done(.ok(v as? String ?? "")) }
                } else {
                    // A PDF (DL-334): its text by page, then the pages to look at as images.
                    if url.pathExtension.lowercased() == "pdf" {
                        do { let r = try PdfRead.read(url); return done(.ok(r.text, ["pages": r.pages, "look": r.look.map { ["page": $0.page, "reason": $0.reason] as [String: Any] }])) }
                        catch { return done(.fail("\(error)")) }
                    }
                    // A deck or any other file that isn't text: say so, never its bytes (C-26).
                    if FileKind.isBinary(url) {
                        return done(.fail("\(rel) isn't text" + (Self.isDeck(rel) ? ": `duo2 slide shapes \(SendFormat.quoted(rel))` reads its slides" : "")))
                    }
                    guard let data = FileManager.default.contents(atPath: url.path) else { return done(.fail("can't read \(rel)")) }
                    done(.ok(String(decoding: data, as: UTF8.self)))
                }
            } else if inv[0] == nil, let e = editorIfLoaded, e.url != nil {
                e.run("return duo.text()") { v in done(.ok(v as? String ?? "")) }
            } else { done(.fail(inv[0] == nil ? "no document is open in the editor" : "'\(inv[0]!)' isn't a file in a project Duo knows")) }
        case .docSelection:
            if let p = pdfSelectionPayload(), webFocus == .pdf { return done(.ok(p)) }
            documentSelectionPayload { p in done(p.map { .ok($0) } ?? .fail("nothing is selected in the editor")) }
        case .docSelect:
            guard let a = inv[0].flatMap(Int.init), editorIfLoaded?.url != nil else { return done(.fail("usage: \(id.action.usage) (with a document showing)")) }
            editor.run("return duo.selectLines(a, b)", ["a": a, "b": inv[1].flatMap(Int.init) ?? a]) { _ in done(.ok("Selected.")) }
        case .docSave:
            if let e = shownPageEdit { return savePageEdit(e, stay: true) { ok in done(ok ? .ok("Saved.") : .fail("couldn't save: the page is in conflict")) } }
            guard editorIfLoaded?.url != nil else { return done(.fail("no document is open")) }
            editor.saveNow(explicit: true); done(.ok("Saved."))
        case .docFormat:
            guard let f = inv[0], DuoCommand.allCases.contains(where: { $0.formatName == f }), editorIfLoaded?.url != nil else { return done(.fail("usage: \(id.action.usage)")) }
            editor.run("duo.exec(f); return 1", ["f": f]) { _ in done(.ok("Done.")) }
        case .docTable:
            // Format › Table's commands at the caret (DL-113); `doc select` puts the caret first.
            let words = ["insert": "tableInsert", "row-above": "tableRowAbove", "row-below": "tableRowBelow", "column-before": "tableColumnBefore",
                         "column-after": "tableColumnAfter", "delete-row": "tableDeleteRow", "delete-column": "tableDeleteColumn",
                         "align-left": "tableAlignLeft", "align-center": "tableAlignCenter", "align-right": "tableAlignRight",
                         "next": "tableNext", "previous": "tablePrevious"]
            guard let w = inv[0], let f = words[w], editorIfLoaded?.url != nil else { return done(.fail("usage: \(id.action.usage) (with a document showing)")) }
            editor.run("duo.exec(f); return duo.text()", ["f": f]) { v in
                done(.ok(w == "insert" ? "Inserted a table at the caret." : "Done."))
            }
        case .docFind:
            guard !inv.text.isEmpty, editorIfLoaded?.url != nil else { return done(.fail("usage: \(id.action.usage) (with a document showing)")) }
            editor.run("return duo.find(q)", ["q": inv.text]) { v in done(.ok("Selected the next match at offset \(v as? Int ?? -1).")) }
        case .docMode:
            guard canToggleSource else { return done(.fail("no Markdown or HTML document is showing")) }
            let want: Bool?
            switch inv[0] {
            case "source": want = true
            case "preview", "page": want = false
            case "toggle": want = !showingSourceMode
            case nil: want = nil
            default: return done(.fail("usage: \(id.action.usage)"))
            }
            let say: @MainActor () -> Void = { [self] in done(.ok(showingSourceMode ? "Source." : "Page.", ["mode": showingSourceMode ? "source" : "preview"])) }
            if let want { setSourceMode(want, done: say) } else { say() }   // back to an HTML page answers once its source is saved
        case .docProp:
            guard let e = editorIfLoaded, e.url != nil, let sub = inv[0] else { return done(.fail("usage: \(id.action.usage) (with a document showing)")) }
            let name = inv[1], value = inv.positional.dropFirst(2).joined(separator: " ")
            func show(_ v: Any?) -> String {
                guard let d = v as? [String: Any], let props = d["properties"] as? [[String: Any]] else { return "" }
                return props.map { p in
                    let val = (p["value"] as? [String]).map { "[" + $0.joined(separator: ", ") + "]" } ?? "\(p["value"] ?? "")"
                    return "\(p["name"] ?? ""): \(val)  (\(p["type"] ?? "text"), line \(p["line"] ?? 0))"
                }.joined(separator: "\n")
            }
            if sub != "list" && sub != "get", let why = e.readOnlyReason { return done(.fail("the document is read-only (\(why))")) }
            switch sub {
            case "list":
                e.run("return duo.listProperties()") { v in
                    let d = v as? [String: Any]
                    if let bad = d?["invalid"] as? Int { return done(.ok("Not valid YAML from line \(bad): \(d?["why"] ?? "")\n" + show(v))) }
                    let text = show(v)
                    done(.ok(text.isEmpty ? "No properties." : text, ["properties": d?["properties"] ?? []]))
                }
            case "get":
                guard let name else { return done(.fail("usage: duo2 doc prop get <name>")) }
                e.run("return duo.listProperties()") { v in
                    let p = ((v as? [String: Any])?["properties"] as? [[String: Any]])?.first { $0["name"] as? String == name }
                    guard let p else { return done(.fail("no property '\(name)'")) }
                    done(.ok((p["value"] as? [String]).map { $0.joined(separator: "\n") } ?? "\(p["value"] ?? "")", ["property": p]))
                }
            case "set":
                guard let name, !value.isEmpty else { return done(.fail("usage: duo2 doc prop set <name> <value>")) }
                e.run("return duo.agentSetProperty(k, v)", ["k": name, "v": value]) { _ in done(.ok("Set \(name); the user sees the line marked as changed by Claude. It autosaves.")) }
            case "remove":
                guard let name else { return done(.fail("usage: duo2 doc prop remove <name>")) }
                e.run("return duo.agentSetProperty(k, null)", ["k": name]) { _ in done(.ok("Removed \(name).")) }
            case "type":
                guard let name, let t = inv[2] else { return done(.fail("usage: duo2 doc prop type <name> <type>")) }
                e.run("const l = duo.propertyLine(k); return l == null ? {result: 'no property'} : duo.convertProperty(l, t)", ["k": name, "t": t]) { v in
                    let r = (v as? [String: Any])?["result"] as? String ?? "failed"
                    done(r == "changed" || r == "unchanged" ? .ok("\(name) is now \(t)\((v as? [String: Any])?["value"].map { ": \($0)" } ?? "").") : .fail(r == "needs date" ? "can't read \(name)'s value as a date; set it with `duo2 doc prop set \(name) 2026-10-14`" : r))
                }
            default:
                done(.fail("usage: \(id.action.usage)"))
            }
        case .docInsert:
            guard let e = editorIfLoaded, e.url != nil, let text = inv[0] else { return done(.fail("usage: \(id.action.usage) (with a document showing)")) }
            if let why = e.readOnlyReason { return done(.fail("the document is read-only (\(why))")) }
            let line: Any = inv.flags["line"].flatMap(Int.init) ?? NSNull()
            e.run("return duo.agentInsertAtLine(l, t)", ["l": line, "t": text.replacingOccurrences(of: "\\n", with: "\n")]) { _ in
                done(.ok("Inserted; the user sees it highlighted. It autosaves."))
            }
        case .docReplace:
            guard let e = editorIfLoaded, e.url != nil, let find = inv[0], let repl = inv[1] else { return done(.fail("usage: \(id.action.usage) (with a document showing)")) }
            if let why = e.readOnlyReason { return done(.fail("the document is read-only (\(why))")) }
            e.run("return duo.agentReplace(f, t)", ["f": find.replacingOccurrences(of: "\\n", with: "\n"), "t": repl.replacingOccurrences(of: "\\n", with: "\n")]) { v in
                let r = (v as? [String: Any])?["result"] as? String ?? "failed"
                done(r == "replaced" ? .ok("Replaced at line \((v as? [String: Any])?["line"] as? Int ?? 0); highlighted for the user.") : .fail("text \(r)"))
            }

        case .docEdit:
            guard let raw = inv[0], let j = (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any],
                  let path = j["file_path"] as? String else { return done(.fail("usage: \(id.action.usage) (JSON with file_path)")) }
            // Relative paths are relative to the caller's folder, as Claude's tools take them.
            let target = URL(fileURLWithPath: (path as NSString).expandingTildeInPath, relativeTo: req.cwd.map { URL(fileURLWithPath: $0, isDirectory: true) })
                .absoluteURL.resolvingSymlinksInPath().standardizedFileURL.path
            guard let e = editorIfLoaded, let open = e.url, open.resolvingSymlinksInPath().standardizedFileURL.path == target else {
                return done(.fail("not open in Duo's editor"))
            }
            reviewLastEditor[target] = req.session   // the session that last edited a document through Duo: an @claude comment's third guess (DL-236 9A)
            if let why = e.readOnlyReason { return done(.fail("open in Duo but read-only (\(why)); leave it, or ask the user")) }
            if e.conflict { return done(.fail("open in Duo with a conflict the user hasn't resolved; ask the user before changing it")) }
            let edits: Any = (j["edits"] as? [[String: Any]]) ?? (j["old_string"] != nil ? [j] : [])
            e.run("return duo.agentEdit(e, c)", ["e": edits, "c": j["content"] ?? NSNull()]) { v in
                let r = v as? [String: Any] ?? [:]
                switch r["result"] as? String {
                case "applied": done(.ok("Applied in Duo's editor\((r["line"] as? Int).map { " at line \($0)" } ?? ""); the user sees it highlighted, and it saves to disk within a second.", r))
                case "unchanged": done(.ok("No change: the document already reads that way.", r))
                default: done(.fail((r["reason"] as? String) ?? "couldn't apply the edit"))
                }
            }

        case .docResolve:
            guard let side = inv[0], ["mine", "theirs"].contains(side) else { return done(.fail("usage: \(id.action.usage)")) }
            guard let e = editorIfLoaded, e.conflict else { return done(.fail("the showing document isn't in conflict")) }
            e.resolve(keepMine: side == "mine") { ok in done(ok ? .ok(side == "mine" ? "Kept the user's text and saved it; the file's version is in history." : "Took the file's version; the user's text is in history.") : .fail("couldn't resolve")) }
        case .docHistory:
            guard let url = inv[0].flatMap({ locate($0, inv, req) }).flatMap({ l in liveFolders[l.project]?.appending(path: l.rel) }) ?? editorIfLoaded?.url
                    ?? inv[0].map({ URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }) else { return done(.fail("usage: \(id.action.usage)")) }
            let list = FileHistory.index(url)
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm:ss"
            let lines = list.map { "\(f.string(from: Date(timeIntervalSince1970: $0.at)))  \($0.source.padding(toLength: 16, withPad: " ", startingAt: 0)) \($0.bytes) bytes  \(FileHistory.blob(url, hash: $0.hash).path)" }
            done(.ok(lines.isEmpty ? "No versions kept for \(url.lastPathComponent)." : lines.joined(separator: "\n"),
                     list.map { ["at": $0.at, "source": $0.source, "bytes": $0.bytes, "path": FileHistory.blob(url, hash: $0.hash).path] }))

        // MARK: HTML pages
        case .slide, .slideGo, .slideShapes, .slideNotes, .slidePick, .slideElement:
            slideVerb(id, inv, req, done)
        case .commentAdd, .commentList, .commentReply, .commentSend, .commentClose, .commentDelete, .commentReopen, .commentStatus, .commentUndo,
             .suggestionList, .suggestionAccept, .suggestionReject:
            reviewVerb(id, inv, req, done)
        case .docReview:
            docReviewVerb(inv, req, done)
        case .docMarkup where showingMarkdownDocument, .docComments where showingMarkdownDocument:
            markdownMarkupVerb(id, inv, req, done)
        case .docLayout: layoutVerb(inv, req, done)
        case .docScreenshot: docScreenshotVerb(inv, req, done)
        case .docMarkup, .docComments, .docOutline, .docPick, .docElement:
            docxVerb(id, inv, req, done)
        case .pdfRender: pdfRenderVerb(inv, req, done)
        case .pdfPage, .pdfZoom, .pdfFind, .pdfSelection, .pdfCommentsPanel: pdfViewVerb(id, inv, done)
        case .htmlReload:
            guard let v = visiblePage, v.pageURL != nil else { return done(.fail("no web page is showing")) }
            v.reload(); done(.ok("Reloaded."))
        case .htmlPick:
            guard let v = visiblePage, v.pageURL != nil else { return done(.fail("no web page is showing")) }
            if let sel = inv[0] {
                v.pick(selector: sel) { ok in done(ok ? .ok("Picked \(sel). `duo2 html element` describes it; the user sees it outlined.") : .fail("no element matches \(sel)")) }
            } else { v.startPicking(); done(.ok("The picker is on: the user clicks an element.")) }
        case .htmlStop:
            visiblePage?.stopPicking(); done(.ok("Picker closed."))
        case .htmlElement:
            guard let v = visiblePage, let url = v.pageURL else { return done(.fail("no web page is showing")) }
            let describe: @MainActor (SendFormat.Element?, CGRect?) -> Void = { [weak self] e, rect in
                guard let self, let e else { return done(.fail("no element (pick one, or pass a selector)")) }
                v.screenshot(rect: rect) { shot in
                    let j = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(e))) as? [String: Any]
                    done(.ok(SendFormat.element(e, path: self.displayPath(url), screenshot: shot), (j ?? [:]).merging(["screenshot": shot ?? NSNull()]) { $1 }))
                }
            }
            if let sel = inv[0] { v.describe(selector: sel, describe) } else { describe(v.picked, nil) }
        case .htmlEdit:
            let state: @MainActor () -> String = { [self] in
                guard let e = shownPageEdit else { return "Viewing." }
                let n = pageHasChanges(e) ? max(e.changes, 1) : 0
                return "Editing, \(n) unsaved change\(n == 1 ? "" : "s")."
            }
            switch inv[0] {
            case nil: done(.ok(state(), ["editing": shownPageEdit != nil, "changes": shownPageEdit?.changes ?? 0]))
            case "on":
                guard canEditPage else { return done(.fail("no HTML page is showing")) }
                if shownPageEdit?.ready == true { return done(.ok(state())) }
                startPageEdit { ok in done(ok ? .ok("Editing the page. `duo2 html text <selector> <text>` changes words; `duo2 doc save` writes them.") : .fail("couldn't edit this page")) }
            case "off":
                guard let e = shownPageEdit else { return done(.ok("Viewing.")) }
                if !pageHasChanges(e) { finishPageEdit(e); return done(.ok("Viewing.")) }
                savePageEdit(e, stay: false) { ok in done(ok ? .ok("Saved; viewing.") : .fail("couldn't save: the page is in conflict (`duo2 doc resolve mine|theirs` if the user asks)")) }
            default: done(.fail("usage: \(id.action.usage)"))
            }
        case .htmlText:
            guard let sel = inv[0] else { return done(.fail("usage: \(id.action.usage)")) }
            pageText(selector: sel, set: inv[1] == nil ? nil : inv.positional.dropFirst().joined(separator: " ")) { text, why in
                done(why.map { .fail($0) } ?? .ok(text ?? "", ["selector": sel, "text": text ?? ""]))
            }
        case .htmlDiscard:
            guard let e = shownPageEdit else { return done(.fail("the page isn't being edited")) }
            discardPageEdit(e) { ok in done(ok ? .ok("Discarded; viewing.") : .fail("couldn't discard: the page is in conflict")) }
        case .htmlSelection:
            htmlSelectionPayload { p in done(p.map { .ok($0) } ?? .fail("nothing is selected in the page")) }

        // MARK: Send to Claude
        case .sendFile, .sendSession, .sendProject, .sendSelection, .sendElement, .sendText:
            sendVerb(id, inv, req, done)
        case .voiceStart, .voiceStop, .voiceStatus, .voiceFile:
            voiceVerb(id, inv, req, done)
        case .selection:
            var parts: [String] = []
            let group = DispatchGroup()
            group.enter(); documentSelectionPayload { if let p = $0 { parts.append(p) }; group.leave() }
            group.enter(); htmlSelectionPayload { if let p = $0 { parts.append(p) }; group.leave() }
            if let p = pdfSelectionPayload() { parts.append(p) }
            group.notify(queue: .main) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if let d = self.visiblePage as? DeckViewer, let s = d.pickedShape, let url = d.pageURL {
                        parts.append(SendFormat.shape(s, path: self.displayPath(url), screenshot: nil))
                    } else if let d = self.visiblePage as? DocxViewer, let p = d.pickedParagraph, let url = d.pageURL {
                        parts.append(SendFormat.paragraph(p, path: self.displayPath(url), thread: d.pickedThread))
                    } else if let v = self.visiblePage, let e = v.picked, let url = v.pageURL { parts.append(SendFormat.element(e, path: self.displayPath(url), screenshot: nil)) }
                    if let f = self.selectedFile, self.terminalsMode == .live { parts.append("Selected in Files: \(f)") }
                    done(parts.isEmpty ? .fail("nothing is selected") : .ok(parts.joined(separator: "\n")))
                }
            }

        case .walkSetup:
            guard let t = inv[0] else { return done(.fail("usage: \(id.action.usage)")) }
            walkSetup(t, done: done)
        case .searchRebuild:
            rebuildSearchIndex(); done(.ok("Rebuilding the search index; `duo2 search-status` shows progress."))
        case .help, .doctor, .legacy, .install, .uninstall, .hook, .compose, .search, .searchStatus, .updateProbe, .hangs, .directorReport, .workerGuide,
             .deckTemplates, .deckCheck, .deckExport, .deckInsert, .deckNew, .deckChange, .deckRender,
             .deckTemplateInventory, .deckTemplateBuild, .deckTemplateSpecimen, .deckImport, .deckMigrate:
            done(.fail("`duo2 \(id.rawValue)` runs in the CLI, not the app"))
        case .deckShowing, .deckGo, .deckPick:
            deckPreviewVerb(id, inv, done)
        case .deckProblems, .deckComments, .deckComment, .deckExportAgain, .deckExportShow:
            deckP3bVerb(id, inv, req, done)
        case .deckTemplatePick, .deckTemplatePicked:
            deckTemplateVerb(id, inv, done)
        }
    }

    // MARK: Templates

    private func templateVerb(_ id: ActionID, _ inv: Invocation, _ done: @escaping @MainActor (Reply) -> Void) {
        guard let k = inv[0], let kind = Templates.Kind(rawValue: k) else { return done(.fail("usage: \(id.action.usage)")) }
        let projectName = inv.flags["project"]
        if let projectName, project(named: projectName) == nil { return done(noProject(projectName)) }
        let pname = projectName.flatMap { project(named: $0)?.name }
        switch id {
        case .templateShow:
            let t = templateText(kind, project: pname)
            let file = t.whose == "base" ? nil : templateFile(kind, project: pname)
            done(.ok("The \(t.whose) template for new \(kind.rawValue)s" + (file.map { " (\($0.path))" } ?? "") + ":\n\n" + t.text,
                     ["kind": kind.rawValue, "whose": t.whose, "text": t.text, "path": Templates.file(kind, project: pname.flatMap { liveFolders[$0] }, home: homeFolder)?.url.path ?? ""]))
        case .templatePreview:
            let text = previewTemplate(templateText(kind, project: pname).text, title: inv.flags["title"] ?? "Draft PRD v2")
            done(.ok(text, ["text": text]))
        case .templateEdit:
            switch editTemplate(kind, project: pname) {
            case .success(let u): done(.ok("Opened \(u.path).", ["path": u.path]))
            case .failure(let e): done(.fail("\(e)"))
            }
        case .templateCopy:
            guard kind == .task, let pname else { return done(.fail("usage: \(id.action.usage) (a project's own template is for tasks)")) }
            switch copyTemplate(toProject: pname) {
            case .success(let u): done(.ok("\(pname) has its own task template: \(u.path).", ["path": u.path]))
            case .failure(let e): done(.fail("\(e)"))
            }
        default:
            let file: URL? = pname.flatMap { liveFolders[$0] }.map { Templates.path(kind, in: $0) } ?? homeFolder.map { Templates.path(kind, in: $0) }
            guard let file, FileManager.default.fileExists(atPath: file.path) else {
                return done(.ok(pname == nil ? "Home has no \(kind.rawValue) template: the base is in use." : "\(pname!) has no task template of its own."))
            }
            resetTemplate(TemplateInfo(kind: kind, project: pname, file: file)) { yes in
                done(yes ? .ok(pname == nil ? "Reset to Duo's base; your version is in the Trash." : "\(pname!) uses Home's template again; its own is in the Trash.") : .fail("cancelled"))
            }
        }
    }

    // MARK: Files

    private func fileVerb(_ id: ActionID, _ inv: Invocation, _ req: ControlRequest, _ done: @escaping @MainActor (Reply) -> Void) {
        // The path's project: --project, else the first of the caller's project and the showing one
        // that has the path (a terminal in another folder still reaches the project on screen).
        let candidates = inv.flags["project"].map { [$0] } ?? [projectFor(cwd: req.cwd)?.name, currentProject?.name].compactMap { $0 }
        let projectName = inv[0].flatMap { a in candidates.first { relativePath(a, project: $0, cwd: req.cwd) != nil } } ?? candidates.first
        guard let projectName, let p = project(named: projectName), let folder = liveFolders[p.name] else { return done(.fail("no project here (use --project)")) }
        let isCurrent = currentProject?.name == p.name
        /// A path that is no longer on disk but still has a tab (a document "removed on disk"): its project-relative form.
        func goneRelative(_ s: String?) -> String? {
            guard let s else { return nil }
            let expanded = (s as NSString).expandingTildeInPath
            let abs = expanded.hasPrefix("/") ? URL(fileURLWithPath: expanded) : folder.appending(path: expanded)
            guard let r = relativePathIn(abs.deletingLastPathComponent(), folder: folder).map({ $0.isEmpty ? abs.lastPathComponent : $0 + "/" + abs.lastPathComponent })
                    ?? (abs.deletingLastPathComponent().realPath == folder.realPath ? abs.lastPathComponent : nil),
                  (openDocumentsByProject[p.name] ?? []).contains(r) else { return nil }
            return r
        }
        func url(_ s: String?) -> (URL, String)? {
            guard let s, let rel = relativePath(s, project: p.name, cwd: req.cwd) else { return nil }
            return (folder.appending(path: rel), rel)
        }
        /// Reveal and path also take the project's own folder ("." or its path) and any existing path
        /// on the Mac: the tree's root row and the rows above it (browsing up, Q-162) offer both.
        func viewable(_ s: String?) -> (URL, String)? {
            if let hit = url(s) { return hit }
            guard let s else { return nil }
            let abs = (s as NSString).expandingTildeInPath
            if s == "." || s == "./" { return (folder, "") }
            guard abs.hasPrefix("/"), FileManager.default.fileExists(atPath: abs) else { return nil }
            let u = URL(fileURLWithPath: abs)
            return (u, u.realPath == folder.realPath ? "" : u.path)
        }
        func dir() -> URL? {
            guard let d = inv.flags["in"] else { return folder }
            guard let (u, _) = url(d) else { return nil }
            return u
        }
        func rel(_ u: URL) -> String { relativePathIn(u, folder: folder) ?? u.path }
        /// Usage when the argument is missing; otherwise say the path wasn't found and where Duo looked.
        func missing(_ a: String?) -> Reply {
            guard let a else { return .fail("usage: \(id.action.usage)") }
            return .fail("no '\(a)' in \(p.name) (\(folder.path)). Pass --project <name>, or a path from the project's folder.")
        }
        func after(_ then: @escaping @MainActor () -> Void = {}) { refreshLive(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { MainActor.assumeIsolated { then() } } }
        do {
            switch id {
            case .files:
                let base = inv[0].flatMap { relativePath($0, project: p.name, cwd: req.cwd) }
                // Three levels from disk, not the tree's open folders (DL-105); --hidden adds dotfiles.
                let listed = terminalsMode == .live ? LiveSnapshot.topLevelFiles(folder, showHidden: inv.has("hidden") || showHiddenFiles)
                                                    : fixture.projectFiles[p.name] ?? []
                let all = listed.filter { base == nil || $0.hasPrefix(base! + "/") }
                done(.ok(all.isEmpty ? "No files listed for \(p.name)." : "\(p.name) (\(folder.path)):\n" + all.joined(separator: "\n"), all))
            case .fileNew, .fileNewFolder:
                guard let d = dir() else { return done(.fail("no folder '\(inv.flags["in"]!)'")) }
                var made = id == .fileNew ? try FileActions.newMarkdown(in: d) : try FileActions.newFolder(in: d)
                if let n = inv.flags["name"] { made = try FileActions.rename(made, to: id == .fileNew && !n.contains(".") ? n + ".md" : n) }
                let r = rel(made)
                after { if id == .fileNew, isCurrent { self.openDocument(r) } }
                done(.ok("Created \(r) in \(p.name).", ["path": r, "project": p.name]))
            case .fileTemplate:
                guard let name = inv[0] else { return done(.fail("usage: \(id.action.usage)")) }
                let home = homeFolder
                guard let t = FileActions.templates(project: folder, home: home).first(where: { $0.deletingPathExtension().lastPathComponent == name || $0.lastPathComponent == name }) else {
                    return done(.fail("no template '\(name)'. `duo2 file templates` lists them."))
                }
                guard let d = dir() else { return done(.fail("no folder '\(inv.flags["in"]!)'")) }
                let r = rel(try FileActions.newFromTemplate(t, in: d))
                after { if isCurrent { self.openDocument(r) } }
                done(.ok("Created \(r) in \(p.name) from \(t.lastPathComponent).", ["path": r, "project": p.name]))
            case .fileTemplates:
                let ts = FileActions.templates(project: folder, home: homeFolder)
                done(.ok(ts.isEmpty ? "No templates: add .md files to a templates folder." : ts.map { $0.deletingPathExtension().lastPathComponent }.joined(separator: "\n"), ts.map(\.path)))
            case .fileRename:
                guard let name = inv[1] else { return done(.fail("usage: \(id.action.usage)")) }
                guard let (u, old) = url(inv[0]) else { return done(missing(inv[0])) }
                let dest = try FileActions.rename(u, to: name)
                let new = rel(dest)
                if isCurrent { moved(old, to: new, url: dest) } else { retab(p.name, old, new); after() }
                done(.ok("Renamed to \(new) in \(p.name).", ["path": new, "project": p.name]))
            case .fileDuplicate:
                guard let (u, _) = url(inv[0]) else { return done(missing(inv[0])) }
                let r = rel(try FileActions.duplicate(u)); after()
                done(.ok("Duplicated as \(r) in \(p.name).", ["path": r, "project": p.name]))
            case .fileMove:
                // <path>… <folder>: the same move as a drop on the tree (DL-117). A path may be
                // anywhere on the Mac (a Finder drop); across volumes it's copied, as Finder does.
                guard inv.positional.count >= 2 else { return done(.fail("usage: \(id.action.usage)")) }
                let target = inv.positional.last!
                guard let (d, _) = url(target) else { return done(missing(target)) }
                var sources: [URL] = []
                for a in inv.positional.dropLast() {
                    if let (u, _) = url(a) { sources.append(u); continue }
                    let abs = (a as NSString).expandingTildeInPath
                    guard abs.hasPrefix("/"), FileManager.default.fileExists(atPath: abs) else { return done(missing(a)) }
                    sources.append(URL(fileURLWithPath: abs))
                }
                let clash: FileDrop.Clash? = inv.has("replace") ? .replace : inv.has("keep-both") ? .keepBoth : nil
                let (plans, refused) = FileDrop.plan(sources, into: d)
                if let why = refused.first { return done(.fail(why)) }
                if clash == nil, let c = plans.first(where: \.clashes) {
                    return done(.fail("“\(c.dest.lastPathComponent)” already exists in \(rel(d)); pass --replace (the one there goes to the Trash) or --keep-both"))
                }
                guard !plans.isEmpty else { return done(.ok("Already there.")) }
                let items = try plans.map { try FileDrop.perform($0, clash: clash) }
                if isCurrent { followTabs(items, back: false) } else {
                    for m in items where m.mode == .move { if let o = relativePathIn(m.source, folder: folder) { retab(p.name, o, rel(m.dest)) } }
                    after()
                }
                registerUndo(items.allSatisfy { $0.mode == .copy } ? "Copy" : "Move") { model in
                    let left = FileDrop.undo(items)
                    if model.currentProject?.name == p.name { model.followTabs(items, back: true) } else { model.refreshLive() }
                    if !left.isEmpty { model.info("Undo couldn't put everything back: " + left.joined(separator: "; ") + ".") }
                }
                let lines = items.map { "\($0.mode == .copy ? "Copied" : "Moved") to \(rel($0.dest))" + ($0.replaced != nil ? " (the one there is in the Trash)" : "") }
                done(.ok(lines.joined(separator: "\n") + " in \(p.name). Undo: duo2 undo", ["path": rel(items[0].dest), "paths": items.map { rel($0.dest) }, "project": p.name] as [String: Any]))
            case .fileTrash:
                // A file already gone from disk is a success too: its tab closes (BUG-098, F-262).
                if url(inv[0]) == nil, let gone = goneRelative(inv[0]) {
                    if isCurrent { closeDocumentsUnder(gone) } else { openDocumentsByProject[p.name]?.removeAll { $0 == gone || $0.hasPrefix(gone + "/") } }
                    after()
                    return done(.ok("\(gone) (in \(p.name)) was already gone from the disk; its tab is closed."))
                }
                guard let (u, r) = url(inv[0]) else { return done(missing(inv[0])) }
                if isCurrent { closeDocumentsUnder(r) }
                try FileActions.trash(u); after()
                done(.ok("Moved \(r) (in \(p.name)) to the Trash."))
            case .fileReveal:
                guard let (u, _) = viewable(inv[0]) else { return done(missing(inv[0])) }
                FileActions.reveal(u); done(.ok("Shown in Finder."))
            case .fileOpenWith:
                guard let (u, _) = url(inv[0]) else { return done(missing(inv[0])) }
                if let name = inv.flags["app"] {
                    guard let app = FileActions.apps(for: u).first(where: { FileManager.default.displayName(atPath: $0.path).localizedCaseInsensitiveContains(name) })
                            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: name) else { return done(.fail("no app '\(name)' opens this")) }
                    NSWorkspace.shared.open([u], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
                    done(.ok("Opened in \(FileManager.default.displayName(atPath: app.path))."))
                } else { FileActions.openInDefaultApp(u); done(.ok("Opened in the default app.")) }
            case .filePath:
                guard let (u, r) = viewable(inv[0]) else { return done(missing(inv[0])) }
                let out = inv.has("link") ? FileActions.markdownLink(name: u.lastPathComponent, relative: r) : inv.has("relative") ? r : u.path
                if inv.has("copy") { FileActions.copy(out) }
                done(.ok(out))
            case .fileConvert:
                // The viewer's Convert to Markdown… (DL-123, DL-162), without its question (--yes is always so here): a taken name fails
                // unless --as names another or --replace sends the old copy to the Trash.
                guard let (u, r) = url(inv[0]) else { return done(missing(inv[0])) }
                guard AppModel.isWordDocument(u) else { return done(.fail("\(r) isn't a Word document (.docx)")) }
                var md = u.deletingPathExtension().appendingPathExtension("md")
                if let n = inv.flags["as"] {
                    guard !n.contains("/") else { return done(.fail("--as takes a file name, not a path")) }
                    md = u.deletingLastPathComponent().appending(path: n.lowercased().hasSuffix(".md") ? n : n + ".md")
                }
                if FileManager.default.fileExists(atPath: md.path), !inv.has("replace") {
                    return done(.fail("“\(md.lastPathComponent)” already exists beside it; pass --as \"\(AppModel.freeMarkdownName(md).lastPathComponent)\" or --replace (the one there goes to the Trash)"))
                }
                startConversion(isCurrent ? r : u.path, docx: u, md: md, replace: inv.has("replace"), allowEmpty: inv.has("anyway"), show: isCurrent, beside: true) { result in
                    switch result {
                    case .success(let c):
                        var lines = ["Converted \(r) to \(rel(c.markdown))" + (c.images.map { " (pictures in \(rel($0))/)" } ?? "") + " in \(p.name). The .docx is unchanged."]
                        if !c.done.isEmpty { lines.append(c.done.joined(separator: " · ")) }
                        if !c.gaps.isEmpty { lines.append("Not carried over: " + c.gaps.joined(separator: " · ")) }
                        lines.append("Undo: duo2 undo")
                        done(.ok(lines.joined(separator: "\n"), ["path": rel(c.markdown), "images": c.images.map(rel) as Any, "project": p.name,
                                                                  "done": c.done, "gaps": c.gaps] as [String: Any]))
                    case .failure(let e):
                        done(.fail(e is CancellationError ? "cancelled" : "couldn’t convert \(r): \(e)"))
                    }
                }
            default: done(.fail("not a file verb"))
            }
        } catch {
            done(.fail(error.localizedDescription))
        }
    }

    /// Tabs of a project that isn't showing follow a rename or move.
    private func retab(_ project: String, _ old: String, _ new: String) {
        openDocumentsByProject[project] = openDocumentsByProject[project]?.map { $0 == old ? new : $0.hasPrefix(old + "/") ? new + $0.dropFirst(old.count) : $0 }
    }

    // MARK: Send

    private func sendVerb(_ id: ActionID, _ inv: Invocation, _ req: ControlRequest, _ done: @escaping @MainActor (Reply) -> Void) {
        let toNew = inv.has("new")
        var key: String?
        if let to = inv.flags["to"] {
            guard let s = findSession(to, in: nil) ?? session(tabKey: to) else { return done(.fail("no session '\(to)'")) }
            key = s.tabKey
        } else if !toNew {
            switch sendTarget {
            case .success(let t): key = t.key
            case .failure(let why): return done(.fail("\(why.reason). Use --to <session id> or --new."))
            }
        }
        if let key, key == req.session, inv.flags["to"] == nil {
            return done(.fail("the session showing is this one; pass --to <session id> or --new"))
        }
        let deliver: @MainActor (String?) -> Void = { [weak self] text in
            guard let self, let text else { return done(.fail("nothing to send")) }
            if toNew { self.sendToNewSession(text); return done(.ok("Starting a new session; the context goes into its prompt when it's ready.")) }
            // A tab parked since launch (DL-156) resumes now; Claude takes a moment to be ready.
            if let key, self.wakeParked(key) {
                return done(.fail("\(self.session(tabKey: key)?.name ?? key) hadn't resumed since launch; it's resuming now. Send again once it's at its prompt."))
            }
            guard let key, self.send(text, to: key) else {
                return done(.fail(key.flatMap { self.terminals.existing($0)?.notReadyReason } ?? "that session isn't running in Duo"))
            }
            done(.ok("In the prompt of \(self.session(tabKey: key)?.name ?? key), not sent: the user adds the request."))
        }
        switch id {
        case .sendFile:
            guard let f = inv[0], let (p, rel) = locate(f, inv, req), let folder = liveFolders[p] else { return done(.fail("'\(inv[0] ?? "")' isn't a file in a project Duo knows")) }
            let abs = folder.appending(path: rel).path
            let cwd = key.flatMap(cwd(of:)).map { URL(fileURLWithPath: $0).standardizedFileURL.path }
            deliver(SendFormat.file(cwd.map { abs.hasPrefix($0 + "/") ? String(abs.dropFirst($0.count + 1)) : abs } ?? abs))
        case .sendSession:
            guard let k = inv[0], let s = findSession(k, in: nil) else { return done(.fail("no session '\(inv[0] ?? "")'")) }
            deliver(sessionPayload(s.tabKey))
        case .sendProject:
            guard let n = inv[0], let p = project(named: n) else { return done(noProject(inv[0] ?? "")) }
            deliver(projectPayload(p.name))
        case .sendSelection:
            if let p = pdfSelectionPayload() { return deliver(p) }
            documentSelectionPayload { [weak self] p in
                if let p { deliver(p) } else { self?.htmlSelectionPayload(deliver) }
            }
        case .sendElement:
            pickedElementPayload { p in
                deliver(p)
                if p != nil { self.visiblePage?.stopPicking() }
            }
        case .sendText:
            guard !inv.text.isEmpty else { return done(.fail("usage: \(id.action.usage)")) }
            deliver(SendFormat.clean(inv.text.replacingOccurrences(of: "\\n", with: "\n")))
        default: done(.fail("not a send verb"))
        }
    }

    // MARK: Lookups

    /// The one project with this name (exact, then ignoring case, then Home). Nil when none has it
    /// and also when several do (BUG-163, F-340): never the first of them by luck. `noProject` says which.
    public func project(named name: String) -> Fixture.Project? {
        let found = projects(named: name)
        return found.count == 1 ? found[0] : nil
    }

    /// Every project the name could mean: the exact-name ones if there are any, else the same ignoring case.
    public func projects(named name: String) -> [Fixture.Project] {
        let exact = fixture.projects.filter { $0.name == name }
        if !exact.isEmpty { return exact }
        let loose = fixture.projects.filter { $0.name.caseInsensitiveCompare(name) == .orderedSame }
        if !loose.isEmpty { return loose }
        return (name == "home" || name == "Home") ? fixture.home.map { [$0] } ?? [] : []
    }

    /// Why a name found no single project: ambiguous (and which), or unknown. `what` is "project", "project or folder"...
    func noProject(_ name: String, what: String = "project") -> Reply {
        let found = projects(named: name)
        guard found.count > 1 else { return .fail("no \(what) '\(name)'") }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let list = found.map { p in
            let folder = (liveFolders[p.name]?.path ?? p.path).replacingOccurrences(of: home, with: "~")
            return "\(p.topic.map { "\($0)/" } ?? "")\(p.name) (\(folder))"
        }
        return .fail("'\(name)' is ambiguous: it matches \(found.count) projects: \(list.joined(separator: ", ")). Rename one of them, so Duo can tell them apart by name.")
    }

    /// The project whose folder holds `cwd` (deepest wins).
    func projectFor(cwd: String?) -> Fixture.Project? {
        guard let cwd else { return nil }
        let c = URL(fileURLWithPath: cwd).realPath
        return fixture.projects.compactMap { p -> (Fixture.Project, Int)? in
            guard let f = liveFolders[p.name]?.realPath, c == f || c.hasPrefix(f + "/") else { return nil }
            return (p, f.count)
        }.max { $0.1 < $1.1 }?.0
    }

    /// A session by id, id prefix (8+ characters is plenty), or exact title (within a project if given).
    func inventoryReply(_ r: Inventory.Report, _ done: @escaping @MainActor (Reply) -> Void) {
        let f = ByteCountFormatter()
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let lines = r.buckets.map { b -> String in
            var flags: [String] = []
            if b.cwdMissing { flags.append("folder missing") }
            if b.collision { flags.append("collision: \(b.cwds.count) folders") }
            if b.junkDrawer { flags.append("catch-all") }
            if b.sweepSoon > 0 { flags.append("\(b.sweepSoon) swept within 7 days (\(b.archivedByDuo) in Duo's archive)") }
            let cwd = b.cwds.first.map { $0.replacingOccurrences(of: home, with: "~") } ?? b.folder
            return "\(cwd)  \(b.sessions) session(s), \(f.string(fromByteCount: b.bytes))" + (flags.isEmpty ? "" : "  [" + flags.joined(separator: "; ") + "]")
        }
        let dups = r.duplicates.map { "duplicate \($0.key.prefix(8)): in \($0.value.joined(separator: ", "))" }
        done(.ok("Claude keeps sessions \(r.periodDays) days. \(r.buckets.count) folders:\n" + (lines + dups).joined(separator: "\n"),
                 r.buckets.map { ["folder": $0.folder, "cwds": $0.cwds, "sessions": $0.sessions, "bytes": $0.bytes, "cwdMissing": $0.cwdMissing,
                                  "collision": $0.collision, "catchAll": $0.junkDrawer, "sweepWithin7Days": $0.sweepSoon, "inDuoArchive": $0.archivedByDuo] as [String: Any] }))
    }

    func evidenceReply(_ name: String, _ evidence: [Inventory.Evidence], _ titles: [String: String], _ done: @escaping @MainActor (Reply) -> Void) {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let df = DateFormatter(); df.dateFormat = "MMM d"
        let text = Inventory.clusters(evidence).map { c -> String in
            let from = c.first?.first.map(df.string) ?? "?", to = (c.compactMap { $0.last ?? $0.first }.max()).map(df.string) ?? "?"
            return "\(from)–\(to) (\(c.count) session(s))\n" + c.map { e in
                let title = titles[e.sessionId] ?? e.title ?? String(e.sessionId.prefix(8))
                return "  \(e.sessionId.prefix(8))  \(title)  edited \(e.edited.count)\(e.partial ? "+ (partial)" : "")  home: \(e.candidateHome.map { $0.replacingOccurrences(of: home, with: "~") } ?? "-")"
            }.joined(separator: "\n")
        }.joined(separator: "\n")
        done(.ok(text.isEmpty ? "No sessions with transcripts in \(name)." : text,
                 evidence.map { ["id": $0.sessionId, "edited": $0.edited, "candidateHome": $0.candidateHome ?? NSNull(), "partial": $0.partial] as [String: Any] }))
    }

    /// Several ids at once (DL-247): the sessions found, once each in the order given, and the words that matched none.
    func sessionsNamed(_ words: [String]) -> (found: [Fixture.Session], missing: [String]) {
        var found: [Fixture.Session] = [], missing: [String] = []
        for w in words {
            if let s = findSession(w, in: nil) ?? session(tabKey: w) {
                if !found.contains(where: { $0.tabKey == s.tabKey }) { found.append(s) }
            } else { missing.append(w) }
        }
        return (found, missing)
    }

    static func noSessions(_ missing: [String]) -> String {
        "No session " + missing.map { "'\($0)'" }.joined(separator: ", ") + "."
    }

    /// `session move <id>… --to <project>`, or the older `<id> <project>`: the ids, and the project's name.
    func moveTargets(_ inv: Invocation) -> (ids: [String], target: String?) {
        if let to = inv.flags["to"] { return (inv.positional, to) }
        return (Array(inv.positional.dropLast()), inv.positional.count > 1 ? inv.positional.last : nil)
    }

    /// `view select` (DL-247): prints the selection, or sets, adds to, selects all of, or clears it in the list in front.
    func viewSelect(_ inv: Invocation, _ done: @escaping @MainActor (Reply) -> Void) {
        let all = fixture.sessions + (fixture.archivedSessions ?? [])
        func describe(_ keys: [String]) -> [(id: String, name: String)] {
            keys.map { k in let s = all.first { $0.tabKey == k }; return (s?.sessionId ?? k, s?.name ?? k) }
        }
        let list: String
        switch inv.flags["list"] {
        case "project"?:
            guard currentProject != nil else { return done(.fail("no project is open, so there is no project list")) }
            list = projectSelectionList
        case let l? where ["list", "action", "idle"].contains(l): list = l
        case let l?: return done(.fail("no list '\(l)': project | list | action | idle"))
        case nil: list = selectionListWithKeyboard ?? (currentProject != nil && !altitude.isAllProjects ? projectSelectionList : "list")
        }
        if inv.has("clear") {
            sessionSelection.clear()
            return done(.ok("Selection cleared."))
        }
        if inv.has("all") {
            selectAllSessions(list: list)
            let rows = describe(sessionSelection.keys)
            guard !rows.isEmpty else { return done(.fail("No session rows are showing in the \(list) list.")) }
            return done(.ok("Selected all \(rows.count) sessions in the \(list) list.", ["list": list, "sessions": rows.map { ["id": $0.id, "title": $0.name] }]))
        }
        if inv.positional.isEmpty {
            let rows = describe(sessionSelection.keys)
            let text = rows.isEmpty ? "Nothing is selected." : "\(rows.count) selected in the \(sessionSelection.list) list:\n" + rows.map { "  \($0.id.prefix(8))  \($0.name)" }.joined(separator: "\n")
            return done(.ok(text, ["list": sessionSelection.list, "sessions": rows.map { ["id": $0.id, "title": $0.name] }]))
        }
        let (found, missing) = sessionsNamed(inv.positional)
        guard !found.isEmpty else { return done(.fail(Self.noSessions(missing))) }
        sessionSelection.set(found.map(\.tabKey), list: list, adding: inv.has("add"))
        // One id, as before: its card in the action column or the peek.
        if found.count == 1, !inv.has("add"), let s = found.first { if peekOpen { peekSelection = s.id } else { selectedActionSession = s.id } }
        let rows = describe(sessionSelection.keys)
        let note = missing.isEmpty ? "" : " " + Self.noSessions(missing)
        done(.ok((found.count == 1 && rows.count == 1 ? "Selected \(found[0].name)." : "Selected \(rows.count) sessions in the \(list) list.") + note,
                 ["list": list, "sessions": rows.map { ["id": $0.id, "title": $0.name] }]))
    }

    func findSession(_ key: String, in project: String?) -> Fixture.Session? {
        let everything = fixture.sessions + (fixture.archivedSessions ?? [])
        let pool = project.map { p in everything.filter { $0.project == p } } ?? everything
        return pool.first { $0.sessionId == key } ?? pool.first { key.count >= 4 && ($0.sessionId?.hasPrefix(key) ?? false) }
            ?? pool.first { $0.name == key }
    }

    /// A path as the project sees it: relative to its folder. Accepts absolute paths inside it,
    /// `~` paths, and paths relative to the caller's folder.
    func relativePath(_ s: String, project: String?, cwd: String?) -> String? {
        guard let project, let folder = liveFolders[project] else { return nil }
        let expanded = (s as NSString).expandingTildeInPath
        let url: URL
        if expanded.hasPrefix("/") { url = URL(fileURLWithPath: expanded) }
        else if let cwd, let inside = relativePathIn(URL(fileURLWithPath: cwd), folder: folder) ?? (URL(fileURLWithPath: cwd).realPath == folder.realPath ? "" : nil) {
            url = folder.appending(path: inside.isEmpty ? expanded : inside + "/" + expanded)
        } else { url = folder.appending(path: expanded) }
        guard let r = relativePathIn(url, folder: folder), FileManager.default.fileExists(atPath: folder.appending(path: r).path) else { return nil }
        return r
    }

    func relativePathIn(_ url: URL, folder: URL) -> String? {
        let f = folder.realPath
        let u = url.realPath
        return u.hasPrefix(f + "/") ? String(u.dropFirst(f.count + 1)) : nil
    }

    /// A file anywhere Duo knows: in --project, the caller's project, the showing one, or any
    /// project for an absolute path.
    func locate(_ s: String, _ inv: Invocation, _ req: ControlRequest) -> (project: String, rel: String)? {
        let candidates = [inv.flags["project"], projectFor(cwd: req.cwd)?.name, currentProject?.name].compactMap { $0 }
        for p in candidates { if let r = relativePath(s, project: p, cwd: req.cwd) { return (p, r) } }
        let expanded = (s as NSString).expandingTildeInPath
        if expanded.hasPrefix("/"), let p = projectFor(cwd: (expanded as NSString).deletingLastPathComponent), let r = relativePath(expanded, project: p.name, cwd: nil) {
            return (p.name, r)
        }
        return nil
    }

    // MARK: Shapes

    func stateWord(_ s: SessionState) -> String {
        switch s { case .needsYou: "needs-you"; case .readyForReview: "review"; case .working: "working"; case .idle: "idle"; case .resolved: "resolved" }
    }

    /// A fork's parent session id and its kind (`branch` or `fork`), nil for an original (DL-228).
    func forkFacts(_ s: Fixture.Session) -> (parent: String, kind: String)? {
        guard let parent = s.forkParent ?? s.forkOf.flatMap({ n in fixture.sessions(inProject: s.project).first { $0.name == n }?.sessionId }) else { return nil }
        return (parent, s.fork ?? ForkSource.Kind.fork.rawValue)
    }

    func sessionJSON(_ s: Fixture.Session, sections: [String: String]? = nil) -> [String: Any] {
        var j: [String: Any] = ["title": s.name, "project": s.project, "state": stateWord(s.state)]
        j["kind"] = sessionKind(s).rawValue   // terminal | chat (DL-174)
        if let v = s.sessionId { j["id"] = v }
        if let v = s.wait { j["wait"] = v }
        if let v = s.question { j["question"] = v }
        if let v = s.options { j["options"] = v }
        if let v = s.summary { j["summary"] = v }
        j["running"] = terminals.existing(s.tabKey) != nil
        if let f = forkFacts(s) { j["forkOf"] = f.parent; j["fork"] = f.kind }   // DL-228
        if parkedTabs.contains(s.tabKey), terminals.existing(s.tabKey) == nil { j["parked"] = true }  // DL-156
        j["remoteControl"] = s.remoteControl ?? NSNull()  // the name it was started with (DL-128)
        if isKeepRunning(s.tabKey) { j["keepRunning"] = true }   // DL-192
        // DL-217, DL-218: where the project pane puts it, and the director's mark.
        if directorSlotInfo(project: s.project)?.sessionId == s.tabKey { j["director"] = true }
        if let section = sections?["\(s.project)/\(s.tabKey)"] { j["section"] = section; if section == "pinned" { j["pinned"] = true } }
        if terminals.existing(s.tabKey) != nil, !isShell(s.tabKey), let why = parkBlock(s.tabKey), why != .notRunning {
            j["parkable"] = false; j["parkBlock"] = why.why
        }
        return j
    }

    func projectJSON(_ p: Fixture.Project) -> [String: Any] {
        var j: [String: Any] = ["name": p.name, "goal": p.goal, "folder": liveFolders[p.name]?.path ?? p.path, "kind": p.isFolderOnly ? "folder" : p.isHome == true ? "home" : "project"]
        if let v = p.health { j["health"] = v }
        if let v = p.next { j["next"] = v }
        if let v = p.topic { j["topic"] = v }
        if p.isMissing { j["kind"] = "missing"; j["missing"] = p.missing ?? ""; if let t = p.movedTo { j["movedTo"] = t } }
        if let n = p.staleSessions { j["staleSessions"] = n; j["movedFrom"] = p.movedFrom ?? "" }
        return j
    }

    func statusReply() -> Reply {
        var j: [String: Any] = [:]
        var lines: [String] = []
        switch altitude {
        case .allProjects:
            j["view"] = "all-projects"
            let home = homeTab.flatMap { k in session(tabKey: k) }
            lines.append("All projects" + (home.map { ", Home on \($0.name)" } ?? ""))
            if let h = home { j["session"] = sessionJSON(h) }
        case .project(let p):
            j["view"] = "project"; j["project"] = p
            let s = consoleTab.flatMap { k in session(tabKey: k) }
            lines.append("Project \(p)" + (s.map { ", console on \($0.name)" } ?? ""))
            if let s { j["session"] = sessionJSON(s) }
            let tab = rightTab ?? "Project"
            j["rightTab"] = tab
            j["documents"] = openDocuments
            lines.append("Right pane: \(tab)" + (openDocuments.isEmpty ? "" : " (open: \(openDocuments.joined(separator: ", ")))"))
            if let v = visiblePage, v.picking { lines.append("Element picker on" + (v.picked.map { ": <\($0.label)> picked" } ?? "")) }
        }
        j["pane"] = activePane.rawValue
        lines.append("pane: \(activePane.rawValue)")
        let c = fixture.counts
        j["counts"] = ["needsYou": c.needsYou, "review": c.readyForReview, "working": c.working, "idle": c.idle]
        lines.append("\(c.needsYou) need you · \(c.readyForReview) to review · \(c.working) working · \(c.idle) idle")
        if core.models.count > 1 {   // the windows (DL-311): this reply describes window \(windowNumber)
            j["window"] = windowNumber
            j["windows"] = core.models.map(\.windowJSON)
            lines.append("window \(windowNumber) of \(core.models.count): " + core.models.map(\.windowLine).joined(separator: "; "))
        }
        return .ok(lines.joined(separator: "\n"), j)
    }

    /// Ends one session's process and moves its pane to the next tab (⌘W, `duo2 session close`).
    /// Resumes a tab parked since launch (DL-156); false if it wasn't parked or is already running.
    @discardableResult
    public func wakeParked(_ key: String) -> Bool {
        guard parkedTabs.contains(key), terminals.existing(key) == nil,
              let s = session(tabKey: key) else { return false }
        return terminal(project: s.project, session: key) != nil
    }

    public func closeSession(_ key: String) {
        let parked = parkedTabs.remove(key) != nil
        guard terminals.existing(key) != nil || parked else { return }
        let s = session(tabKey: key)
        let next = s.flatMap { TabOrder.neighbour(closing: key, in: consoleTabKeys(inProject: $0.project)) }
        if terminals.existing(key) != nil { terminals.close(key) }
        if s?.fork == ForkSource.Kind.fork.rawValue, s?.liveProcess == true { detachedForks.insert(key) }   // detach: the fork runs on (DL-227)
        chats.forget(key)
        if s != nil {
            if homeTab == key { homeTab = next }
            if consoleTab == key { consoleTab = next }
        }
        fixture = fixture
    }
}

private extension String {
    var nonEmptyOrNil: String? { isEmpty ? nil : self }
}
