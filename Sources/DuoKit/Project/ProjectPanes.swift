import SwiftUI
import DuoControl

// Inside a project (handoff §3.3). Targets: screens/project.html, flow-zoom-2.html, flow-zoom-3.html.

// MARK: - Left: sessions over files

struct ProjectSidebarPane: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let project = model.currentProject
        let sections = model.sidebarSections()
        let name = project?.name ?? ""
        let items = SidebarItem.items(sections, tasksShown: model.terminalsMode == .live || model.videoTasks,
                                      folded: { model.timeGroupFolded(project: name, $0) })
        let movers = model.sidebarMovers(sections)
        SidebarSplit {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let project {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(project.name).duoText(.title).lineLimit(1)
                            // A folder says what it is where a project shows its health and next step, as its tile does (DL-110).
                            Text(project.kind == "folder" ? (project.hasClaudeMD == true ? "Has CLAUDE.md · no project file" : "Folder · no project file")
                                 : [project.health, project.next].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                                .duoText(.body).foregroundStyle(DuoColor.text2).lineLimit(1)
                                .overlay { if model.videoDemoFolder != nil { Color.clear.allowsHitTesting(false).accessibilityElement().accessibilityLabel("Project line").accessibilityIdentifier("video.project.goal") } }   // anchors (scene 10): the header's line under the name
                        }
                        .padding(EdgeInsets(top: 14, leading: DuoSpace.panePadding, bottom: 4, trailing: DuoSpace.panePadding))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        // The project's heading opens the project itself: its Project tab (DL-60).
                        .onActivate { model.rightTab = "Project"; model.selectedFile = nil }  // action: view tab
                        .accessibilityLabel("\(project.name), open the project file")
                        .background { if model.videoDemoFolder != nil { Color.clear.allowsHitTesting(false).accessibilityElement().accessibilityLabel("Project header").accessibilityIdentifier("video.project.header") } }   // anchors (scene 10)
                        if project.isMissing { MissingNotice(project: project) }
                        else if project.kind == "folder", project.notNow != true { FolderNotice(project: project) }
                    }
                    // PINNED, NEEDS YOU, OPEN, TASKS (in play, Later), then OTHER SESSIONS in its time groups, then Archived (DL-217). One
                    // flat list, so a row keeps its identity when it changes section and travels there (DL-130):
                    // `rowMove`; a new row fades in (`rowIn`), a row that goes fades out (`rowOut`).
                    // Each item is opaque on the pane, and a row changing section travels above the rows
                    // it passes, so no text overprints mid-move.
                    ForEach(items) { item in
                        switch item.kind {
                        case .label(let section):
                            SectionLabel(text: section.title, count: section.sessionCount, needsYou: section.needsYou)
                                .padding(EdgeInsets(top: 12, leading: DuoSpace.panePadding, bottom: 4, trailing: DuoSpace.panePadding))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(WindowTint.pane)
                        case .pinnedHead(let count):
                            if let project { PinnedHeader(project: project.name, count: count) }
                        case .openHead(let count):
                            if let project { OpenHeader(project: project.name, count: count) }
                        case .laterFold(let section):
                            if let project { LaterFoldRow(project: project.name, section: section) }
                        case .tasksHead:
                            if let project { TasksHeader(project: project.name) }
                        case .tasksTail:
                            if let project { TasksTail(project: project.name) }
                        case .otherHead(let count):
                            if let project { OtherSessionsHeader(project: project.name, count: count) }
                        case .timeGroup(let section):
                            if let project { TimeGroupRow(project: project.name, section: section) }
                        case .row(let row, let indented):
                            SidebarRowView(row: row, indented: indented)
                                .background(WindowTint.pane)
                                .zIndex(movers.contains(row.id) ? 1 : 0)
                                .transition(.listRow)
                        }
                    }
                    .onChange(of: items.map(\.id), initial: true) { model.noteSidebar(sections) }
                    // What a ⇧-click ranges over, as drawn (DL-247).
                    let _ = model.noteSelectionOrder(model.projectSelectionList, model.sidebarOrder(items, project: name))
                    if let project { ArchivedSessionsFold(project: project.name) }
                    HStack(spacing: DuoSpace.gapButtonToButton) {
                        Button("+ New Claude Code session") { model.newSession() }.buttonStyle(.duo)
                    }
                    .padding(.horizontal, DuoSpace.panePadding)
                    .padding(.vertical, 14)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                // Everything under a row that moves goes with it, the buttons and folds too.
                .duoAnimation(.rowMove, value: items.map(\.id))
                // Another project is another list: it replaces this one at once, rather than its
                // rows fading in over these (DL-130).
                .id(project?.name)
            }
            // A click on the pane where no row is clears the selection (DL-247).
            .background { Color.clear.contentShape(Rectangle()).onTapGesture { model.clearSessionSelection() } }
            .onHover { model.hoverSidebar($0) }
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { model.sidebarWidth = $0 }
            .background { if model.videoDemoFolder != nil { Color.clear.allowsHitTesting(false).accessibilityElement().accessibilityLabel("Sessions").accessibilityIdentifier("video.sessions.list") } }   // anchors (scene 9)
            FileTreePane()
        }
        .foregroundStyle(DuoColor.text)
        .background(WindowTint.pane)
    }
}

/// How the sidebar shares its height between the sessions and the files (DL-219; Geoff,
/// 2026-10-17): each section's natural height is its content. If both fit, the files keep theirs
/// and the sessions take the rest; if one needs no more than half, it takes only that and the
/// other gets the rest; if both need more than half, each gets half and scrolls.
public enum SidebarHeights {
    public static func split(total: CGFloat, sessions: CGFloat, files: CGFloat) -> (sessions: CGFloat, files: CGFloat) {
        let half = total / 2
        if sessions + files <= total { return (total - files, files) }
        if sessions <= half { return (sessions, total - sessions) }
        if files <= half { return (total - files, files) }
        return (half, total - half)
    }
}

/// Two children, the sessions above the files, sized by `SidebarHeights`.
struct SidebarSplit: Layout {
    private func natural(_ subviews: Subviews, _ width: CGFloat?) -> (CGFloat, CGFloat) {
        let p = ProposedViewSize(width: width, height: nil)
        return (subviews[0].sizeThatFits(p).height, subviews[1].sizeThatFits(p).height)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let (s, f) = natural(subviews, proposal.width)
        return CGSize(width: proposal.width ?? 0, height: proposal.height ?? s + f)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let (sn, fn) = natural(subviews, bounds.width)
        let h = SidebarHeights.split(total: bounds.height, sessions: sn, files: fn)
        subviews[0].place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: h.sessions))
        subviews[1].place(at: CGPoint(x: bounds.minX, y: bounds.minY + h.sessions), anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: h.files))
    }
}

/// The session list flattened: section labels, headers, time groups and rows in one run, keyed so a
/// row is the same view in whichever section it sits (DL-130).
public struct SidebarItem: Identifiable {
    public enum Kind {
        case label(SidebarSection)
        /// PINNED: a section label with a + (Keep Running) on hover; the director's slot and the kept sessions follow.
        case pinnedHead(count: Int)
        /// OPEN: a section label with a + (New Claude Code session) on hover.
        case openHead(count: Int)
        /// TASKS (a section label with a + on hover); its rows are the task rows, `tasksTail` what follows them.
        case tasksHead, tasksTail
        /// Later: a fold row among the tasks, after those in play (DL-217).
        case laterFold(SidebarSection)
        /// OTHER SESSIONS, with its count (a section label with a + on hover).
        case otherHead(count: Int)
        /// A time group's fold row: Today, This week or Earlier.
        case timeGroup(SidebarSection)
        /// `indented`: a session in a time group, at the nested rows' inset.
        case row(SidebarRow, indented: Bool)
    }
    public let id: String
    public let kind: Kind

    static let timeGroups = ["today", "week", "earlier"]

    public static func items(_ sections: [SidebarSection], tasksShown: Bool, folded: (String) -> Bool) -> [SidebarItem] {
        func rows(_ s: SidebarSection, indented: Bool) -> [SidebarItem] {
            s.rows.map { SidebarItem(id: "row/\($0.id)", kind: .row($0, indented: indented)) }
        }
        var out: [SidebarItem] = []
        let byID = Dictionary(sections.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        if let pinned = byID["pinned"] {
            out.append(SidebarItem(id: "section/pinned", kind: .pinnedHead(count: pinned.sessionCount)))
            out += rows(pinned, indented: false)
        }
        if let needs = byID["needs"] {
            out.append(SidebarItem(id: "section/needs", kind: .label(needs)))
            out += rows(needs, indented: false)
        }
        if let open = byID["open"] {
            out.append(SidebarItem(id: "section/open", kind: .openHead(count: open.sessionCount)))
            out += rows(open, indented: false)
        }
        // TASKS is always there in a project (DL-172's New task row lives in it), empty or not.
        if tasksShown || byID["tasks"] != nil || byID["later"] != nil {
            out.append(SidebarItem(id: "section/tasks", kind: .tasksHead))
            if let tasks = byID["tasks"] { out += rows(tasks, indented: false) }
            if let later = byID["later"] {
                out.append(SidebarItem(id: "section/later", kind: .laterFold(later)))
                if !folded("later") { out += rows(later, indented: false) }
            }
            out.append(SidebarItem(id: "section/tasks-tail", kind: .tasksTail))
        }
        let groups = timeGroups.compactMap { byID[$0] }
        if !groups.isEmpty {
            out.append(SidebarItem(id: "section/other", kind: .otherHead(count: groups.reduce(0) { $0 + $1.sessionCount })))
            for g in groups {
                out.append(SidebarItem(id: "section/\(g.id)", kind: .timeGroup(g)))
                if !folded(g.id) { out += rows(g, indented: true) }
            }
        }
        return out
    }
}

extension SessionState {
    var sectionTitle: String {
        switch self {
        case .needsYou: "Needs you"
        case .readyForReview: "Ready for review"
        case .working: "Working"
        case .idle: "Idle"
        case .resolved: "Resolved"
        }
    }
}

/// One row: group (28), thread or session (26). Groups expand to their threads under a rule.
struct SidebarRowView: View {
    @Environment(AppModel.self) private var model
    let row: SidebarRow
    /// A session in a time group (DL-174): at the inset of a task's sessions, without the rule.
    var indented = false

    var body: some View {
        switch row.kind {
        case .older(let rows):
            let expanded = model.expandedGroups.contains(row.id)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: DuoSpace.gapRowItems) {
                    Chevron(direction: expanded ? .down : .right).frame(width: 10)
                    Text("\(row.name) · \(rows.count)").duoText(.body).foregroundStyle(DuoColor.text2)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 8 + DuoSpace.selectionInset)
                .frame(height: DuoMetric.rowGroup)
                .contentShape(Rectangle())
                .onActivate { withDuoAnimation(.fold) { if expanded { model.expandedGroups.remove(row.id) } else { model.expandedGroups.insert(row.id) } } }  // action: view group
                .accessibilityLabel(expanded ? "Hide \(row.name.lowercased()) sessions" : "Show \(rows.count) \(row.name.lowercased()) sessions")
                if expanded { ForEach(rows) { r in SidebarMemberRow(row: r, nested: false) }.transition(.foldRows) }
            }
        case .group(let threads, let count):
            let expanded = model.expandedGroups.contains(row.name)
            let selected = model.selectedSidebarItem == row.name
            // A task row under the pointer (DL-132 a, standins2-handoff q46-hover): the selected fill,
            // its status kept whole and the + after it; the name gives way instead.
            let hovered = row.task.map { task in model.terminalsMode == .live && model.currentProject.map { model.hoveredTaskRow == TaskRowHover.key(project: $0.name, path: task) } == true } ?? false
            // A done task keeps DL-130's look while it's listed: checked box, grey, struck through (DL-187).
            let taskDone = row.task.flatMap { t in model.currentProject.flatMap { model.summary(ofTask: t, in: $0.name) } }.map(model.isDone) ?? false
            let taskSlug = row.task.map { ($0 as NSString).deletingPathExtension.components(separatedBy: "/").last ?? $0 }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: DuoSpace.gapRowItems) {
                    Chevron(direction: expanded ? .down : .right).frame(width: 10)
                        .contentShape(Rectangle())
                        .onActivate {  // action: view group
                            withDuoAnimation(.fold) { if expanded { model.expandedGroups.remove(row.name) } else { model.expandedGroups.insert(row.name) } }
                        }
                        .accessibilityLabel(expanded ? "Collapse" : "Expand")
                    // A task or group has no kind: the hand while one of its sessions needs you, else nothing (DL-174).
                    Group { if SessionGlyph.taskMark(row.state) { SessionGlyph(kind: .terminal, state: .needsYou) } else { Color.clear } }
                        .frame(width: DuoMetric.glyph, height: DuoMetric.glyph)
                    // A task leads with its box and reads "status · n"; a group keeps its pill (DL-100).
                    if row.task != nil { TaskBox(color: taskDone ? DuoColor.text2 : DuoColor.text, checked: taskDone) }
                    Text(row.name).duoText(.bodyEmphasis).strikethrough(taskDone).foregroundStyle(taskDone ? DuoColor.text2 : DuoColor.text).lineLimit(1).layoutPriority(1)   // the name keeps its room; status gives way, except under the pointer (fixed below)
                    if let task = row.task {
                        let st = model.fixture.tasks?.first(where: { $0.path == task && $0.project == model.currentProject?.name })?.status ?? "open"
                        Text(row.age ?? (st == "open" ? "\(count) session\(count == 1 ? "" : "s")" : "\(st.replacingOccurrences(of: "-", with: " ")) · \(count)"))
                            .duoText(.body).foregroundStyle(DuoColor.text2).lineLimit(1)
                            .fixedSize(horizontal: hovered, vertical: false).layoutPriority(hovered ? 0 : -1)
                    } else {
                        CountPill(text: "group · \(count)", emphasised: true)
                    }
                    Spacer(minLength: 8)
                    if hovered, let task = row.task, let project = model.currentProject?.name {
                        // On hover, the + after the status (DL-112, DL-132 a).
                        NewSessionInTaskButton(project: project, path: task)
                    } else {
                        // A task row has no wait of its own: its sessions show theirs (S2-1).
                        WaitLabel(text: row.task == nil ? row.wait : nil)
                    }
                }
                .padding(.horizontal, 8)
                .frame(height: DuoMetric.rowGroup)
                .background {
                    if selected || hovered { RoundedRectangle(cornerRadius: DuoMetric.radiusSelection).fill(DuoColor.selected) }
                }
                .padding(.horizontal, DuoSpace.selectionInset)
                .contentShape(Rectangle())
                .onActivate {  // action: view tab
                    model.selectedSidebarItem = row.name
                    // A task row opens its note; a group row its group tab.
                    if let task = row.task { model.openDocument(task) } else { model.rightTab = row.name }
                }
                .modifier(GroupRowMenu(name: row.name, task: row.task))
                .modifier(TaskRowHover(key: row.task.map { TaskRowHover.key(project: model.currentProject?.name ?? "", path: $0) } ?? ""))
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(row.name), \(row.task == nil ? "group" : "task") of \(count), \(row.state.spokenName)")
                .accessibilityIdentifier(row.task.map { "video.task.\(($0 as NSString).deletingPathExtension.components(separatedBy: "/").last ?? $0)" } ?? "")   // anchors: the video cursor's target
                .accessibilityAddTraits(selected ? .isSelected : [])
                .overlay(alignment: .leading) {   // anchors (scene 10): the disclosure arrow's 18 pt box, centred on the chevron; a sibling so the row keeps its own name
                    if model.videoDemoFolder != nil, let taskSlug {
                        Color.clear.frame(width: 18, height: DuoMetric.rowGroup).allowsHitTesting(false)
                            .padding(.leading, DuoSpace.selectionInset + 8 - 4)
                            .accessibilityElement().accessibilityLabel(expanded ? "Collapse" : "Expand")
                            .accessibilityIdentifier("video.task.\(taskSlug).disclosure")
                    }
                }

                if expanded {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(threads) { t in SidebarMemberRow(row: t, nested: true) }
                    }
                    .overlay(alignment: .leading) {
                        DuoColor.controlEdge.frame(width: DuoMetric.borderEmphasis)
                    }
                    .padding(.leading, DuoSpace.threadRuleX)
                    .transition(.foldRows)
                }
            }
            .padding(.leading, indented ? DuoSpace.threadRuleX : 0)   // a group in a time group (DL-174)
            .background {   // anchors (scene 10): the task's row with its session rows, as far as they show
                if model.videoDemoFolder != nil, let taskSlug {
                    Color.clear.allowsHitTesting(false).accessibilityElement().accessibilityLabel("Task group").accessibilityIdentifier("video.task.\(taskSlug).group")
                }
            }
        case .taskLine:
            if let project = model.currentProject?.name, let t = model.summary(ofTask: row.task ?? "", in: project) {
                TaskLine(task: t, showsProject: false, headerColumns: true, age: row.age)
            }
        case .thread(let n, let members):
            ThreadRows(row: row, count: n, members: members, nested: indented)
                .padding(.leading, indented ? DuoSpace.threadRuleX : 0)
        case .session:
            if let slot = row.slot {
                DirectorSlotRow(row: row, slot: slot)
            } else {
                // In a time group (DL-174) the row sits at the inset of a task's sessions, without the rule.
                SidebarLeafRow(row: row, nested: indented).padding(.leading, indented ? DuoSpace.threadRuleX : 0)
            }
        }
    }
}

/// A thread (DL-228): folded, the original's name with the most urgent member's glyph and wait; open, the original
/// first with the chevron down, and its forks under the thread rule. A click on the row opens the original, the
/// chevron folds the thread (`duo2 view group ‹original id› expand|collapse`).
struct ThreadRows: View {
    @Environment(AppModel.self) private var model
    let row: SidebarRow
    let count: Int
    let members: [SidebarRow]
    /// In a task or a time group: the thread sits one rule deeper (the inner rule at x 37, DL-228).
    let nested: Bool

    var body: some View {
        let open = model.expandedGroups.contains(row.id)
        if open, let first = members.first {
            // The rule sits where the original's glyph does, less the row's own inset: forks line up under the original.
            let ruleX = nested ? 16 : DuoSpace.threadRuleX
            let glyphX = nested ? 11 + DuoMetric.borderEmphasis + 10 + DuoSpace.gapRowItems : DuoSpace.panePadding + 10 + DuoSpace.gapRowItems
            VStack(alignment: .leading, spacing: 0) {
                SidebarLeafRow(row: first, nested: nested, thread: ThreadHead(foldKey: row.id, open: true, count: count))
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(members.dropFirst()) { m in SidebarLeafRow(row: m, nested: true, leading: glyphX - ruleX) }
                }
                .overlay(alignment: .leading) { DuoColor.controlEdge.frame(width: DuoMetric.borderEmphasis) }
                .padding(.leading, ruleX)
                .transition(.foldRows)
            }
        } else {
            SidebarLeafRow(row: row, nested: nested, thread: ThreadHead(foldKey: row.id, open: false, count: count))
        }
    }
}

/// A row inside a fold or a task: a thread opens as one, anything else is a plain session row.
struct SidebarMemberRow: View {
    let row: SidebarRow
    let nested: Bool
    var body: some View {
        if case .thread(let n, let members) = row.kind { ThreadRows(row: row, count: n, members: members, nested: nested) }
        else { SidebarLeafRow(row: row, nested: nested) }
    }
}

/// What makes a row the head of a thread.
struct ThreadHead {
    let foldKey: String
    let open: Bool
    let count: Int
}

/// A thread or session row, 26 high: chevron (threads) or a 10 pt spacer, glyph, name, pill, wait.
struct SidebarLeafRow: View {
    @Environment(AppModel.self) private var model
    let row: SidebarRow
    let nested: Bool
    /// Set on a thread's first row (DL-228): the chevron and, folded, the count.
    var thread: ThreadHead? = nil
    /// A fork under its thread's rule: no chevron place, and this far from the rule.
    var leading: CGFloat? = nil

    var body: some View {
        let kind = model.sessionKind(key: row.sessionKey, project: model.currentProject?.name ?? "")
        // The row's own tab, not the thread's most urgent member's: a folded thread is the original's row.
        HStack(alignment: row.showsOrigin ? .top : .center, spacing: DuoSpace.gapRowItems) {
            if let thread {
                Chevron(direction: thread.open ? .down : .right)
                    .frame(width: 10, height: 10)
                    .frame(width: 18, height: DuoMetric.rowSession).padding(.horizontal, -4)   // a bigger target than the mark
                    .contentShape(Rectangle())
                    .onActivate { withDuoAnimation(.fold) { if thread.open { model.expandedGroups.remove(thread.foldKey) } else { model.expandedGroups.insert(thread.foldKey) } } }  // action: view group
                    .accessibilityLabel(thread.open ? "Fold thread" : "Open thread")
            } else if leading == nil {
                Color.clear.frame(width: 10, height: 10)
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: DuoSpace.gapRowItems) {
                    SessionGlyph(kind: kind, state: row.state)
                    Text(row.name).duoText(.body).lineLimit(1)
                    if row.pinned { KeepRunningPin(color: DuoColor.text2) }   // PINNED's rows (DL-217)
                    if let thread, !thread.open { CountPill(text: "thread · \(thread.count)", emphasised: false) }
                    Spacer(minLength: 8)
                    // Open in Duo (DL-91): say what it's doing rather than how long ago.
                    WaitLabel(text: row.state.waitText(row.wait, open: model.hasOpenTerminal(row.sessionKey)))
                }
                .frame(height: row.showsOrigin ? 20 : DuoMetric.rowSession)
                .padding(.top, row.showsOrigin ? 3 : 0)
                // The second line (DL-228, board 05): "Fork of ‹original›" in text2, 12 on a 16 line.
                if row.showsOrigin, let of = row.forkOf {
                    Text("Fork of \(of)").font(.system(size: DuoTextStyle.control.spec.size)).foregroundStyle(DuoColor.text2).lineLimit(1)
                        .padding(.leading, DuoMetric.glyph + DuoSpace.gapRowItems).frame(height: 16, alignment: .leading)
                        .padding(.bottom, 3)
                }
            }
        }
        // Nested rows sit 11 pt from the group's rule (which is 1.5 wide at x 21).
        .padding(.leading, leading ?? (nested ? 11 + DuoMetric.borderEmphasis : DuoSpace.panePadding))
        .padding(.trailing, DuoSpace.panePadding)
        .frame(height: row.showsOrigin ? 42 : DuoMetric.rowSession, alignment: .top)
        // A terminal is open for it in Duo (ENH-7). Selected with others, the selection's fill wins and joins its
        // neighbours' (DL-247, board 01 A).
        .background {
            // Inset and rounded, as the boards draw it (sidebar-hierarchy-handoff, session-glyphs-handoff 04).
            let run = model.selectionRun(row.sessionKey, list: model.projectSelectionList)
            if run != .none {
                SelectionRunFill(run: run).padding(.horizontal, DuoSpace.selectionInset)
            } else if model.hasOpenTerminal(row.sessionKey) {
                RoundedRectangle(cornerRadius: DuoMetric.radiusSelection).fill(DuoColor.activeTint).padding(.horizontal, DuoSpace.selectionInset)
            }
        }
        .contentShape(Rectangle())
        // A plain click opens it; ⇧ and ⌘ select and never open or resume (DL-247).
        .onActivate { model.sessionRowClicked(row.sessionKey, list: model.projectSelectionList) { model.openConsoleTab(row.sessionKey) } }  // action: session open, view select
        .modifier(SessionOrganizeMenu(sessionKey: row.sessionKey))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(rowLabel(kind))
        .accessibilityAddTraits(model.selectionRun(row.sessionKey, list: model.projectSelectionList) != .none ? .isSelected : [])
        .accessibilityIdentifier("video.session.\(row.name)")   // anchors: the video cursor's target
        .overlay {   // anchors: the row a context menu is open on
            if model.contextMenuSession == row.sessionKey { Color.clear.allowsHitTesting(false).accessibilityElement().accessibilityLabel("Context menu row").accessibilityIdentifier("video.menu.row") }
        }
    }
}

extension SidebarLeafRow {
    /// "Pricing research, terminal session, at prompt, thread of 2, expanded" and "Pricing research (Branch), fork of
    /// Pricing research, terminal session, working" (DL-228).
    func rowLabel(_ kind: ChatViewMode) -> String {
        let waiting = row.wait.map { ", waiting \($0)" } ?? ""
        if let thread { return "\(row.name), \(SessionGlyph.spokenKind(kind)), \(row.state.spokenName)\(waiting), thread of \(thread.count), \(thread.open ? "expanded" : "folded")" }
        if row.isFork, let of = row.forkOf { return "\(row.name), fork of \(of), \(SessionGlyph.spokenKind(kind)), \(row.state.spokenName)\(waiting)" }
        return "\(row.name), \(SessionGlyph.spokenKind(kind)), \(row.state.spokenName)\(waiting)"
    }
}

/// `group · n` and `thread · n` (handoff §5 `CountPill`).
struct CountPill: View {
    let text: String
    let emphasised: Bool

    var body: some View {
        Text(text)
            .duoText(.pill)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 7 + DuoMetric.borderHairline)
            .padding(.vertical, DuoMetric.borderHairline)
            .background(Capsule().fill(emphasised ? DuoColor.pane : Color.clear))
            .overlay(Capsule().strokeBorder(emphasised ? DuoColor.controlEdge : DuoColor.rule, lineWidth: DuoMetric.borderHairline))
    }
}

/// Files, pinned to the bottom of the left pane under a 2 pt rule: a tree rooted in the
/// project's folder (handoff §3.3). Fixture mode lists the fixture's files; Phase E reads the
/// real folder.
struct FileTreePane: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let project = model.currentProject
        let files = project.flatMap { model.fixture.projectFiles[$0.name] } ?? []
        let tree = FileNode.tree(from: files)
        VStack(alignment: .leading, spacing: 0) {
            DuoColor.controlEdge.frame(height: DuoMetric.borderFilesDivider)
            ScrollViewReader { proxy in
            ScrollView {
            VStack(alignment: .leading, spacing: 0) {
            let repo = model.currentRepo
            if let o = model.issueOffer, o.project == project?.name {
                IssueOfferView(offer: o).padding(.horizontal, DuoSpace.panePadding).padding(.top, 8)
            }
            if let n = model.repoNotice {
                RepoNoticeView(notice: n).padding(.horizontal, DuoSpace.panePadding).padding(.top, 8)
            }
            let folded = model.isFilesFolded
            HStack(spacing: DuoSpace.gapRowItems) {
                // DL-339 (ENH-344): a stand-in on the session groups' chevron, until a board marks it (Q-522).
                if model.terminalsMode == .live { Chevron(direction: folded ? .right : .down).frame(width: 10) }
                SectionLabel(text: "Files")
                Spacer(minLength: 8)
                // The repo state (B, DL-149; any repo project, DL-157): the branch at the right.
                if let repo { RepoBranchLabel(view: repo) }
            }
            .padding(EdgeInsets(top: 12, leading: DuoSpace.panePadding, bottom: folded ? 10 : 0, trailing: DuoSpace.panePadding))
            .contentShape(Rectangle())
            .onActivate { if model.terminalsMode == .live { withDuoAnimation(.fold) { model.setFilesFolded(!folded) } } }   // action: view files
            .accessibilityLabel(folded ? "Show Files" : "Hide Files")
            if !folded {
            if let repo {
                RepoFactLine(view: repo)
                    .padding(.horizontal, DuoSpace.panePadding)
            }
            // The root path row (Q-162): right-click for Reveal in Finder and Copy Path; click goes up a folder (live).
            let browsing = model.browsingFolder
            Text(browsing?.path ?? project?.path ?? "")
                .duoText(.monoPath)
                .foregroundStyle(DuoColor.text2)
                .lineLimit(1)
                .padding(EdgeInsets(top: 0, leading: DuoSpace.panePadding, bottom: 6, trailing: DuoSpace.panePadding))
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .help(model.terminalsMode == .live ? "Click to show the parent folder" : "")
                .onActivate { if model.terminalsMode == .live { withDuoAnimation(.fold) { _ = model.browseUp() } } }   // action: files browse
                .modifier(LiveContextMenu { RootPathMenu() })
            if let browsing {
                BrowseTree(root: browsing)
            } else {
                ForEach(tree) { node in FileRow(node: node, depth: 0) }
            }
            }
            }
            .padding(.bottom, 12)
            }
            // A reveal, or a file picked another way (a link, a tab, duo2), brings its row into view
            // once the listing has been laid out: the least scroll that shows it (BUG-053, F-340).
            .onChange(of: model.treeRevealTick) { scrollToSelection(proxy) }
            .onChange(of: model.selectedFile) { scrollToSelection(proxy) }
            }
        }
        .background { if model.videoDemoFolder != nil { Color.clear.allowsHitTesting(false).accessibilityElement().accessibilityLabel("Files").accessibilityIdentifier("video.files.tree") } }   // anchors (scene 9)
        .contentShape(Rectangle())
        .modifier(LiveContextMenu { NewItemsMenu(near: nil) })
        // Files dropped on the empty area go to the project root (DL-117).
        .background {
            if model.treeDropTarget == "" { DropHighlight(radius: DuoMetric.radiusCard).padding(.horizontal, DuoSpace.selectionInset).padding(.top, DuoMetric.borderFilesDivider + 4) }
        }
        // A drop target lights up (`dropIn`, DL-130).
        .duoAnimation(.dropIn, value: model.treeDropTarget == "")
        .modifier(TakesFileDrops(target: ""))
    }
}

extension FileTreePane {
    @MainActor func scrollToSelection(_ proxy: ScrollViewProxy) {
        guard let path = model.selectedFile else { return }
        DispatchQueue.main.async { proxy.scrollTo(FileTreeRow.id(path)) }
    }
}

enum FileTreeRow {
    static func id(_ path: String) -> String { "filetree:" + path }
}

/// The root path row's menu: Reveal in Finder and Copy Path as a folder's has, plus the way up
/// and back (Q-162; DL-106's browsing up).
struct RootPathMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let shown = model.browsingFolder ?? model.projectFolder
        Button("Reveal in Finder") { shown.map { FileActions.reveal($0) } }   // action: file reveal
        Divider()
        Button("Copy Path") { shown.map { FileActions.copy($0.path) } }   // action: file path
        if model.terminalsMode == .live {
            Divider()
            Button("Show Parent Folder") { _ = model.browseUp() }   // action: files browse
            if model.browsingFolder != nil { Button("Back to Project Folder") { model.browseBack() } }   // action: files browse
        }
    }
}

/// The tree above the project's folder (Q-162): read-only rows listed from disk, each a folder
/// to open or a file to open as a tab; their menu is the outside-file one (no move, rename or trash).
struct BrowseTree: View {
    @Environment(AppModel.self) private var model
    let root: URL

    var body: some View {
        let tree = FileNode.tree(from: model.browseListing())
        if let own = model.projectFolder {
            Text("← Back to \(own.lastPathComponent)/")
                .duoText(.mono)
                .foregroundStyle(DuoColor.text2)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: DuoMetric.rowFile)
                .padding(.horizontal, DuoSpace.selectionInset)
                .contentShape(Rectangle())
                .onActivate { withDuoAnimation(.fold) { model.browseBack() } }   // action: files browse
        }
        ForEach(tree) { node in BrowseRow(node: node, root: root, depth: 0) }
    }
}

struct BrowseRow: View {
    @Environment(AppModel.self) private var model
    let node: FileNode
    let root: URL
    let depth: Int

    var body: some View {
        let url = root.appending(path: node.path)
        let isFolder = node.children != nil
        let open = isFolder && (model.browseExpanded[model.currentProject?.name ?? ""]?.contains(node.path) ?? false)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: isFolder ? DuoSpace.gapGlyphToLabel : DuoSpace.gapRowItems) {
                if isFolder { Chevron(direction: open ? .down : .right) }
                Text(isFolder ? "\(node.name)/" : node.name)
                    .duoText(.mono)
                    .foregroundStyle(node.name.hasPrefix(".") ? DuoColor.text2 : DuoColor.text)
                    .lineLimit(1)
            }
            .padding(.leading, CGFloat(depth) * (26 - 8))
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: DuoMetric.rowFile)
            .background { if !isFolder, model.selectedFile == model.tabKey(for: url) { RoundedRectangle(cornerRadius: DuoMetric.radiusSelection).fill(DuoColor.selected) } }
            .padding(.horizontal, DuoSpace.selectionInset)
            .contentShape(Rectangle())
            .onActivate { if isFolder { withDuoAnimation(.fold) { model.toggleBrowseFolder(node.path) } } else { model.selectFile(model.tabKey(for: url)) } }   // not an action: a click selects a file or folds a folder; opening is a double click or Return (`duo2 doc open`)
            .simultaneousGesture(TapGesture(count: 2).onEnded { if !isFolder { model.openBrowsed(url) } })   // opens: doc open
            .modifier(LiveContextMenu { FileMenu(path: AppModel.outsideFilePrefix + url.standardizedFileURL.path, isFolder: isFolder, onTab: false) })
            .accessibilityElement(children: .combine)
            if let children = node.children, open {
                ForEach(children) { c in BrowseRow(node: c, root: root, depth: depth + 1) }.transition(.foldRows)
            }
        }
    }
}

struct FileNode: Identifiable, Equatable {
    var name: String
    var path: String
    var children: [FileNode]?
    var id: String { path }

    /// A tree from relative paths, folders first, then files, each alphabetical.
    static func tree(from paths: [String]) -> [FileNode] {
        var root: [FileNode] = []
        for path in paths {
            var parts = path.split(separator: "/").map(String.init)
            if path.hasSuffix("/"), let last = parts.popLast() { parts.append(last + "/") }
            insert(parts, prefix: "", into: &root)
        }
        return sorted(root)
    }

    private static func insert(_ parts: [String], prefix: String, into nodes: inout [FileNode]) {
        guard let head = parts.first else { return }
        let path = prefix.isEmpty ? head : "\(prefix)/\(head)"
        // "folder/" (live snapshot) is a folder, even an empty one.
        if parts.count == 1, head.hasSuffix("/") {
            let name = String(head.dropLast()), folderPath = String(path.dropLast())
            if !nodes.contains(where: { $0.name == name && $0.children != nil }) {
                nodes.append(FileNode(name: name, path: folderPath, children: []))
            }
            return
        }
        if parts.count == 1 {
            nodes.append(FileNode(name: head, path: path, children: nil))
            return
        }
        if let i = nodes.firstIndex(where: { $0.name == head && $0.children != nil }) {
            insert(Array(parts.dropFirst()), prefix: path, into: &nodes[i].children!)
        } else {
            var folder = FileNode(name: head, path: path, children: [])
            insert(Array(parts.dropFirst()), prefix: path, into: &folder.children!)
            nodes.append(folder)
        }
    }

    private static func sorted(_ nodes: [FileNode]) -> [FileNode] {
        nodes.map { n in var n = n; n.children = n.children.map(sorted); return n }
            .sorted { a, b in
                (a.children == nil) != (b.children == nil)
                    ? a.children == nil   // the target lists _PROJECT.md before docs/
                    : a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
    }
}

struct FileRow: View {
    @Environment(AppModel.self) private var model
    let node: FileNode
    let depth: Int

    var body: some View {
        let selected = model.selectedFile == node.path
        let edited = model.fixture.focusDocument.path == node.path
        // changed / new / conflict (DL-149; Duo's files too, DL-259), where "edited by Claude" sits.
        let mark = edited ? "edited by Claude" : model.currentRepo?.marks[node.children == nil ? node.path : node.path + "/"]
        VStack(alignment: .leading, spacing: 0) {
            let open = node.children != nil && model.isFolderOpen(node.path)
            HStack(spacing: node.children == nil ? DuoSpace.gapRowItems : DuoSpace.gapGlyphToLabel) {
                if node.children != nil { Chevron(direction: open ? .down : .right) }
                if model.renamingPath == node.path {
                    InlineNameField(name: node.name) { new in
                        if let new { model.commitRename(node.path, to: new) } else { model.renamingPath = nil }
                    }
                    .frame(height: 18)
                } else {
                    Text(node.children == nil ? node.name : "\(node.name)/")
                        .duoText(selected ? .monoActiveTab : .mono)
                        // Hidden files, when shown, are quieter (DL-105).
                        .foregroundStyle(node.path.split(separator: "/").contains { $0.hasPrefix(".") } ? DuoColor.text2 : DuoColor.text)
                        .lineLimit(1)
                }
                if let mark {
                    Spacer(minLength: 8)
                    // git's marks are 11 pt mono (github-handoff 04-status B); "edited by Claude" stays as built.
                    Text(mark).font(edited ? .system(size: DuoTextStyle.control.spec.size) : Font(NSFont.monospacedSystemFont(ofSize: DuoTextStyle.pill.spec.size, weight: .regular))).lineHeight(.exact(points: 20)).offset(y: 2)
                        .foregroundStyle(DuoColor.text2).fixedSize()
                }
            }
            // Nested rows: text at 26 pt inside the 8 pt selection inset, as the target draws them.
            .padding(.leading, CGFloat(depth) * (26 - 8))
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: DuoMetric.rowFile)
            .background {
                if node.children != nil && model.treeDropTarget == node.path { DropHighlight() }
                else if selected { RoundedRectangle(cornerRadius: DuoMetric.radiusSelection).fill(DuoColor.selected) }
            }
            .duoAnimation(.dropIn, value: model.treeDropTarget == node.path)   // the drop target lights up (DL-130)
            .padding(.horizontal, DuoSpace.selectionInset)
            .contentShape(Rectangle())
            .id(FileTreeRow.id(node.path))   // revealInTree scrolls to it (BUG-053)
            .onActivate { if node.children == nil { model.selectFile(node.path) } else { withDuoAnimation(.fold) { model.toggleFolder(node.path) } } }  // not an action: a click selects a file or folds a folder; opening is a double click or Return (`duo2 doc open`)
            .simultaneousGesture(TapGesture(count: 2).onEnded { if node.children == nil { model.openDocument(node.path) } })   // opens: doc open
            .modifier(LiveContextMenu { FileMenu(path: node.path, isFolder: node.children != nil, onTab: false) })
            // Drag the file out (a terminal types its path); drop files on a folder, or on a file for its folder (DL-117).
            .modifier(DragsFile(path: node.path, name: node.name))
            .modifier(TakesFileDrops(target: node.children != nil ? node.path : (node.path as NSString).deletingLastPathComponent))
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .overlay { if model.videoDemoFolder != nil, node.children != nil { Color.clear.allowsHitTesting(false).accessibilityElement().accessibilityLabel("Folder \(node.name)").accessibilityIdentifier("video.files.folder.\(node.path)") } }   // anchors (scene 9)
            if let children = node.children, open {
                ForEach(children) { c in FileRow(node: c, depth: depth + 1) }.transition(.foldRows)
            }
        }
    }
}

// MARK: - Middle: console

/// The console: a tab per open session in this project, over the terminal (Phase D).
struct ConsolePane: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            ConsoleTabStrip(project: model.currentProject?.name)
            // Under the thin light strip over chat, the light chrome's rule (DL-136).
            if model.consoleShowsChat { DuoColor.rule.frame(height: DuoMetric.borderHairline) } else { ConsoleRule() }
            let _ = model.endedRevision
            if let ended = model.fixtureEnded, model.consoleTab == ended.key {
                Color.clear
                ConsoleEndedBar(key: ended.key, message: ended.message)
            } else if let tab = model.consoleTab, model.fixtureChats[tab] == nil, let t = model.fixtureTerminals[tab] {
                // The intro video's demo (VideoTargets): a terminal showing a recorded screen, with no process behind it.
                TerminalSlot(session: t)
                TrustBar(key: t.key)
            } else if let tab = model.consoleTab, let chat = model.fixtureChats[tab] {
                // Fixture mode: a chat-mode target (ChatTargets), drawn from recorded hooks and screens.
                ConsoleChatBody(chat: chat, terminal: model.fixtureTerminals[tab])   // the video demo: terminal mode shows the recorded screen
                if !chat.showsChat { TrustBar(key: chat.key) }
            } else if let project = model.currentProject, let tab = model.consoleTab, model.fixtureConsole == nil,
               let t = model.terminal(project: project.name, session: tab), !t.missingClaude {
                if let chat = model.chats.existing(t.key) {
                    ConsoleChatBody(chat: chat, terminal: t)
                } else {
                    TerminalSlot(session: t, shown: !model.altitude.isAllProjects)
                }
                if t.ended != nil { ConsoleEndedBar(session: t, name: model.consoleTitle(t.key)) }
                else if model.chats.existing(t.key)?.showsChat != true { TrustBar(key: t.key) }   // chat's own bar sits over its composer
                Color.clear.frame(height: 0).task(id: t.key) { model.attachChat(t) }
            } else if let project = model.currentProject, model.terminalsMode == .live || model.fixtureConsole != nil,
                      let empty = model.consoleEmpty(project: project.name) {
                ConsoleMessage(state: empty)
            } else {
                Color.clear
            }
        }
        .background(DuoColor.console)
    }
}

// MARK: - Right: Project · group pages · documents

struct RightPane: View {
    @Environment(AppModel.self) private var model
    static let tabSpace = "duo.tabs.right"

    var body: some View {
        let tabs = rightTabs
        VStack(alignment: .leading, spacing: 0) {
            // Spacing is laid out by hand so a document tab's × (DL-126) sits in the gap before its
            // title: the gap is the 1 left over, the × box and the 1 before the title.
            let pinnedTabs = Array(tabs.prefix { $0.id == "Project" || (!$0.isDocument && $0.id != ReadOnlySession.tabKey) })
            let scrolling = Array(tabs.dropFirst(pinnedTabs.count))
            let scrollKeys = scrolling.map(\.id)
            ScrollingTabStrip(
                pane: .right, space: Self.tabSpace, keys: scrollKeys, selected: model.rightTab,
                ground: DuoColor.pane, groundRole: .pane, rule: DuoColor.rule, dim: DuoColor.text2, font: .body, dot: DuoColor.needsYou,
                rows: { scrolling.map { TabMenuRow(key: $0.id, title: $0.title, state: nil, isShell: false, selected: $0.id == model.rightTab) } },
                glyphs: false,
                choose: { id in model.rightTab = id; if tabs.first(where: { $0.id == id })?.isDocument == true { model.selectedFile = id } },  // action: view tab
                height: DuoMetric.tabStripHeight,
                pinned: {
                    HStack(spacing: 0) {
                        ForEach(Array(pinnedTabs.enumerated()), id: \.element.id) { i, tab in tabView(tab, at: i, of: tabs, scrollKeys: scrollKeys) }
                    }
                },
                tabs: {
                    HStack(spacing: 0) {
                        ForEach(Array(scrolling.enumerated()), id: \.element.id) { i, tab in tabView(tab, at: pinnedTabs.count + i, of: tabs, scrollKeys: scrollKeys) }
                    }
                    .duoAnimation(.tabMove, value: scrollKeys)
                },
                plus: {
                    HStack(spacing: 0) {
                    // New Markdown file, the same treatment as the console's + (DL-61).
                    if model.terminalsMode == .live, model.projectFolder != nil {
                        Text("+").duoText(.body).foregroundStyle(DuoColor.text2)
                            .padding(.leading, tabs.isEmpty ? 0 : DuoSpace.gapPaneTabs)
                            .onActivate { model.newMarkdownFile(near: model.selectedFile) }  // action: file new
                            // Right-click + for the other new tabs (ENH-8).
                            .contextMenu {
                                Button("New Markdown File") { model.newMarkdownFile(near: model.selectedFile) }
                                Button("New Browser Tab") { model.newBrowserTab() }
                            }
                            .accessibilityLabel("New Markdown file")
                            .background(WindowTint.pane)
                    }
                    }
                },
                edge: { EmptyView() })
            .overlay(alignment: .topLeading) {
                // The dragged tab, lifted under the pointer (tabs-drag).
                if let drag = model.tabDrag, drag.pane == .right, let tab = tabs.first(where: { $0.id == drag.key }) {
                    let active = tab.id == model.rightTab
                    TabDragGhost(drag: model.stripDrag(drag), onConsole: false) {
                        Text(ConsoleTabStrip.short(tab.title)).duoText(active ? .bodyEmphasis : .body)
                            .foregroundStyle(active ? DuoColor.text : DuoColor.text2).lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 20)
            .frame(height: DuoMetric.tabStripHeight)
            .id(model.currentProject?.name)   // another project's tabs replace these at once
            DuoColor.rule.frame(height: 1)
            if let id = model.rightTab, let web = model.webTabs[id] {
                // A browser tab (Phase K, ENH-8): allowed sites in Duo, the rest in the browser (DL-3).
                ZStack(alignment: .bottom) {
                    BrowserTabView(tab: web)
                    PickerBar()
                }
            } else if model.rightTab == ReadOnlySession.tabKey, let ro = model.readOnlySession {
                ReadOnlySessionView(session: ro)
            } else if let path = model.rightTab, model.splitTab(path) != nil, let file = model.liveFile(path) {
                // A split tab (DL-275): the source and its preview, two sides of one tab.
                SplitBody(path: path, file: file)
            } else if let path = model.rightTab, ["html", "htm"].contains((path as NSString).pathExtension.lowercased()),
               let file = model.liveFile(path),
               // View › Source (DL-346) swaps the page for its highlighted, editable source: the editor below.
               !model.sourceDocuments.contains(file.standardizedFileURL.path),
               // An outside page reads from its own folder (DL-106); a project's from the project.
               let root = AppModel.isOutsideFile(path) ? file.deletingLastPathComponent() : model.projectFolder {
                // Local HTML, live (DL-67): its own web view, with the page bar, editing on the page (DL-353) and the element picker.
                ZStack(alignment: .bottom) {
                    HTMLPagePane(file: file, root: root)
                        .onDisappear { model.htmlViewer.sleep() }
                    PickerBar()
                }
            } else if let path = model.rightTab, AppModel.isDeck(path), let file = model.liveFile(path) {
                // A PowerPoint deck: drawn, with its slide and the shape picker (DL-125).
                DeckView(viewer: model.deckViewer, path: path, file: file)
                    .background {   // anchors: a sibling, so the bar's buttons keep their own names (`video.slide.select`, `video.picker.send`)
                        Color.clear.allowsHitTesting(false).accessibilityElement().accessibilityLabel("Deck").accessibilityIdentifier("video.right.document")
                    }
            } else if let path = model.rightTab, AppModel.isPdfViewable(path), let file = model.liveFile(path) {
                // A PDF: PDFKit's pages under a stand-in bar (DL-332, Q-495); Quick Look when PDFKit can't open it.
                PdfView(viewer: model.pdfViewer, path: path, file: file)
                    .background {   // anchors: a sibling, so the bar's buttons keep their own names
                        Color.clear.allowsHitTesting(false).accessibilityElement().accessibilityLabel("PDF").accessibilityIdentifier("video.right.document")
                    }
            } else if let path = model.rightTab, AppModel.isWordViewable(path), let file = model.liveFile(path) {
                // A Word document: drawn read only with its comments and tracked changes (DL-162).
                DocxView(viewer: model.docxViewer, path: path, file: file)
            } else if let path = model.rightTab, let file = model.liveFile(path), FileKind.isBinary(file) {
                // Never the editor for a file that isn't text (C-26): Quick Look, or a note (Q-52).
                BinaryFileView(path: path, file: file)
            } else if let path = model.rightTab, path.contains("."), let file = model.liveFile(path) ?? model.keptFile(path) {
                DocumentStack(file: file)
                    .accessibilityIdentifier("video.right.document")
            } else if model.rightTab == "Project" || model.rightTab == nil, let own = model.projectFile, let file = model.liveFile(own) {
                // The Project tab is the project's own file (DL-60).
                DocumentStack(file: file, templates: false)
                    .accessibilityIdentifier("video.right.document")
            } else if let path = model.rightTab, path.contains(".") {
                DocumentPlaceholder(path: path)
            } else if model.rightTab == "Project" || model.rightTab == nil, let p = model.currentProject, p.kind == "folder" {
                // A folder's Project tab offers to make it one, rather than a blank page (DL-110).
                FolderProjectTab(project: p)
            } else {
                // Fixture mode: the Project tab isn't designed in the final look (handoff §3.5).
                Color.clear
            }
        }
        .foregroundStyle(DuoColor.text)
        .background(WindowTint.pane)
        // Files dropped from Finder open as tabs here, from inside the project or anywhere (DL-106).
        .dropDestination(for: URL.self) { urls, _ in
            let opened = urls.filter(\.isFileURL).compactMap { model.openFile(at: $0) }
            return !opened.isEmpty
        }
    }

    private var rightTabs: [(id: String, title: String, isDocument: Bool)] { model.rightTabItems() }

    /// One tab of the strip: its title, × and menu; the gap before it is laid out by hand (see `body`).
    @ViewBuilder private func tabView(_ tab: (id: String, title: String, isDocument: Bool), at i: Int,
                                      of tabs: [(id: String, title: String, isDocument: Bool)], scrollKeys: [String]) -> some View {
                    let active = tab.id == model.rightTab
                    let title = ConsoleTabStrip.short(tab.title)
                    // A document waiting in conflict says so on its tab (S3-4).
                    let conflicted = !active && tab.isDocument && (model.liveFile(tab.id).map { model.editorIfLoaded?.keptInConflict($0) == true } ?? false)
                    // Edits held on the page, not in the file yet (DL-353): the one document tab with an unsaved dot.
                    let unsaved = tab.isDocument && AppModel.isHTMLPath(tab.id) && (model.liveFile(tab.id).flatMap { model.pageEdit($0) }.map { model.pageHasChanges($0) } ?? false)
                    let closeSlot = tab.isDocument ? DuoMetric.tabCloseSize + DuoMetric.tabCloseTitleGap : 0
                    let outside = AppModel.isOutsideFile(tab.id)
                    let opener = model.webTabs[tab.id]?.opener.flatMap { o in tabs.first(where: { $0.id == o })?.title }   // gone with its opener
                    HStack(spacing: DuoMetric.tabCloseTitleGap) {
                        if tab.isDocument {
                            if model.showsTabClose(tab.id) {
                                TabCloseButton(key: tab.id, onConsole: false, active: active) { model.closeDocument(tab.id) }  // action: doc close
                            } else {
                                Color.clear.frame(width: DuoMetric.tabCloseSize, height: DuoMetric.tabCloseSize)
                            }
                        }
                        // A popup's tab leads with ↳ (DL-132 i, standins2-handoff q67-popup).
                        if opener != nil { Text("↳").duoText(.body).foregroundStyle(DuoColor.text2).padding(.trailing, 3) }
                        if let split = model.splitTab(tab.id) {
                            SplitTabNames(split: split, title: title, tabActive: active)
                        } else {
                            Text("\(Text(title).foregroundStyle(active ? DuoColor.text : DuoColor.text2))\(Text(unsaved ? " •" : "").foregroundStyle(active ? DuoColor.text : DuoColor.text2))\(conflicted ? Text(" · conflict").foregroundStyle(DuoColor.text) : Text(""))")
                                .duoText(active ? .bodyEmphasis : .body)
                                .lineLimit(1)
                        }
                        // A file outside the project shows its folder under the pointer (DL-132 f, q39-hover).
                        if outside, model.showsTabClose(tab.id) {
                            Text(AppModel.short(URL(fileURLWithPath: String(tab.id.dropFirst(AppModel.outsideFilePrefix.count))).deletingLastPathComponent().path))
                                .duoText(.body).foregroundStyle(DuoColor.text2).lineLimit(1).truncationMode(.head)
                                .padding(.leading, DuoSpace.gapGlyphToLabel - DuoMetric.tabCloseTitleGap)
                        }
                    }
                        .modifier(TabHoverFill(key: tab.id, onConsole: false, leading: 3))   // 3 past the × box, as drawn (DL-134)
                        .padding(.leading, (i == 0 ? 0 : DuoSpace.gapPaneTabs) - closeSlot)
                        .contentShape(Rectangle())
                        .modifier(TabHover(key: tab.id, enabled: tab.isDocument) { model.closeDocument(tab.id) })
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("video.tab.right.\(tabs.firstIndex { $0.id == tab.id } ?? i)")   // anchors: 0 is Project, then the documents in order
                        .accessibilityAddTraits(active ? [.isSelected, .isButton] : .isButton)
                        .overlay {   // anchors: a document's tab by its kind (`video.tab.md`, `.html`, `.pptx`, `.docx`), as a sibling so the index name stays
                            if model.videoDemoFolder != nil, tab.isDocument {
                                Color.clear.allowsHitTesting(false).accessibilityElement().accessibilityLabel("\(title) tab")
                                    .accessibilityIdentifier("video.tab.\((tab.id as NSString).pathExtension.lowercased())")
                            }
                        }
                        // A file outside the project: its path is the tooltip (DL-106); a popup: its opener (DL-132 i).
                        .help(outside ? String(tab.id.dropFirst(AppModel.outsideFilePrefix.count)) : opener.map { "Opened from \($0)" } ?? "")
                        .onActivate { model.rightTab = tab.id; if tab.isDocument { model.selectedFile = tab.id } }  // action: view tab
                        .modifier(LiveContextMenu(enabled: tab.isDocument) {
                            Button("Close Tab") { model.closeDocument(tab.id) }
                            Button("Close Other Tabs") { model.closeOtherDocuments(than: tab.id) }
                            if model.splitTab(tab.id) != nil {
                                Button("Close Split View") { model.closeSplitView(tab.id) }  // action: split close
                                Button("Swap Sides") { model.rightTab = tab.id; model.swapSplitSides() }  // action: split swap
                            } else {
                                // DL-278 (split-docs): another open tab beside this one, both editable.
                                let others = model.splitCandidates(beside: tab.id)
                                if !others.isEmpty {
                                    Menu("Open in Split View") {
                                        ForEach(others, id: \.self) { o in
                                            Button((o as NSString).lastPathComponent) { model.openSplitView(tab.id, with: o) }  // action: split
                                        }
                                    }
                                }
                                if model.previewKind(forTab: tab.id) != nil {
                                    Button("Show Preview in Split View") { model.openSplitView(tab.id) }  // action: split
                                }
                            }
                            Divider()
                            // DL-220 (tabs-menu): the tab one place along; dimmed at the end it's at.
                            Button("Move Tab Left") { model.moveTab(tab.id, in: .right, by: -1) }  // action: view tab-move
                                .disabled(!model.canMoveTab(tab.id, in: .right, by: -1))
                            Button("Move Tab Right") { model.moveTab(tab.id, in: .right, by: 1) }  // action: view tab-move
                                .disabled(!model.canMoveTab(tab.id, in: .right, by: 1))
                            Divider()
                            if let web = model.webTabs[tab.id] {
                                Button("Open in Browser") { if let u = web.url { NSWorkspace.shared.open(u) } }
                                Button("Copy Address") { if let u = web.url { FileActions.copy(u.absoluteString) } }
                            } else {
                                FileMenu(path: tab.id, isFolder: false, onTab: true)
                            }
                        })
                        // Dragged along the strip, its place moves (DL-220, tabs-drag); Project stays first.
                        .modifier(TabDraggable(key: tab.id, pane: .right, space: Self.tabSpace, enabled: tab.isDocument && model.openDocuments.contains(tab.id),
                                               lead: closeSlot, shown: { scrollKeys }))
                        .background(WindowTint.pane)
                        .zIndex(model.showsTabClose(tab.id) ? 1 : 0)   // its fill reaches over the next tab's padding (DL-134)
                        .transition(.tab)
    }
}

/// The "new" verbs: for the tree's background, folders and files (DL-61).
struct NewItemsMenu: View {
    @Environment(AppModel.self) private var model
    let near: String?

    var body: some View {
        Button("New Markdown File") { model.newMarkdownFile(near: near) }
        Button("New Folder") { model.newFolder(near: near) }
        if DeckFeature.enabled { Button("New Deck…") { model.showNewDeck() } }   // action: deck new; absent with Decks off (DL-307)
        Menu("New from Template") {
            let templates = model.templates
            if templates.isEmpty {
                Button("No templates yet: add .md files to a templates folder") {}.disabled(true)
            }
            ForEach(templates, id: \.self) { t in
                Button(t.deletingPathExtension().lastPathComponent) { model.newFromTemplate(t, near: near) }
            }
        }
    }
}

/// Everything you can do with a file or folder: the tree's right-click menu and document tabs
/// show the same verbs (DL-61).
struct FileMenu: View {
    @Environment(AppModel.self) private var model
    let path: String
    let isFolder: Bool
    let onTab: Bool

    var body: some View {
        if !isFolder && !onTab {
            Button("Open") { model.openDocument(path) }
            // DL-278 (split-docs): beside the showing tab, both editable; a file already in a split selects it.
            Button("Open in Split View") { if let b = model.rightTab { model.openSplitView(b, with: path) } }  // action: split
                .disabled(!model.canOpenInSplitView(path))
        }
        if !isFolder {
            Menu("Open With") {
                if let url = model.fileURL(path) {
                    ForEach(Array(FileActions.apps(for: url).enumerated()), id: \.offset) { i, app in
                        Button(FileManager.default.displayName(atPath: app.path) + (i == 0 ? " (default)" : "")) {
                            NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
                        }
                    }
                    Divider()
                }
                Button("Other…") { model.openWithChosenApp(path) }
            }
        }
        Button("Reveal in Finder") { model.reveal(path) }
        Divider()
        Button("Copy Path") { model.copyPath(path, relative: false) }
        // A file outside the project (DL-106) has no place in it: no relative path, link, new
        // items, rename, move or trash from here; Finder is a click away.
        let outside = AppModel.isOutsideFile(path)
        if !outside { Button("Copy Relative Path") { model.copyPath(path, relative: true) } }
        if !isFolder && !outside { Button("Copy as Link") { model.copyLink(path) } }
        SendMenu { key in model.filePayload(path, for: key) }
        if !isFolder && !outside { Button("Find Similar") { model.findSimilar(file: path) } }
        if !outside {
            Divider()
            NewItemsMenu(near: path)
            if DeckFeature.enabled, !isFolder, path.lowercased().hasSuffix(".pptx") {   // absent with Decks off (DL-307)
                Button("Convert to Duo Deck…") { model.showConvertDeck(path) }   // action: deck import
            }
            Divider()
            Button("Rename") { model.renamingPath = path }.disabled(onTab && !model.isInTree(path))
            Button("Duplicate") { model.duplicate(path) }
            Button("Move To…") { model.moveToFolder(path) }
            Divider()
            Button("Move to Trash") { model.moveToTrash(path) }
        }
    }
}

/// Inline naming in the tree, like Finder (DL-62): the name is selected without its extension;
/// Return confirms, Esc cancels.
struct InlineNameField: NSViewRepresentable {
    let name: String
    /// Another font and a placeholder (a board's Column name field, DL-150); the tree's mono otherwise.
    var font: NSFont? = nil
    var placeholder: String? = nil
    let done: (String?) -> Void

    func makeNSView(context: Context) -> NSTextField {
        let f = EscapableField(string: name)
        f.onEscape = { [weak coordinator = context.coordinator] in coordinator?.cancel() }
        f.font = font ?? NSFont.monospacedSystemFont(ofSize: DuoTextStyle.mono.spec.size, weight: .regular)
        f.placeholderString = placeholder
        f.focusRingType = .none
        f.isBezeled = false
        f.drawsBackground = true
        f.backgroundColor = DuoNSColor.pane
        f.delegate = context.coordinator
        f.selectStem = (name as NSString).deletingPathExtension
        return f
    }

    func updateNSView(_ f: NSTextField, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        let done: (String?) -> Void
        var finished = false
        init(done: @escaping (String?) -> Void) { self.done = done }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            if selector == #selector(NSResponder.cancelOperation(_:)) { finish(nil); return true }
            if selector == #selector(NSResponder.insertNewline(_:)) { finish(control.stringValue); return true }
            return false
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            if let f = obj.object as? NSTextField { finish(f.stringValue) }  // clicking away confirms, like Finder
        }

        func cancel() { finish(nil) }

        private func finish(_ value: String?) {
            guard !finished else { return }
            finished = true
            done(value)
        }
    }

    /// Takes Escape while editing: the window's SwiftUI host claimed it as a key equivalent
    /// before the field editor saw `cancelOperation`, so Escape never cancelled naming.
    final class EscapableField: NSTextField {
        var onEscape: (() -> Void)?
        /// Set until the field has taken focus with the name's stem selected. Focus is taken
        /// once the field is in a window: an async call from makeNSView could run before
        /// SwiftUI attached it, leaving typing in the terminal or editor.
        var selectStem: String?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil, selectStem != nil else { return }
            DispatchQueue.main.async { [weak self] in self?.takeFocus() }
        }
        private func takeFocus() {
            guard let window, let stem = selectStem else { return }
            selectStem = nil
            window.makeFirstResponder(self)
            currentEditor()?.selectedRange = NSRange(location: 0, length: (stem as NSString).length)
        }
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            if event.keyCode == 53, currentEditor() != nil { onEscape?(); return true }
            return super.performKeyEquivalent(with: event)
        }
    }
}

/// Stands in for the CodeMirror editor (Phase I): section headings, and the "added by Claude"
/// block (LR-33, DL-5). The targets' grey bars are placeholders and aren't drawn (§0.4).
struct DocumentPlaceholder: View {
    @Environment(AppModel.self) private var model
    let path: String

    var body: some View {
        let doc = model.fixture.focusDocument
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if doc.path == path {
                    ForEach(Array(doc.sections.enumerated()), id: \.element) { i, section in
                        if doc.addedByClaude.contains(section) {
                            let landed = model.searchLanding?.section == section
                            HStack(alignment: .firstTextBaseline, spacing: DuoSpace.gapRowItems) {
                                Text(section).duoText(.title)
                                Text("added by Claude").duoText(.body).foregroundStyle(DuoColor.text2)
                                if landed, let label = model.searchLanding?.label {
                                    Spacer(minLength: 8)
                                    Text(label).duoText(.body).foregroundStyle(DuoColor.text2)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(EdgeInsets(top: 10, leading: 12, bottom: 12, trailing: 12))
                            .background(RoundedRectangle(cornerRadius: DuoMetric.radiusCard).fill(DuoColor.selected))
                            // Opened from search: outlined in 1.5 text, apart from Claude's fill (search-open-file).
                            .overlay(RoundedRectangle(cornerRadius: DuoMetric.radiusCard).strokeBorder(landed ? DuoColor.text : .clear, lineWidth: 1.5))
                            .padding(.horizontal, -12)
                            .padding(.top, 8)
                        } else {
                            Text(section).duoText(.title).padding(.top, i == 0 ? 0 : 10)
                        }
                        // Demo text only when a video fixture supplies it (`focusDocument.markdownFile`).
                        if let text = doc.body?[section], text.isEmpty == false {
                            Text(text).duoText(.body).foregroundStyle(DuoColor.text2)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
            .padding(DuoSpace.documentPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A context menu only in live mode: the file verbs act on real folders, and fixture mode has none.
struct LiveContextMenu<Items: View>: ViewModifier {
    @Environment(AppModel.self) private var model
    var enabled = true
    @ViewBuilder let items: () -> Items

    func body(content: Content) -> some View {
        if enabled && model.terminalsMode == .live { content.contextMenu { items() } } else { content }
    }
}

/// The element picker's bar (DL-70: plain system look until designed, Q-21). Shows while picking;
/// once an element is frozen it names it and offers Send to Claude, Send To, Pick Another, Cancel.
struct PickerBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let _ = model.pickerRevision
        if let v = model.visiblePage, v.picking, v === model.htmlViewerIfLoaded, let e = v.picked {
            // A local page's element: Add Comment first, as on a deck (DL-353, DL-284).
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    Text(e.label).duoText(.bodyEmphasis)
                    if !e.text.isEmpty { Text("· “\(String(e.text.prefix(60)))”").duoText(.body) }
                }
                .lineLimit(1).truncationMode(.tail)
                PickerButtonRow(viewer: v, addComment: { model.addPageComment() })
                if case .failure(let why) = model.sendTarget {
                    Text("\(why.reason): use Send To.").duoText(.chatMeta).foregroundStyle(DuoColor.text2)
                }
            }
            .padding(.vertical, DuoMetric.noticePaddingY)
            .padding(.horizontal, DuoMetric.noticePaddingX)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DuoColor.ground)
            .overlay(alignment: .top) { Rectangle().fill(DuoColor.rule).frame(height: DuoMetric.borderHairline) }
        } else if let v = model.visiblePage, v.picking {
            VStack(alignment: .leading, spacing: 6) {
                if let e = v.picked {
                    Text("<\(e.label)>").duoText(.mono).lineLimit(1).truncationMode(.middle)
                    HStack(spacing: 8) {
                        switch model.sendTarget {
                        case .success(let t): Button("Send to Claude") { model.sendPickedElement(to: t.key) }.keyboardShortcut(.defaultAction)
                            .accessibilityIdentifier("video.picker.send")   // anchors: the video cursor's target
                        case .failure(let why): Button("Send to Claude") {}.disabled(true).help(why.reason)
                        }
                        Menu("Send To") {
                            let visible = (try? model.sendTarget.get())?.key
                            ForEach(model.sendTargets.filter { $0.key != visible }) { t in
                                Button(t.project.isEmpty ? t.title : "\(t.title) — \(t.project)") { model.sendPickedElement(to: t.key) }
                            }
                            Divider()
                            Button("New Session") { model.sendPickedElement(to: nil) }
                        }
                        .fixedSize()
                        Button("Pick Another") { v.pickAgain() }
                        Spacer(minLength: 0)
                        Button("Cancel") { v.stopPicking() }.keyboardShortcut(.cancelAction)
                    }
                    if case .failure(let why) = model.sendTarget {
                        Text("\(why.reason): use Send To.").duoText(.chatMeta).foregroundStyle(DuoColor.text2)
                    }
                } else {
                    HStack {
                        Text("Click an element to select it. Esc to stop.").duoText(.body)
                        Spacer(minLength: 8)
                        Button("Cancel") { v.stopPicking() }.keyboardShortcut(.cancelAction)
                    }
                }
            }
            .buttonStyle(.duo)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DuoColor.ground)
            .overlay(alignment: .top) { Rectangle().fill(DuoColor.rule).frame(height: DuoMetric.borderHairline) }
        }
    }
}

/// Over the document when it needs a decision or a word (S3-4, DL-77): a conflict, the file
/// removed or renamed on disk, or why it's read only. A bar under the tabs on `ground`.
struct DocumentStateBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.editorSide) private var side

    /// Which bar shows, if any: the document's container animates on it (DL-130).
    static func key(_ model: AppModel, _ side: EditorRef = .main) -> String? {
        let _ = model.editorRevision
        guard let e = model.editorIfLoaded(side), e.url != nil else { return nil }
        if e.conflict { return "conflict" }
        if e.removedOnDisk { return "removed" }
        if e.renamedTo != nil { return "renamed" }
        if e.readOnlyReason != nil { return "read-only" }
        if let tab = model.rightTab, model.conversions[tab] != nil { return "converted" }
        return nil
    }

    var body: some View {
        Group { bar }.transition(.notice)
    }

    @ViewBuilder var bar: some View {
        let _ = model.editorRevision
        if let e = model.editorIfLoaded(side), let file = e.url {
            if e.conflict {
                let lines = e.conflictLines.map { $0[0] == $0[1] ? "line \($0[0])" : "lines \($0[0])–\($0[1])" }.joined(separator: ", ")
                NoticeBar(text: "Changed on disk where you’re editing\(lines.isEmpty ? "" : " (\(lines))"). Both versions are kept.",
                          sub: "Saving is paused until you choose.") {
                    Button("Use Theirs") { e.resolve(keepMine: false) }.buttonStyle(.duo)
                    Button("Keep Mine") { e.resolve(keepMine: true) }.buttonStyle(DefaultSheetButtonStyle()).keyboardShortcut(.defaultAction)
                }
            } else if e.removedOnDisk {
                NoticeBar(text: "\(file.lastPathComponent) was removed on disk. Your text is still here.") {
                    Button("Save to Recreate") { e.recreate() }.buttonStyle(DefaultSheetButtonStyle())
                }
            } else if let to = e.renamedTo {
                NoticeBar(text: "Renamed on disk to \(model.projectFolder.flatMap { model.relativePathIn(URL(fileURLWithPath: to), folder: $0) } ?? AppModel.short(to)). Duo followed it.") {
                    Button("OK") { e.renamedTo = nil }.buttonStyle(DefaultSheetButtonStyle())   // not an action: dismisses a notice
                }
            } else if let why = e.readOnlyReason {
                NoticeBar(text: "Read only: " + Self.reason(why)) {
                    Button("Show in Finder") { FileActions.reveal(file) }.buttonStyle(.duo)
                }
            } else if let tab = model.rightTab, let c = model.conversions[tab] {
                ConversionNotice(tab: tab, conversion: c)
            }
        }
    }

    static func reason(_ r: String) -> String {
        switch r {
        case "mixed line endings": "this file mixes Windows and Mac line endings, so Duo can’t save it exactly as it was."
        case "not UTF-8": "this file isn’t UTF-8 text, so saving it from Duo would change it."
        case "can't read the file": "Duo can’t read this file."
        case "changed on disk to text that isn't UTF-8": "it changed on disk to text that isn’t UTF-8, so Duo won’t save over it."
        default: r + "."
        }
    }
}

/// The notice bar (S3-4): padding 10 20, the message, a `text2` line, the buttons; a `rule` below.
struct NoticeBar<Buttons: View>: View {
    let text: String
    var sub: String? = nil
    /// A second `text2` line (a converted document's gaps, then what was done: DL-123, E).
    var sub2: String? = nil
    /// The first line semibold (the Word viewer's fallback notice, docx-viewer-handoff `fallback`).
    var emphasis = false
    @ViewBuilder let buttons: () -> Buttons

    var body: some View {
        VStack(alignment: .leading, spacing: DuoSpace.gapGlyphToLabel) {
            Text(text).duoText(.body, weight: emphasis ? .semibold : nil).fixedSize(horizontal: false, vertical: true)
            if let sub { Text(sub).duoText(.body).foregroundStyle(DuoColor.text2).fixedSize(horizontal: false, vertical: true) }
            if let sub2 { Text(sub2).duoText(.body).foregroundStyle(DuoColor.text2).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: DuoSpace.gapButtonToButton) { buttons() }
        }
        .padding(.vertical, DuoMetric.noticePaddingY)
        .padding(.horizontal, DuoMetric.noticePaddingX)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DuoColor.ground)
        .overlay(alignment: .bottom) { DuoColor.rule.frame(height: DuoMetric.borderHairline) }
    }
}

/// Inside a folder with no project file (DL-63, DL-110): a notice in MissingNotice's look, offering
/// Make a Project; Not Now hides it for that folder. Target: folder-handoff `folder-not-project.html`.
struct FolderNotice: View {
    @Environment(AppModel.self) private var model
    let project: Fixture.Project

    var body: some View {
        VStack(alignment: .leading, spacing: DuoSpace.gapGlyphToLabel) {
            Text("This folder isn’t a project yet.")
                .duoText(.body).fixedSize(horizontal: false, vertical: true)
            Text("A project file gives it a goal and a next step, shown here and on the map.")
                .duoText(.body).foregroundStyle(DuoColor.text2).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: DuoSpace.gapButtonToButton) {
                Button("Make a Project") { model.makeProject(project.name) }.buttonStyle(DefaultSheetButtonStyle())
                Button("Not Now") { model.notNowProject(project.name) }.buttonStyle(.duo)
            }
        }
        .padding(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: DuoMetric.radiusCard).fill(DuoColor.ground))
        .padding(.horizontal, DuoSpace.panePadding)
        .padding(.vertical, 8)
    }
}

/// The Project tab of a folder that isn't a project (DL-110): what a project file adds, and the offer.
struct FolderProjectTab: View {
    @Environment(AppModel.self) private var model
    let project: Fixture.Project

    var body: some View {
        VStack(alignment: .leading, spacing: DuoSpace.gapGlyphToLabel) {
            Text("No project file").duoText(.bodyEmphasis)
            Text("A \(Text("_PROJECT.md").font(Font(NSFont.monospacedSystemFont(ofSize: DuoTextStyle.mono.spec.size, weight: .regular)))) holds this folder’s goal, health and next step. Duo shows them here and on the map.")
                .duoText(.body).foregroundStyle(DuoColor.text2).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: DuoSpace.gapButtonToButton) {
                Button("Make a Project") { model.makeProject(project.name) }.buttonStyle(DefaultSheetButtonStyle())
                if project.hasClaudeMD == true {
                    Button("Open CLAUDE.md") { model.openDocument("CLAUDE.md") }.buttonStyle(.duo)
                }
            }
            .padding(.top, 6)
        }
        .padding(DuoSpace.documentPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Inside a project whose folder is gone (S3-2): a notice on `ground` over the session list.
struct MissingNotice: View {
    @Environment(AppModel.self) private var model
    let project: Fixture.Project

    var body: some View {
        VStack(alignment: .leading, spacing: DuoSpace.gapGlyphToLabel) {
            Text("This project’s folder isn’t at \(Text(project.path).font(Font(NSFont.monospacedSystemFont(ofSize: DuoTextStyle.mono.spec.size, weight: .regular)))) any more.")
                .duoText(.body).fixedSize(horizontal: false, vertical: true)
            Text(project.movedTo.map { "Duo found it at \(AppModel.short($0))." } ?? "Its sessions open again once it’s found.")
                .duoText(.body).foregroundStyle(DuoColor.text2).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: DuoSpace.gapButtonToButton) {
                if project.movedTo != nil { Button("Use New Place") { model.useNewPlace(project.name) }.buttonStyle(DefaultSheetButtonStyle()) }
                Button("Locate Folder…") { model.locateFolder(project.name) }.buttonStyle(.duo)
                Button("Remove from Duo") { model.forgetFolder(project.name) }.buttonStyle(.duo)
            }
        }
        .padding(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: DuoMetric.radiusCard).fill(DuoColor.ground))
        .padding(.horizontal, DuoSpace.panePadding)
        .padding(.vertical, 8)
    }
}

/// A container whose notice bar comes and goes (DL-130): the bar slides down from under the tab
/// strip and pushes the content (`noticeIn`), and slides back up (`noticeOut`), clipped to it.
struct NoticeMotion: ViewModifier {
    let key: String?
    func body(content: Content) -> some View {
        content
            .clipped()
            .animation((key != nil ? DuoMotionToken.noticeIn : .noticeOut).animation, value: key)
    }
}

/// A selected row's fill (DL-247, board 01 A): `selected`, rounded only at the ends of a run of selected rows, so a
/// range reads as one block. While the selection's menu is open it's `menuTarget` (Q-147).
struct SelectionRunFill: View {
    @Environment(AppModel.self) private var model
    let run: SessionSelection.Run

    var body: some View {
        let r = DuoMetric.radiusSelection
        let top: CGFloat = run == .single || run == .top ? r : 0
        let bottom: CGFloat = run == .single || run == .bottom ? r : 0
        let menuOpen = model.contextMenuSession.map { model.sessionSelection.isMulti($0) } ?? false
        UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom, bottomTrailingRadius: bottom, topTrailingRadius: top)
            .fill(menuOpen ? DuoColor.menuTarget : DuoColor.selected)
    }
}
