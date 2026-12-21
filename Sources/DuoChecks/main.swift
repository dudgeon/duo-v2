import DuoControl
import DuoKit
import DuoSearch
import Foundation
import SwiftUI

// Plain assertions, run with `swift run DuoChecks`. Exit status is the number of failures.

// First, before anything reads Duo's folder: the run's own temporary support folder, whatever the
// environment (a given isolated one is kept). Fail closed: no folder, no run (F-588).
let checksSupportDir: String = {
    if let given = Isolation.checksSupport(ProcessInfo.processInfo.environment) { return given }
    var template = Array("/tmp/duochk-XXXXXX".utf8CString)
    guard template.withUnsafeMutableBufferPointer({ mkdtemp($0.baseAddress!) }) != nil else {
        FileHandle.standardError.write(Data("DuoChecks: couldn't make a temporary support folder (errno \(errno)); not running against the real one.\n".utf8))
        exit(73)
    }
    let path = String(decoding: template.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    setenv(SupportFolder.variable, path, 1)
    return path
}()
guard SupportFolder.isIsolated, Isolation.inside(SupportFolder.duo.path, checksSupportDir) else {
    FileHandle.standardError.write(Data("DuoChecks: the support folder isn't the run's own (\(SupportFolder.duo.path)); stopping.\n".utf8))
    exit(73)
}
/// A line only this run writes, through Duo's own log: it must land in the run's folder, never the real one.
let checksCanary = "duochecks canary \(getpid()) \(UUID().uuidString)"

nonisolated(unsafe) var failures = 0
nonisolated(unsafe) var passes = 0

func check(_ condition: @autoclosure () throws -> Bool, _ name: String, line: Int = #line) {
    do {
        if try condition() { passes += 1; print("  ✔ \(name)") }
        else { failures += 1; print("  ✘ \(name)  (line \(line))") }
    } catch {
        failures += 1; print("  ✘ \(name): \(error)  (line \(line))")
    }
}

func repoFixture() throws -> Fixture {
    var dir = URL(fileURLWithPath: #filePath)
    for _ in 0..<3 { dir.deleteLastPathComponent() }
    return try Fixture.load(from: dir.appending(path: "docs/design/build-handoff/fixture.json"))
}

@MainActor func run() throws {
    // Fallbacks the checks provoke are logged to a scratch file, never to the real support folder (DL-234).
    ChatFallbackLog.override = FileManager.default.temporaryDirectory.appending(path: "duochecks-chat-fallbacks-\(getpid()).jsonl")
    try? FileManager.default.removeItem(at: ChatFallbackLog.file)
    // `DUO_CHECKS=chat swift run DuoChecks`: chat mode's checks alone (ChatChecks.swift).
    // scripts/check-fork-primer.sh: the primer as Duo would launch session $DUO_PRIMER_ID with, on stdout.
    if let id = ProcessInfo.processInfo.environment["DUO_PRIMER_ID"] {
        print(DuoAction.primer(sessionID: id, cli: "/Applications/Duo.app/Contents/Helpers/duo2"), terminator: ""); exit(0)
    }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "chat" { return try chatChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "midturn" { return try midTurnChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "rewind" { return try rewindChecks() }
    // `DUO_CHECKS=btw`: /btw from chat (BtwChecks.swift, F-688 to F-690). Fails until fixed; not in the default run.
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "btw" { return try btwChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "cli325" { return try cli325Checks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "cli337" { return try cli337Checks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "cli346" { return try cli346Checks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "cli353" { return try cli353Checks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "office-comments" { try officeCommentChecks(); try officeMarginChecks(); return }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "pdf" { return try pdfChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "chat-live" { return try chatLiveChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "task-send" { return try chatTaskSendChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "chat-real"{ return try chatRealChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "askq-fallback" { return try askqFallbackChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "remote-control" { return try remoteControlChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "project-interview" { return try projectInterviewChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "installer-lock" { return try installerLockChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "director-install" { return try directorInstallChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "launch-shell" { return try launchShellChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "launch-hang" { return try launchHangChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "voice" { return try voiceChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "terminal-keys" { return try terminalKeyChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "terminal-slot" { return try terminalSlotChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "return-chords" { return try returnChordChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "prompt-keys" { return try promptKeyChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "refresh-cost" { return try refreshCostChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "vacuum" { return try vacuumChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "embedder-gpu" { return try embedderGPUBench() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "ambiguous-name" { return try ambiguousNameChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "reveal-tree" { return try revealTreeChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "park" { return try parkChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "director" { return try directorChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "director-duties" { return try directorDutyChecks() }
    // `DUO_CHECKS=missed-turns`: a turn the user drove in a worker reaches the director (MissedTurnChecks.swift, F-698). In the default run too, inside directorDutyChecks (DL-343).
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "missed-turns" { return try missedTurnChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "control" { return try controlPlaneChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "isolation" { return try isolationChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "git" { return try gitChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "duo-files" { return try duoFilesMoveChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "pane" { return try paneFocusChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "editors" { return try editorSetChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "editorwrap" { return try editorWrapChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "pair" { return try splitDocsChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "formatbar" { return try formatBarChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "deckeditor" { return try deckEditorChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "editorperf" { return try editorPerfChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "split" { return try splitViewChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "docxlook" { return try docxLookChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "deck" { return try deckChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "deckpreview" { return try deckP3aChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "deckviewer" { return try deckP3bChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "deckhidden" { return try deckHiddenChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "tabs" { return try tabOrderChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "core" { return try appCoreChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "backoff" { return try backoffChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "perf" { return try perfRegressionChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "windows" { return try multiWindowChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "window-restore" { return try windowRestoreChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "newsession" { return try newSessionChecks() }
    if ProcessInfo.processInfo.environment["DUO_CHECKS"] == "newsessionrow" { return try newSessionRowChecks() }
    let f = try repoFixture()

    print("fixture")
    check(f.topics == ["Payments", "Growth", "Platform"], "topics decode")
    check(f.home?.name == "home", "home project")
    check(f.sessions.count == 11, "eleven sessions")
    check(f.needsYou.map(\.name) == ["Morning triage", "Copy review pass 2", "PRD v2 edits"], "needs-you longest wait first")

    print("session list: needs you, open, then history (DL-91)")
    do {
        let all = SidebarRow.rows(for: "checkout-redesign", in: f)
        let leafs = all.flatMap { r -> [SidebarRow] in if case .older(let rows) = r.kind { return rows } else { return [r] } }
        let quiet = leafs.first { $0.state != .needsYou }
        let secs = SidebarRow.sections(for: "checkout-redesign", in: f, isOpen: { $0 == quiet?.sessionKey })
        let flat = secs.flatMap { $0.rows.flatMap { r -> [SidebarRow] in if case .older(let rows) = r.kind { return rows } else { return [r] } } }
        check(Set(flat.map(\.id)) == Set(leafs.map(\.id)) && flat.count == leafs.count, "every row once")
        check(secs.first?.id == "needs" && secs.first?.rows.allSatisfy { $0.state == .needsYou } == true, "needs you first")
        check(secs.dropFirst().first?.id == "open" && secs.dropFirst().first?.rows.map(\.id) == [quiet?.id].compactMap { $0 }, "then what's open in Duo")
        check(secs.dropFirst(2).allSatisfy { ["today", "week", "earlier"].contains($0.id) }, "then history by date")
    }
    homeListChecks(f)
    firstRunProjectChecks(f)
    teachingLayerChecks()
    gettingStartedChecks(f)
    sessionRowChecks(f)
    sessionGlyphChecks(f)
    sidebarHierarchyChecks(f)
    sessionSelectionChecks(f)
    sidebarSplitChecks()
    try forkChecks(f)
    try forkAdoptChecks()
    try trustChecks(f)
    try taskBoardChecks()
    try appearanceChecks()
    try styleLiteralChecks()
    try viewDiskReadChecks()

    print("properties (DB-16)")
    do {
        check(PropertyCorpus.type(name: "due", value: "2026-10-14", hasItems: false) == "date"
              && PropertyCorpus.type(name: "at", value: "2026-10-14T09:30", hasItems: false) == "datetime"
              && PropertyCorpus.type(name: "ok", value: "false", hasItems: false) == "checkbox"
              && PropertyCorpus.type(name: "n", value: "15", hasItems: false) == "number"
              && PropertyCorpus.type(name: "prd", value: "\"[PRD v2](docs/prd-v2.md)\"", hasItems: false) == "link"
              && PropertyCorpus.type(name: "tags", value: "", hasItems: false) == "list"
              && PropertyCorpus.type(name: "x", value: "[a, b]", hasItems: false) == "list"
              && PropertyCorpus.type(name: "goal", value: "\"Cut churn\"", hasItems: false) == "text", "types read from how values are written, as the editor reads them")
        let dir = FileManager.default.temporaryDirectory.appending(path: "duo-corpus-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir.appending(path: "a"), withIntermediateDirectories: true)
        try? "---\nowner: Geoff\ntags:\n  - pm\n  - q4\n---\n# A\n".write(to: dir.appending(path: "a/one.md"), atomically: true, encoding: .utf8)
        try? "---\nowner: Geoff\ndue: 2026-10-14\n---\n".write(to: dir.appending(path: "two.md"), atomically: true, encoding: .utf8)
        try? "no frontmatter\n".write(to: dir.appending(path: "three.md"), atomically: true, encoding: .utf8)
        let c = PropertyCorpus.scan(here: dir, others: [])
        let names = (c["names"] as? [[String: Any]]) ?? []
        let owner = names.first { $0["name"] as? String == "owner" }
        check(names.first?["name"] as? String == "owner" && owner?["count"] as? Int == 2 && owner?["here"] as? Bool == true, "names counted by document, most used first")
        check(names.contains { $0["name"] as? String == "tags" && $0["type"] as? String == "list" } && (((c["values"] as? [String: Any])?["tags"] as? [[String: Any]])?.count == 2), "list items become suggested values")
        try? FileManager.default.removeItem(at: dir)
    }

    print("templates (DL-146)")
    do {
        let day = Date(timeIntervalSince1970: 1_791_400_000)   // 2026-10-07
        let task = TaskNotes.newNote(title: "Draft PRD v2", links: [], date: day)
        check(task.hasPrefix("---\ntype: task\ntitle: Draft PRD v2\nstatus: open\nsessions: []\ncreated: 2026-10-07\n---\n\n# Draft PRD v2\n\n## Done when\n"),
              "the base task: type, title, status, sessions, created in that order; plain YAML; the heading")
        let tParsed = TaskNotes.parse(task, path: "tasks/draft-prd-v2.md")
        check(tParsed.title == "Draft PRD v2" && tParsed.status == "open" && tParsed.sessionIds.isEmpty, "and reads back as a task")
        let linked = TaskNotes.newNote(title: "Q4: plan", links: [TaskNotes.link(title: "Draft", id: "aaaaaaaa-1111-4222-8333-444444444444")], date: day)
        check(linked.contains("\ntitle: \"Q4: plan\"\n") && linked.contains("\nsessions:\n  - \"[Draft](duo2://session/aaaaaaaa-1111-4222-8333-444444444444)\"\ncreated:"),
              "a title YAML can't hold plain is quoted; session links are a block list in place")
        check(TaskNotes.parse(linked, path: "t.md").title == "Q4: plan", "and reads back as written")
        let proj = Templates.make(.project, title: "Checkout redesign", project: nil, home: nil, values: [("goal", .scalar("Cut abandonment to 30%"))], date: day)
        let pf = Frontmatter.parse(proj)
        check(pf.string("type") == "project" && pf.string("title") == "Checkout redesign" && pf.list("aliases") == ["Checkout redesign"]
              && pf.string("status") == "active" && pf.string("goal") == "Cut abandonment to 30%" && pf.string("created") == "2026-10-07",
              "the base PROJECT.md: type, title, aliases, status, goal, created")
        check(pf.string("health") == nil && pf.string("next") == nil && proj.contains("\nhealth:\nnext:\n"), "health and next stay empty: a new project hasn't earned a health")
        check(proj.contains("# Checkout redesign\n\n## Why\n") && proj.contains("## Log\n\n- 2026-10-07 Started.\n"), "the body: heading, Why … Log, dated")
        let noGoal = Templates.make(.project, title: "x", project: nil, home: nil, date: day)
        check(noGoal.contains("\ngoal:\nhealth:"), "no goal given: the key stays empty, as Obsidian writes it")
        let own = "---\ntype: task\ntitle: \"{{title}}\"\nstatus: open\nowner: Priya Shah\ntags:\n  - refunds\ncssclasses: [wide]\nwhen: \"{{date:dddd, MMMM D}} at {{time}}\"\n---\n\n# {{title}}\n\nTicket: <% tp.system.prompt(\"Ticket\") %>\nOn {{date:YYYY/MM/DD}}, {{ title }}.\n"
        let r = Templates.render(own, title: "Refund FAQ", values: [("sessions", .list([])), ("status", .scalar("in-progress"))], date: day)
        check(r.contains("\nowner: Priya Shah\ntags:\n  - refunds\ncssclasses: [wide]\n"), "a user's own keys stay byte for byte")
        check(r.contains("<% tp.system.prompt(\"Ticket\") %>"), "Templater code is left as written")
        check(r.contains("\nstatus: in-progress\n") && r.contains("\nsessions: []\n---"), "known values are set by key: in place, or added at the end of the block")
        check(r.contains("On 2026/10/07, Refund FAQ.") && r.contains("\nwhen: Wednesday, October 7 at "), "Obsidian's placeholders with Moment formats, spaced or not")
        let prefixed = Templates.render(Templates.baseProject, title: "Refunds", bodyPrefix: "Brief: [Old note](README.md)", date: day)
        check(prefixed.contains("# Refunds\n\nBrief: [Old note](README.md)\n\n## Why"), "a creation flow's line goes under the heading")
        check(Templates.scalar("true") == "\"true\"" && Templates.scalar("2026") == "\"2026\"" && Templates.scalar("[x](y)") == "\"[x](y)\"" && Templates.scalar("a #b") == "\"a #b\""
              && Templates.scalar("Draft PRD v2") == "Draft PRD v2", "scalars are quoted only when YAML needs it")

        // Which template: the project's own, then Home's, then the base; never a project's own new-project.md.
        let tmp = FileManager.default.temporaryDirectory.appending(path: "duo-templates-\(UUID().uuidString)")
        let home = tmp.appending(path: "home"), p = home.appending(path: "refunds")
        try? FileManager.default.createDirectory(at: p.appending(path: "templates"), withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: home.appending(path: "templates"), withIntermediateDirectories: true)
        check(Templates.text(.task, project: p, home: home).scope == .base, "no template files: the base")
        try? Data("home task".utf8).write(to: Templates.path(.task, in: home))
        try? Data("home project".utf8).write(to: Templates.path(.project, in: home))
        try? Data("own project".utf8).write(to: Templates.path(.project, in: p))
        check(Templates.text(.task, project: p, home: home).text == "home task", "Home's template when the project has none")
        try? Data("own task".utf8).write(to: Templates.path(.task, in: p))
        check(Templates.text(.task, project: p, home: home).text == "own task", "the project's own wins")
        check(Templates.text(.project, project: p, home: home).text == "home project", "a project's own new-project.md is never used")
        check(Templates.kind(ofRelativePath: "templates/new-task.md") == .task && Templates.kind(ofRelativePath: "notes/new-task.md") == nil, "which files get the template bar")
        // Templates are never projects or tasks (F-186; the ENH-266d trap).
        check(ProjectDiscovery.scan(root: home, depth: 4).allSatisfy { !$0.folder.path.hasSuffix("/templates") }, "a templates folder is never a project")
        try? FileManager.default.createDirectory(at: p.appending(path: "tasks"), withIntermediateDirectories: true)
        try? Data(Templates.baseTask.utf8).write(to: Templates.path(.task, in: p))
        check(TaskNotes.load(project: p).isEmpty, "a task template is never listed as a task")
        // New from Template: the kinds aren't listed; others are filled the way Obsidian fills them.
        try? Data("---\ncreated: \"{{date}}\"\n---\n# {{title}}\n".utf8).write(to: p.appending(path: "templates/meeting.md"))
        check(FileActions.templates(project: p, home: home).map(\.lastPathComponent) == ["meeting.md"], "New from Template lists neither new-project.md nor new-task.md")
        if let made = try? FileActions.newFromTemplate(p.appending(path: "templates/meeting.md"), in: p, date: day) {
            check((try? String(contentsOf: made, encoding: .utf8)) == "---\ncreated: 2026-10-07\n---\n# meeting\n", "New from Template fills {{title}} with the new file's name and {{date}}")
        } else { check(false, "New from Template fills {{title}} with the new file's name and {{date}}") }
        try? FileManager.default.removeItem(at: tmp)
    }

    print("task notes (DL-93)")
    do {
        let id1 = "aaaaaaaa-1111-4222-8333-444444444444", id2 = "bbbbbbbb-1111-4222-8333-444444444444"
        let fresh = TaskNotes.newNote(title: "Exec review prep", links: [TaskNotes.link(title: "Interview [notes]", id: id1)])
        let parsed = TaskNotes.parse(fresh, path: "tasks/exec-review-prep.md")
        check(parsed.title == "Exec review prep" && parsed.status == "open" && parsed.sessionIds == [id1], "a new note reads back: title, status, linked session")
        let added = TaskNotes.adding(TaskNotes.link(title: "Draft", id: id2), to: fresh)
        check(added.map { TaskNotes.parse($0, path: "t.md").sessionIds } == [id1, id2], "Add to Task appends to the sessions list")
        check(added.map { $0.replacingOccurrences(of: "\n  - \"[Draft](duo2://session/\(id2))\"", with: "") } == fresh, "and changes nothing else in the note")
        check(TaskNotes.adding(TaskNotes.link(title: "x", id: id1), to: fresh) == nil, "a session already linked isn't added twice")
        let bare = "---\ntitle: Old\nsessions: [\(id1)]\nowner: me\n---\nBody\r"
        check(TaskNotes.parse(bare, path: "t.md").sessionIds == [id1], "bare ids still count (DL-13)")
        check(TaskNotes.adding(TaskNotes.link(title: "y", id: id2), to: bare).map { TaskNotes.parse($0, path: "t.md").sessionIds } == [id1, id2]
              && TaskNotes.adding(TaskNotes.link(title: "y", id: id2), to: bare)?.contains("owner: me\n---\nBody\r") == true, "an inline list becomes a block list; the rest stays")
        let none = "# Just a note\n\nText\n"
        check(TaskNotes.adding(TaskNotes.link(title: "z", id: id2), to: none).map { TaskNotes.parse($0, path: "tasks/just.md") }?.sessionIds == [id2]
              && TaskNotes.parse(none, path: "tasks/just.md").title == "Just a note", "a note with no frontmatter gets one; title from its heading")
        check(TaskNotes.slug("Exec review — prep (v2)!") == "exec-review-prep-v2", "slug filenames")
        let day = Date(timeIntervalSince1970: 1_791_000_000)
        let done = TaskNotes.settingStatus("done", in: fresh, today: day)
        check(TaskNotes.parse(done, path: "t.md").status == "done" && done.contains("\ncompleted: 2026-") && Frontmatter.parse(done).body == Frontmatter.parse(fresh).body,
              "status done adds completed:, nothing else changes")
        check(TaskNotes.settingStatus("in-progress", in: done) == fresh.replacingOccurrences(of: "status: open", with: "status: in-progress"),
              "reopening removes completed: and puts the note back as it was")
        let quoted = TaskNotes.newNote(title: #"Say "hi" \ bye"#, links: [])
        check(TaskNotes.parse(quoted, path: "t.md").title == #"Say "hi" \ bye"#, "a title with quotes and backslashes reads back as written")
        check(TaskNotes.parse("---\ntitle: 'It''s done'\n---\n", path: "t.md").title == "It's done", "single-quoted titles unescape ''")
        check(TaskNotes.parse("---\ntitle: \"\"\n---\n\n# Retyped\n", path: "tasks/x.md").title == "Retyped",
              "an emptied title: falls back to the heading")
    }

    print("New Session in Task: the task drafted in the prompt, not sent (DL-112)")
    do {
        check(TaskNotes.draft(path: "tasks/exec-review-prep.md") == "@tasks/exec-review-prep.md ", "the draft is the note's @-reference and a space, as drawn")
        check(TaskNotes.draft(path: "tasks/my task.md") == "@\"tasks/my task.md\" ", "a note with a space in its name is quoted")
        let hostile = TaskNotes.draft(path: "tasks/a\rb\nc.md")
        check(!hostile.contains("\r") && !hostile.contains("\n"), "no Return can reach the prompt from a note's name")
        check(TerminalSession.bracketed(TaskNotes.draft(path: "tasks/exec-review-prep.md")) == "\u{1b}[200~@tasks/exec-review-prep.md \u{1b}[201~",
              "typed as one bracketed paste: no Return after it")
        check(TerminalSession.bracketed("x\u{1b}[201~\r") == "\u{1b}[200~x[201~\u{1b}[201~", "a paste can't end itself early or press Return")
    }

    print("restore on relaunch (LR-58)")
    do {
        let tmp = FileManager.default.temporaryDirectory.appending(path: "duo-restore-\(UUID().uuidString).json")
        var r = RestoreState(); r.root = "/x/home"; r.project = "/x/home/a"
        r.projects = [.init(folder: "/x/home/a", sessions: ["s1"], consoleTab: "s1", documents: ["notes.md"], rightTab: "notes.md")]
        try JSONEncoder().encode(r).write(to: tmp)
        check(RestoreState.load(tmp) == r, "round-trips")
        var newer = r; newer.version = RestoreState.version + 1
        try JSONEncoder().encode(newer).write(to: tmp)
        check(RestoreState.load(tmp) == nil, "a file from a newer Duo is ignored")
        try Data("not json".utf8).write(to: tmp)
        check(RestoreState.load(tmp) == nil, "an unreadable file is ignored")
        check(RestoreState.file(root: "/x/home") != RestoreState.file(root: "/y/home") && RestoreState.file(root: nil).lastPathComponent == "restore-no-home.json",
              "one file per Home")
        try? FileManager.default.removeItem(at: tmp)
    }

    print("update notice")
    check(UpdateCheck.isNewer("0.1.10", than: "0.1.9") && UpdateCheck.isNewer("v0.2.0", than: "0.1.2") && !UpdateCheck.isNewer("0.1.2", than: "0.1.2"), "versions compare by number")
    check(UpdateCheck.isNewer("0.2.0", than: "0.2.0-rc.1") && !UpdateCheck.isNewer("0.2.0-rc.1", than: "0.2.0"), "a pre-release sorts below its release")

    print("stand-ins batch 2: plain kind names, download counts (DL-132 e, h)")
    check(FileKind.plainName(URL(fileURLWithPath: "/x/brief.pdf")) == "PDF" && FileKind.plainName(URL(fileURLWithPath: "/x/a.zip")) == "ZIP archive"
          && FileKind.plainName(URL(fileURLWithPath: "/x/d.key")) == "Keynote deck", "a file Duo can't show is named in plain words")
    check(FileKind.withArticle("ZIP archive", capital: true) == "A ZIP archive" && FileKind.withArticle("archive") == "an archive", "with its article")
    check(WebTab.RunningDownload(name: "r", done: 2_100_000, total: 8_400_000).count == "2.1 of 8.4 MB" && WebTab.RunningDownload(name: "r", done: 500, total: 900).count == "500 of 900 bytes",
          "a running download counts in the total's unit")

    check(ChatLinkWords.words(URL(string: "duo-file:docs/refunds/flows.md?line=42")!) == "Open flows.md at line 42 in Duo"
          && ChatLinkWords.words(URL(string: "https://stripe.com/docs")!) == "https://stripe.com/docs", "a chat link's status line names its file and line, or its address (DL-132 g)")

    print("update question: the release's notes in a box, Later at the left (DL-132 b)")
    do {
        let md = "## What's new\n\n**Group**\n- **Closing a busy tab asks first.** Detail here.\n* Drops use `Undo`. More words.\n1. See [the guide](https://x.y).\n\n## Install\n- not shown\n"
        check(UpdateCheck.notesLines(md) == ["• Closing a busy tab asks first.", "• Drops use Undo.", "• See [the guide](https://x.y)."], "notes become the bullets' bold leads, or first sentences (\(UpdateCheck.notesLines(md)))")
        let fx = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/release-notes")
        let real = ["0.2.18", "0.2.19", "0.2.20"].map { (try? String(contentsOf: fx.appendingPathComponent("\($0).md"), encoding: .utf8)) ?? "" }
        let lines = real.map(UpdateCheck.notesLines)
        check(lines.allSatisfy { !$0.isEmpty && !$0.contains { $0.contains("**") || $0.contains("macOS 26") || $0.contains("Open the DMG") || $0.hasPrefix("and ") } },
              "real notes of 0.2.18-0.2.20 give every bullet, no Requirements or Install, no cap (\(lines.map(\.count)))")
        check(lines[2].count == 9 && lines[2].first == "• Directors work without Duo open." && lines[2].last?.hasPrefix("• `duo2") == false && lines[2].last?.hasPrefix("• ") == true,
              "0.2.20 lists all 9 bullets (\(lines[2]))")
        do {   // links stay links (F-406)
            let u = "https://e.x/a.mp4"
            let one = UpdateCheck.notesLines("## What's new\n- **Review in Markdown** ([video](\(u))). Detail [ignored](https://no.pe).")
            let two = UpdateCheck.notesLines("## What's new\n- **Both** ([video](\(u)), [page](https://e.x/p)). Detail.")
            let inLead = UpdateCheck.notesLines("## What's new\n- **Read the [guide](\(u)) first.** Detail.")
            let plain = UpdateCheck.notesLines("## What's new\n- **No links here** (just words). Detail [x](https://no.pe).")
            check(one == ["• Review in Markdown ([video](\(u)))."] && UpdateCheck.noteLinks(one[0]).map(\.text) == ["video"], "a link after the bold lead stays (\(one))")
            check(two == ["• Both ([video](\(u)), [page](https://e.x/p))."] && UpdateCheck.noteLinks(two[0]).count == 2, "two links stay (\(two))")
            check(inLead == ["• Read the [guide](\(u)) first."], "a link in the bold lead stays (\(inLead))")
            check(plain == ["• No links here."] && UpdateCheck.noteLinks(plain[0]).isEmpty, "no links, none drawn (\(plain))")
            check(UpdateCheck.plainNote(one[0]) == "• Review in Markdown (video <\(u)>).", "duo2 prints text <url> (\(UpdateCheck.plainNote(one[0])))")
            let rn = UpdateCheck.notesLines((try? String(contentsOf: fx.appendingPathComponent("0.2.21.md"), encoding: .utf8)) ?? "")
            check(rn.first?.hasPrefix("• Review in Markdown ([video](https://github.com/dudgeon/duo-v2/releases/download/v0.2.21/") == true, "0.2.21's real notes keep the video link (\(rn.first ?? "none"))")
        }
        check(UpdateCheck.notesLines("").isEmpty && UpdateCheck.notesLines("Fixed things.\nNo list here.").isEmpty && UpdateCheck.notesLines("## What's new\n**x** [broken](").count == 0
              && UpdateCheck.notesLines("- **\n- ****\n- ").isEmpty, "no notes, prose only or malformed give no lines, so the question reads as before")
        let r = UpdateCheck.Release(version: "0.1.9", page: URL(string: "https://example.com")!, notes: md)
        if case .offer(let o) = UpdateCheck.plan(latest: r, current: "0.1.8", installWritable: true, sparkle: true, folder: "/Applications") {
            let q = UpdateCheck.question(o, openPage: {}, installNow: {}, later: {})
            check(q.notes.count == 3 && q.leadingCancel && q.choices.first?.label == "Later", "the question carries the notes and puts Later first, apart")
        } else { check(false, "a newer release is offered") }
    }

    print("update question: Open Releases Page, Install Now, Later (DL-114)")
    do {
        let page = URL(string: "https://github.com/dudgeon/duo-v2/releases/tag/v0.1.9")!
        let r = UpdateCheck.Release(version: "0.1.9", page: page)
        func plan(_ latest: UpdateCheck.Release?, _ current: String = "0.1.8", writable: Bool, sparkle: Bool = true, user: Bool = true) -> UpdateCheck.Plan {
            UpdateCheck.plan(latest: latest, current: current, installWritable: writable, sparkle: sparkle, folder: "/Applications", userInitiated: user)
        }
        func labels(_ q: DuoQuestion) -> [String] { q.choices.map(\.label) }
        func defaultLabel(_ q: DuoQuestion) -> String? { q.choices.first(where: \.isDefault)?.label }
        func ask(_ p: UpdateCheck.Plan) -> DuoQuestion? {
            guard case .offer(let o) = p else { return nil }
            return UpdateCheck.question(o, openPage: {}, installNow: {}, later: {})
        }

        // Writable: Install Now is the default, Open Releases Page beside it.
        let w = plan(r, writable: true)
        check(w == .offer(.init(version: "0.1.9", current: "0.1.8", page: page, needsAdmin: false, canInstallNow: true, folder: "/Applications")),
              "writable: a newer release is offered, no password needed")
        if let q = ask(w) {
            check(q.title == "Duo 0.1.9 is available." && q.paragraphs.first == "You have 0.1.8.", "writable: the title names the version, then what you have")
            check(labels(q) == ["Later", "Open Releases Page", "Install Now"] && defaultLabel(q) == "Install Now" && q.choices.first?.isCancel == true,
                  "writable: Install Now is the default, Later is Escape")
            check(!q.paragraphs.joined().contains("administrator"), "writable: no mention of a password")
        } else { check(false, "writable: asks") }

        // Not writable: say so, and Open Releases Page is the default.
        let n = plan(r, writable: false)
        if let q = ask(n) {
            check(q.paragraphs.contains { $0.hasPrefix("Installing it here needs an administrator password") && $0.contains("`/Applications`") },
                  "not writable: the question says installing here needs an administrator password")
            check(labels(q) == ["Later", "Install Now", "Open Releases Page"] && defaultLabel(q) == "Open Releases Page",
                  "not writable: Open Releases Page is the default, Install Now still offered")
        } else { check(false, "not writable: asks") }

        // Up to date and unreachable: no question (Sparkle answers as before).
        check(plan(r, "0.1.9", writable: false) == .upToDate(current: "0.1.9", page: page) && plan(r, "0.2.0", writable: true) == .upToDate(current: "0.2.0", page: page),
              "up to date: no offer")
        check(plan(nil, writable: true) == .unreachable && plan(nil, writable: false) == .unreachable, "GitHub unreachable: no offer")

        // Without Sparkle (development and scripted builds) only the releases page is offered.
        if let q = ask(plan(r, writable: true, sparkle: false)) {
            check(labels(q) == ["Later", "Open Releases Page"] && defaultLabel(q) == "Open Releases Page", "no Sparkle: Open Releases Page and Later only")
        } else { check(false, "no Sparkle: asks") }
        check(ask(plan(r, "0.0.1", writable: true, sparkle: true)).map(labels) == ["Later", "Open Releases Page"]
              && ask(plan(r, "0.0.1", writable: true)).map { $0.paragraphs.first } == "You have a development build.",
              "a development build is offered the latest, never Install Now")

        // duo2 update's answer names the releases page and the password.
        let sw = UpdateCheck.summary(w, installedAt: "/Applications/Duo.app", installWritable: true, sparkle: true)
        let sn = UpdateCheck.summary(n, installedAt: "/Applications/Duo.app", installWritable: false, sparkle: true)
        let su = UpdateCheck.summary(.unreachable, installedAt: "/Applications/Duo.app", installWritable: false, sparkle: true)
        check(sw.contains("Releases page: \(page.absoluteString)") && sw.contains("needs no administrator password"), "duo2 update, writable: the page and no password")
        check(sn.contains("Releases page: \(page.absoluteString)") && sn.contains("needs an administrator password"), "duo2 update, not writable: the page and the password")
        check(su.hasPrefix("Couldn't reach GitHub") && su.contains("Releases page: https://github.com/dudgeon/duo-v2/releases\n"), "duo2 update, unreachable: every release's page")
        check(UpdateCheck.page(plan(r, "0.1.9", writable: true)) == page && UpdateCheck.page(.unreachable) == UpdateCheck.releasesList, "--open opens the release's page, or every release's")
        check(Invocation(["--open", "--json"]).has("open") && Invocation(["--open", "--json"]).json, "--open takes no value")

        // The writability test the probe and the question share.
        let tmpApp = FileManager.default.temporaryDirectory.appending(path: "duo-checks-\(UUID().uuidString)/Duo.app")
        try FileManager.default.createDirectory(at: tmpApp.appending(path: "Contents/Helpers"), withIntermediateDirectories: true)
        check(InstallLocation.app(containing: tmpApp.appending(path: "Contents/Helpers/duo2"))?.lastPathComponent == "Duo.app"
              && InstallLocation.app(containing: URL(fileURLWithPath: "/usr/bin/true")) == nil, "the app around a helper, none outside one")
        check(InstallLocation.canReplace(tmpApp), "an app in a folder you own can be replaced")
        check(!InstallLocation.canReplace(URL(fileURLWithPath: "/System/Applications/Calculator.app")), "an app in a folder you can't write can't")
        try? FileManager.default.removeItem(at: tmpApp.deletingLastPathComponent())
    }

    print("browser tabs: allowed sites (DL-3)")
    do {
        let list = ["example.com", "docs.google.com"]
        check(AllowedSites.allows(URL(string: "https://example.com/a")!, list: list) && AllowedSites.allows(URL(string: "https://www.example.com")!, list: list),
              "a host allows itself and its subdomains")
        check(!AllowedSites.allows(URL(string: "https://notexample.com")!, list: list) && !AllowedSites.allows(URL(string: "https://google.com")!, list: list),
              "lookalikes and parents aren't allowed")
        check(AllowedSites.allows(URL(string: "http://localhost:3000")!, list: []) && AllowedSites.allows(URL(string: "http://app.localhost")!, list: []),
              "localhost is always allowed")
        check(AllowedSites.url(from: "example.com/x")?.absoluteString == "https://example.com/x" && AllowedSites.url(from: "localhost:8080")?.absoluteString == "http://localhost:8080"
              && AllowedSites.url(from: "two words") == nil, "the address field reads hosts, localhost and URLs")
        let f = FileManager.default.temporaryDirectory.appending(path: "duo-sites-\(UUID().uuidString).txt")
        check(AllowedSites.add("www.Example.com", to: f) && !AllowedSites.add("example.com", to: f) && AllowedSites.load(f) == ["example.com"], "allow list adds once, without www")
        try? FileManager.default.removeItem(at: f)

        // DL-178: a tab's file: pages stay inside its project's folders.
        let proj = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "duo-fileroot-\(UUID().uuidString)")
        let outside = proj.deletingLastPathComponent().appending(path: "duo-fileroot-out-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: proj, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try? FileManager.default.createSymbolicLink(at: proj.appending(path: "escape"), withDestinationURL: outside)
        check(AllowedSites.allows(proj.appending(path: "a.html"), fileRoots: [proj]) && AllowedSites.allows(proj.appending(path: "sub/b.html"), fileRoots: [proj]),
              "a file in the project's folder is allowed")
        check(!AllowedSites.allows(URL(fileURLWithPath: "/etc/hosts"), fileRoots: [proj]) && !AllowedSites.allows(proj.deletingLastPathComponent().appending(path: "x.html"), fileRoots: [proj])
              && !AllowedSites.allows(URL(fileURLWithPath: proj.path + "-sibling/a.html"), fileRoots: [proj]),
              "a file outside the project's folder, or in a sibling that shares its prefix, is not")
        check(!AllowedSites.allows(proj.appending(path: "escape/secret.html"), fileRoots: [proj]), "a symlink out of the project doesn't lead outside it")
        check(!AllowedSites.allows(URL(fileURLWithPath: "/etc/hosts"), fileRoots: []), "a tab with no folder reads no files")
        try? FileManager.default.removeItem(at: proj)
        try? FileManager.default.removeItem(at: outside)
    }

    print("browser tabs: lifetimes (C-83)")
    do {
        // A closed tab is released: WebKit retained the tab through its script handler before.
        weak var closed: WebTab?
        weak var closedView: AnyObject?
        autoreleasepool {
            let tab = WebTab(id: "web:check1")
            closed = tab; closedView = tab.webView
            tab.close()
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        check(closed == nil, "a closed browser tab is released")
        check(closedView == nil, "a closed browser tab's web view is released")
        weak var dropped: WebTab?
        autoreleasepool { dropped = WebTab(id: "web:check2") }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        check(dropped == nil, "a tab dropped without close() is released too: its script handlers hold it weakly")

        let lazy = WebTab(id: "web:check3")
        let page = URL(string: "http://localhost:9/x")!
        lazy.defer_(page)
        check(lazy.deferred == page && lazy.url == page && lazy.webView.url == nil && lazy.address == page.absoluteString, "a restored tab keeps its address and loads nothing")
        lazy.loadIfDeferred()
        check(lazy.deferred == nil, "showing a restored tab takes its page")
        lazy.close()
    }

    print("browser basics (DL-124)")
    do {
        let dir = URL(fileURLWithPath: "/tmp/dl")
        var taken: Set<String> = []
        let exists = { (u: URL) in taken.contains(u.lastPathComponent) }
        check(DownloadNaming.unique("report.pdf", in: dir, exists: exists).lastPathComponent == "report.pdf", "a download keeps its own name when it's free")
        taken = ["report.pdf"]
        check(DownloadNaming.unique("report.pdf", in: dir, exists: exists).lastPathComponent == "report 2.pdf", "a clash is named as Finder does: name 2.ext")
        taken = ["report.pdf", "report 2.pdf", "report 3.pdf"]
        check(DownloadNaming.unique("report.pdf", in: dir, exists: exists).lastPathComponent == "report 4.pdf", "and counts on past the names taken")
        taken = ["a.tar.gz", "README"]
        check(DownloadNaming.unique("a.tar.gz", in: dir, exists: exists).lastPathComponent == "a 2.tar.gz"
              && DownloadNaming.unique("README", in: dir, exists: exists).lastPathComponent == "README 2", "a double extension stays together; no extension gets a bare number")
        check(DownloadNaming.clean("../x/y:z") == "-x-y-z" && DownloadNaming.clean("  ") == "download" && DownloadNaming.clean(".env") == "env",
              "a suggested name can't leave the folder, hide, or be empty")

        let zf = FileManager.default.temporaryDirectory.appending(path: "duo-zoom-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: zf) }
        var z = ZoomStore(file: zf)
        check(z.level(for: URL(string: "https://docs.google.com/d/1")) == 1.0, "a site starts at 100%")
        z.set(1.25, for: URL(string: "https://www.example.com/a"))
        check(ZoomStore(file: zf).level(for: URL(string: "https://example.com/b")) == 1.25, "the zoom is remembered for the site, www or not, across launches")
        check(ZoomStore(file: zf).level(for: URL(string: "http://localhost:8080/")) == 1.0 && ZoomStore.site(URL(string: "http://localhost:8080/x")) == "localhost:8080",
              "localhost ports are separate sites")
        z.set(1.0, for: URL(string: "https://example.com"))
        check(ZoomStore(file: zf).levels.isEmpty, "back at 100% the site is forgotten")
        check(ZoomStore.zoomIn(1.0) == 1.1 && ZoomStore.zoomOut(1.0) == 0.9 && ZoomStore.zoomIn(3.0) == 3.0 && ZoomStore.zoomOut(0.5) == 0.5
              && ZoomStore.zoomIn(1.17) == 1.25, "⌘+ and ⌘- step through Safari's levels and stop at the ends")
        check(ZoomStore.parse("125%", current: 1) == 1.25 && ZoomStore.parse("in", current: 1) == 1.1 && ZoomStore.parse("reset", current: 2) == 1.0
              && ZoomStore.parse("900", current: 1) == nil && ZoomStore.parse("big", current: 1) == nil, "duo2 browser zoom reads percents, in, out and reset")

        let openers = ["web:p1": "web:a", "web:p2": "web:a"]
        check(PopupPlacement.index(in: ["x.md", "web:a", "web:b"], opener: "web:a", openers: [:]) == 2, "a popup's tab goes right after its opener")
        check(PopupPlacement.index(in: ["web:a", "web:p1", "web:b"], opener: "web:a", openers: openers) == 2, "after the opener's other popups")
        check(PopupPlacement.index(in: ["web:b"], opener: "web:gone", openers: [:]) == 1, "at the end if the opener is gone")
        check(PopupPlacement.after(closing: "web:p2", in: ["web:a", "web:b", "web:p2"], openers: openers) == "web:a", "closing a popup shows its opener")
        check(PopupPlacement.after(closing: "web:b", in: ["web:a", "web:b", "web:c"], openers: openers) == "web:a"
              && PopupPlacement.after(closing: "web:c", in: ["web:a", "web:c"], openers: [:]) == "web:a"
              && PopupPlacement.after(closing: "web:a", in: ["web:a", "web:b", "web:c"], openers: [:]) == "web:b"
              && PopupPlacement.after(closing: "web:a", in: ["web:a"], openers: [:]) == nil, "closing a tab shows its left neighbour, the new first tab if the first closes (ENH-144)")
        check(DuoCommand.printPage.shortcut == KeyboardShortcut("p", modifiers: .command) && DuoCommand.actualSize.shortcut == KeyboardShortcut("0", modifiers: .command)
              && DuoCommand.allCases.filter { $0.shortcut == KeyboardShortcut("0", modifiers: .command) || $0.shortcut == KeyboardShortcut("p", modifiers: .command)
                                                || $0.shortcut == KeyboardShortcut("-", modifiers: .command) || $0.shortcut == KeyboardShortcut("+", modifiers: .command) }.count == 4,
              "⌘P ⌘+ ⌘- ⌘0 are the browser's alone in the chord map")
    }

    print("web views say they're Safari (F-117)")
    do {
        let os27 = OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0)
        check(WebUserAgent.token(safariVersion: "27.0.1", os: os27) == "Version/27.0 Safari/605.1.15", "the token carries the installed Safari's major.minor")
        check(WebUserAgent.token(safariVersion: nil, os: os27) == "Version/27.0 Safari/605.1.15"
              && WebUserAgent.token(safariVersion: "junk", os: OperatingSystemVersion(majorVersion: 26, minorVersion: 1, patchVersion: 0)) == "Version/26.1 Safari/605.1.15",
              "without Safari's version, macOS 26 and later name it after the system")
        check(WebUserAgent.applicationName.hasPrefix("Version/") && WebUserAgent.applicationName.hasSuffix(" Safari/605.1.15"), "this Mac gets a Safari token")
        let made = (try? FileManager.default.subpathsOfDirectory(atPath: repoRoot().appending(path: "Sources").path)) ?? []
        let bare = made.filter { $0.hasSuffix(".swift") && !$0.hasPrefix("DuoChecks/") }.filter { p in
            let s = (try? String(contentsOf: repoRoot().appending(path: "Sources/" + p), encoding: .utf8)) ?? ""
            return s.contains("WKWebView(frame:") || s.contains("= WKWebView(")
        }
        check(bare.isEmpty, "every web view is a DuoWebView, so none sends the bare user agent\(bare.isEmpty ? "" : ": \(bare)")")
    }

    print("ordering")
    check(WaitTime("1h") > WaitTime("12m") && WaitTime("3d") > WaitTime("1h") && WaitTime("now") < WaitTime("4m"), "wait times")
    check(SessionState.allCases.sorted() == [.needsYou, .readyForReview, .working, .idle, .resolved], "states most urgent first")

    print("target states")
    let project = AppModel(fixture: f)
    TargetState.project.apply(to: project)
    check(project.needsYouElsewhere.count == 2, "chip counts only other projects (2 need you)")
    let zoom4 = AppModel(fixture: f)
    TargetState.flowZoom4.apply(to: zoom4)
    check(zoom4.fixture.counts.needsYou == 2 && zoom4.fixture.counts.working == 5, "flow-zoom-4 counts: 2 need you, 5 working")
    check(zoom4.fixture.needsYou.map(\.name) == ["Morning triage", "PRD v2 edits"], "flow-zoom-4 action column one card shorter")
    check(zoom4.selectedActionSession == "checkout-redesign/PRD v2 edits", "flow-zoom-4 selection")

    print("navigation")
    let nav = AppModel(fixture: f)
    TargetState.overview.apply(to: nav)
    nav.open(project: "checkout-redesign")
    check(nav.altitude == .project("checkout-redesign"), "tile opens the project")
    check(nav.consoleTab == "PRD v2 edits" && nav.rightTab == "docs/prd-v2.md", "opens on the session that needs you and its document [P]")
    check(nav.selectedSidebarItem == "PRD v2" && nav.expandedGroups.contains("PRD v2"), "its group is selected and expanded")
    check(nav.needsYouElsewhere.count == 2, "chip: 2 need you elsewhere")
    nav.togglePeek()
    check(nav.peekOpen && nav.peekSelection == "home/Morning triage", "peek opens on the longest wait")
    nav.movePeekSelection(by: 1)
    check(nav.peekSelection == "onboarding-v3/Copy review pass 2", "down arrow moves the peek selection")
    nav.movePeekSelection(by: 5)
    check(nav.peekSelection == "onboarding-v3/Copy review pass 2", "selection stops at the last card")
    nav.jumpToPeekSelection()
    check(nav.altitude == .project("onboarding-v3") && nav.consoleTab == "Copy review pass 2" && !nav.peekOpen, "cmd-return jumps into that project on that session")
    nav.zoomOut()
    check(nav.altitude == .allProjects && nav.selectedActionSession == "onboarding-v3/Copy review pass 2", "zooming out selects the session last in (flow-zoom-4)")
    nav.open(project: "checkout-redesign")
    nav.goHome()
    check(nav.altitude == .project(nav.fixture.home?.name ?? "") && nav.consoleTab == "Morning triage", "shift-cmd-H: Home's page, on the session that needs you (DL-336)")
    let tiles = AppModel(fixture: f)
    tiles.boardGroup = .folder   // the folder bands' arrow keys (DL-104); the activity Board's are checked in boardActivityChecks
    tiles.moveTileFocus(dx: 0, dy: 0)
    check(tiles.focusedTile == "home", "first arrow focuses the first tile: Home's, in a column of its own (DL-104)")
    tiles.moveTileFocus(dx: 1, dy: 0)
    tiles.moveTileFocus(dx: 0, dy: 1)
    check(tiles.focusedTile == "refunds-api-spec", "down moves within a topic column")
    tiles.moveTileFocus(dx: 1, dy: 0)
    check(tiles.focusedTile == "pricing-experiment-q4", "right moves to the next topic, nearest row")
    tiles.moveTileFocus(dx: 1, dy: 0)
    check(tiles.focusedTile == "api-deprecations", "right clamps to the last row of a shorter column")
    let chords = DuoCommand.allCases.compactMap(\.shortcut).map { "\($0.key.character)\($0.modifiers.rawValue)" }
    check(chords.count == Set(chords).count, "no two commands share a chord")

    print("claude storage")
    check(ClaudeStorage.encode("/Users/geoff/repos/duo-v2") == "-Users-geoff-repos-duo-v2", "encode: slashes")
    check(ClaudeStorage.encode("/w/a.b_c d") == "-w-a-b-c-d", "encode: dots, underscores, spaces")
    check(ClaudeStorage.encode("/w/ünï-côde") == "-w--n--c-de", "encode: non-ASCII one dash per code point")
    let long = "/Users/geoff/" + String(repeating: "deep-folder/", count: 40)
    check(ClaudeStorage.encode(long).count > 200 && ClaudeStorage.encode(long).hasPrefix(String(ClaudeStorage.encode(String(long.prefix(300))).prefix(200)) + "-"), "encode: over 200 chars truncates and hashes")
    let cal = ClaudeStorage.calibrate()
    print("    calibration against ~/.claude/projects: \(cal.matched)/\(cal.checked) folders match, \(cal.collisions) collisions, \(cal.mismatches.count) mismatches")
    for m in cal.mismatches.prefix(5) { print("      ✘ \(m.folder) ← \(m.cwd) encodes to \(m.encoded)") }
    check(cal.ok, "encoder self-calibration on this machine")

    print("frontmatter")
    let fm = Frontmatter.parse("---\r\ntype: project\r\ntitle: \"Checkout, redesign\"\r\ntags: [a, \"b, c\"]\r\nwaiting_on:\r\n  - Priya\r\n  - \"[Legal](../people/legal.md)\"\r\n# a comment\r\nhealth: on-track\r\n---\r\nBody text\r\n")
    check(fm.string("type") == "project" && fm.string("title") == "Checkout, redesign", "scalars, quoted with a comma, CRLF")
    check(fm.list("tags") == ["a", "b, c"], "inline list with a quoted comma")
    check(fm.list("waiting_on") == ["Priya", "[Legal](../people/legal.md)"], "block list, quoted markdown link")
    check(fm.body == "Body text\n", "body after the fence")
    check(Frontmatter.parse("No frontmatter\n").values.isEmpty, "no fence: no values, no failure")

    print("project discovery")
    let ws = FileManager.default.temporaryDirectory.appending(path: "duo-checks-\(UUID().uuidString)")
    func write(_ rel: String, _ text: String) throws {
        let u = ws.appending(path: rel)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: u, atomically: true, encoding: .utf8)
    }
    try write("payments/checkout-redesign/PROJECT.md", "---\ntype: project\ngoal: Cut guest-checkout abandonment 15% by Q1\nhealth: on-track\nnext: Exec review Oct 14\n---\n")
    try write("payments/checkout-redesign/docs/inner/PROJECT.md", "---\ngoal: nested, ignored\n---\n")
    try write("growth/onboarding-v3/PROJECT.md", "---\ngoal: Lift day-7 activation to 40%\nhealth: at-risk\n---\n")
    try write("home/HOME.md", "---\ntype: home\ngoal: Triage\n---\n")
    try write("old-home/HOME.md", "---\ntype: home\n---\n")
    try write("node_modules/x/PROJECT.md", "---\n---\n")
    let found = ProjectDiscovery.scan(root: ws)
    check(Set(found.map(\.project.name)) == ["checkout-redesign", "inner", "onboarding-v3", "home", "old-home"], "finds projects, nested ones and homes; skips node_modules")
    check(found.first { $0.project.name == "inner" }?.project.topic == "payments", "a project inside a project sits beside it, in its topic (DL-89)")
    let checkout = found.first { $0.project.name == "checkout-redesign" }?.project
    check(checkout?.topic == "payments" && checkout?.health == "On track" && checkout?.next == "Exec review Oct 14", "topic from parent folder, health label, next")
    let homes = ProjectDiscovery.chooseHome(found, remembered: ws.appending(path: "home").path)
    check(homes.home?.project.name == "home" && homes.contested, "two HOME.md: the remembered one wins, flagged as contested (DL-42)")
    try? FileManager.default.removeItem(at: ws)

    print("home as container, topics by folder (DL-82..85)")
    do {
        let base = FileManager.default.temporaryDirectory.appending(path: "duo-home-\(UUID().uuidString)").resolvingSymlinksInPath()
        let hw = base.appending(path: "work")
        func put(_ rel: String, _ text: String = "---\n---\n") throws {
            let u = base.appending(path: rel)
            try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: u, atomically: true, encoding: .utf8)
        }
        try put("work/HOME.md")
        try put("work/checkout/PROJECT.md")
        try put("work/payments/refunds/PROJECT.md")
        try FileManager.default.createDirectory(at: hw.appending(path: "scratch"), withIntermediateDirectories: true)
        try put("outside/repo/PROJECT.md")
        try FileManager.default.createDirectory(at: base.appending(path: "outside/repo/src"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: base.appending(path: "outside/loose"), withIntermediateDirectories: true)
        let hist: [(id: String, transcript: URL, cwd: String)] = [
            ("h-home", base.appending(path: "t1.jsonl"), hw.path),
            ("h-scratch", base.appending(path: "t2.jsonl"), hw.appending(path: "scratch").path),
            ("h-checkout", base.appending(path: "t3.jsonl"), hw.appending(path: "checkout/src").path),
            ("h-repo", base.appending(path: "t4.jsonl"), base.appending(path: "outside/repo/src").path),
            ("h-loose", base.appending(path: "t5.jsonl"), base.appending(path: "outside/loose").path),
        ]
        var c = LiveSnapshot.Context(root: hw)
        c.includeHistory = false
        c.historyOverride = hist
        let (hs, _, _) = LiveSnapshot.build(c, beacons: [])
        let byId = { (id: String) in hs.sessions.first { $0.sessionId == id }?.project }
        let outsideLabel = ProjectDiscovery.topic(for: base.appending(path: "outside/loose"), root: hw)
        check(hs.home?.name == "work", "HOME.md at the root makes the root Home (DL-85)")
        check(byId("h-home") == "work" && byId("h-scratch") == "scratch" && byId("h-checkout") == "checkout",
              "Home holds only its own folder's sessions; a folder inside it is listed as a folder; deepest project wins")
        check(byId("h-repo") == "repo" && byId("h-loose") == "loose", "outside Home: a PROJECT.md above the cwd makes a project; other folders listed (DL-82)")
        check(hs.projects.first { $0.name == "checkout" }?.topic == "" && hs.projects.first { $0.name == "refunds" }?.topic == "payments"
              && hs.projects.first { $0.name == "scratch" }?.topic == "", "in Home: unlabelled when directly in it, else the folder it sits in (DL-83)")
        check(hs.projects.first { $0.name == "repo" }?.topic == outsideLabel && outsideLabel.hasSuffix("/outside"), "outside Home: grouped by parent folder path")
        check(hs.topics == ["", "payments", outsideLabel], "columns: Home's root projects, Home's topics, then outside folders")
        var none = c
        none.root = nil
        let (ns, _, _) = LiveSnapshot.build(none, beacons: [])
        check(ns.home == nil && Set(ns.sessions.compactMap(\.sessionId)) == Set(hist.map(\.id)), "no Home: every session still listed (DL-82)")
        check(ns.projects.first { $0.name == "checkout" }?.topic == ProjectDiscovery.topic(for: hw.appending(path: "checkout"), root: nil)
              && ns.projects.first { $0.name == "checkout" }?.isFolderOnly == false, "no Home: projects found from the sessions' folders, grouped by parent")
        check(ProjectDiscovery.topic(for: FileManager.default.homeDirectoryForCurrentUser.appending(path: "repos/duo"), root: nil) == "~/repos",
              "a folder in ~/repos is labelled ~/repos")
        try? FileManager.default.removeItem(at: base)
    }

    print("attention")
    func beacon(_ status: String, _ waiting: String? = nil) -> Beacon {
        Beacon(pid: 1, sessionId: "s", cwd: "/", name: nil, status: status, waitingFor: waiting, statusUpdatedAt: nil, entrypoint: nil, kind: nil)
    }
    check(Attention.state(for: beacon("waiting", "input needed")) == (.needsYou, .question), "waiting for input: needs you, question")
    check(Attention.state(for: beacon("waiting", "permission prompt")) == (.needsYou, .permission), "waiting for permission: needs you, permission")
    check(Attention.state(for: beacon("busy")).0 == .working, "busy: working")
    check(Attention.state(for: beacon("idle"), lastStopMessage: "Move saved cards into scope?").0 == .needsYou, "idle after a question: needs you")
    check(Attention.state(for: beacon("idle"), lastStopMessage: "Done.").0 == .idle, "idle after a statement: idle")
    let now = Date(timeIntervalSince1970: 10_000)
    check(Attention.waitText(since: 9_990_000, now: now) == "now" && Attention.waitText(since: 9_760_000, now: now) == "4m", "wait text")
    check(!Beacon.readAll().isEmpty, "reads live beacons on this machine")

    print("session index and live snapshot")
    let lw = FileManager.default.temporaryDirectory.appending(path: "duo-live-\(UUID().uuidString)")
    let proj = lw.appending(path: "payments/checkout-redesign")
    try FileManager.default.createDirectory(at: proj, withIntermediateDirectories: true)
    try "---\ngoal: \"Cut abandonment\"\nhealth: at-risk\n---\n".write(to: proj.appending(path: "PROJECT.md"), atomically: true, encoding: .utf8)
    try FileManager.default.createDirectory(at: lw.appending(path: "home"), withIntermediateDirectories: true)
    try "# Home\n".write(to: lw.appending(path: "home/HOME.md"), atomically: true, encoding: .utf8)
    var idx = SessionIndex()
    idx.sessions = [.init(sessionId: "aaaa-filed"), .init(sessionId: "bbbb-archived")]
    idx.sessions[1].archived = true
    idx.groups = [.init(name: "PRD v2", sessions: ["aaaa-filed", "cccc-live"])]
    try idx.save(project: proj)
    let saved = try Data(contentsOf: SessionIndex.url(for: proj))
    let mtime = try FileManager.default.attributesOfItem(atPath: SessionIndex.url(for: proj).path)[.modificationDate] as? Date
    Thread.sleep(forTimeInterval: 0.02)
    try idx.save(project: proj)
    let mtime2 = try FileManager.default.attributesOfItem(atPath: SessionIndex.url(for: proj).path)[.modificationDate] as? Date
    check(SessionIndex.load(project: proj) == idx, "index round-trips")
    check(mtime == mtime2 && String(decoding: saved, as: UTF8.self).hasSuffix("}\n"), "byte-equal index isn't rewritten (LDI-39)")
    check(SessionIndex.load(project: lw) == SessionIndex(), "missing index reads as empty")
    let live = Beacon(pid: 1, sessionId: "cccc-live", cwd: proj.appending(path: "docs").path, name: "PRD v2 edits",
                      status: "waiting", waitingFor: "input needed", statusUpdatedAt: Date().timeIntervalSince1970 * 1000 - 240_000,
                      entrypoint: "cli", kind: nil, nameSource: "user")
    let (snap, folders, _) = LiveSnapshot.build(noHistory(lw), beacons: [live])
    let ss = snap.sessions(inProject: "checkout-redesign")
    check(ss.map(\.sessionId) == ["aaaa-filed", "cccc-live"], "filed sessions plus live ones attributed by cwd; archived hidden")
    check(ss.last?.name == "PRD v2 edits" && ss.last?.state == .needsYou && ss.last?.wait == "4m", "beacon gives name, state, wait")
    check(snap.projects.first { $0.name == "checkout-redesign" }?.health == "At risk"
          && snap.projects.first { $0.name == "checkout-redesign" }?.topic == "payments", "project from PROJECT.md: health, topic")
    check(snap.projects.first { $0.isHome == true }?.name == "home" && folders["home"] != nil, "Home from HOME.md")
    check(snap.groups.first?.sessions.last == "PRD v2 edits" && snap.groups.first?.sessions.first?.hasPrefix("Session ") == true,
          "groups resolve ids to names; a never-used session shows its start time (DL-90)")
    check(snap.counts.needsYou == 1 && snap.counts.idle == 1, "counts")
    let quiet = Beacon(pid: 1, sessionId: "aaaa-filed", cwd: proj.path, name: nil, status: "idle", waitingFor: nil,
                       statusUpdatedAt: nil, entrypoint: "cli", kind: nil)
    check(LiveSnapshot.build(noHistory(lw), beacons: [live, quiet]).0.counts.idle == 0, "a running, quiet session isn't counted as resumable")
    // `/cd`: a filed session running in another project's folder is listed there and moves (F-32).
    let other = lw.appending(path: "growth/onboarding")
    try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
    try "---\ngoal: x\n---\n".write(to: other.appending(path: "PROJECT.md"), atomically: true, encoding: .utf8)
    let moved = Beacon(pid: 1, sessionId: "aaaa-filed", cwd: other.path, name: nil, status: "idle", waitingFor: nil,
                       statusUpdatedAt: nil, entrypoint: "cli", kind: nil)
    // C-79: the refresh's clock stamp alone isn't a change.
    let (snapFirst, _, _) = LiveSnapshot.build(noHistory(lw), beacons: [live])
    Thread.sleep(forTimeInterval: 1.1)
    let (snapAgain, _, _) = LiveSnapshot.build(noHistory(lw), beacons: [live])
    check(snapAgain.now != snapFirst.now && snapAgain.sameApartFromClock(snapFirst), "a refresh with nothing new differs only in its clock, which apply() ignores (C-79)")
    // C-79: with an idle refresh no longer republishing `fixture`, views that print relative time read the model's minute
    // clock, not Date() (the sources are scanned: a new Date() in these spots would freeze its label).
    let srcRoot = repoRoot().appending(path: "Sources/DuoKit")
    func src(_ f: String) -> String { (try? String(contentsOf: srcRoot.appending(path: f), encoding: .utf8)) ?? "" }
    let tile = src("AllProjects/AllProjectsPanes.swift"), list = src("AllProjects/SessionList.swift")
    check(tile.contains("model.minute") && !tile.contains("now: Date().timeIntervalSince1970")
          && list.contains("listClock ?? minute") && src("AllProjects/MapLayout.swift").contains("now: minute.timeIntervalSince1970")
          && src("Project/RepoBlock.swift").components(separatedBy: "RepoLine.of(view, now: model.minute)").count == 3,
          "relative-time labels (tile, session list, map order, repo line) read the model's minute clock (C-79)")
    let (snap2, _, moves) = LiveSnapshot.build(noHistory(lw), beacons: [moved])
    check(snap2.sessions.first { $0.sessionId == "aaaa-filed" }?.project == "onboarding"
          && moves.map(\.sessionId) == ["aaaa-filed"] && moves.first?.to.lastPathComponent == "onboarding",
          "a session moved with /cd is listed in its new project, and its entry moves")
    // DL-59, DL-63, DL-64: history in place, folder projects, sticky user moves.
    let scratchFolder = lw.appending(path: "scratch")
    try FileManager.default.createDirectory(at: scratchFolder, withIntermediateDirectories: true)
    try "# notes".write(to: scratchFolder.appending(path: "CLAUDE.md"), atomically: true, encoding: .utf8)
    let fakeT = lw.appending(path: "fake.jsonl")
    try "{}".write(to: fakeT, atomically: true, encoding: .utf8)
    var hctx = noHistory(lw)
    hctx.historyOverride = [(id: "hist-in-project", transcript: fakeT, cwd: proj.path),
                            (id: "hist-orphan", transcript: fakeT, cwd: scratchFolder.path)]
    let (hs, hfolders, _) = LiveSnapshot.build(hctx, beacons: [])
    check(hs.sessions.first { $0.sessionId == "hist-in-project" }?.project == "checkout-redesign", "a past session in a project's folder is listed there (DL-59)")
    let orphanProject = hs.projects.first { $0.name == "scratch" }
    check(orphanProject?.isFolderOnly == true && orphanProject?.hasClaudeMD == true && hfolders["scratch"] != nil
          && hs.sessions.first { $0.sessionId == "hist-orphan" }?.project == "scratch", "a session from a non-project folder makes a folder entry, CLAUDE.md noted (DL-63)")
    check(hs.projectFiles["scratch"] == ["CLAUDE.md"], "a folder entry's tree lists its files, as a project's does (DL-63, F-88)")
    var moveIdx = SessionIndex.load(project: proj)
    moveIdx.sessions.append(.init(sessionId: "hist-orphan", provenance: "moved-by-user:scratch"))
    try moveIdx.save(project: proj)
    let (ms, _, mmoves) = LiveSnapshot.build(hctx, beacons: [])
    check(ms.sessions.first { $0.sessionId == "hist-orphan" }?.project == "checkout-redesign" && !mmoves.contains { $0.sessionId == "hist-orphan" }
          && ms.sessions(inProject: "scratch").isEmpty, "a session the user moved stays where it was filed (DL-64)")
    check(ms.projects.first { $0.name == "scratch" }?.hasClaudeMD == true, "its folder stays listed: it has a CLAUDE.md (DL-103)")
    try? FileManager.default.removeItem(at: lw)

    print("hooks")
    let ev = FileManager.default.temporaryDirectory.appending(path: "duo-ev-\(UUID().uuidString)")
    let settings = try HookEvents.settingsFile(for: "s1", in: ev)
    let sj = try JSONSerialization.jsonObject(with: Data(contentsOf: settings)) as? [String: Any]
    let stopCmd = (((sj?["hooks"] as? [String: Any])?["Stop"] as? [[String: Any]])?.first?["hooks"] as? [[String: Any]])?.first?["command"] as? String
    check(stopCmd != nil, "settings file has a Stop hook command")
    let allowed = ((sj?["sandbox"] as? [String: Any])?["network"] as? [String: Any])?["allowUnixSockets"] as? [String]
    check(allowed == [ControlEndpoint.defaultSocket], "settings allow exactly Duo's socket in the sandbox (DL-43)")
    // Run the real hook command the way Claude does: payload on stdin, pretty-printed.
    func fire(_ payload: String) {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.arguments = ["-c", stopCmd!]
        let pin = Pipe(); p.standardInput = pin; let out = Pipe(); p.standardOutput = out
        try? p.run(); pin.fileHandleForWriting.write(Data(payload.utf8)); try? pin.fileHandleForWriting.close(); p.waitUntilExit()
        check(out.fileHandleForReading.readDataToEndOfFile().isEmpty, "hook prints nothing (never answers a prompt)")
    }
    fire("{\n  \"hook_event_name\": \"UserPromptSubmit\", \"prompt\": \"hi\"\n}")
    fire(#"{"hook_event_name":"PermissionRequest","tool_name":"AskUserQuestion","tool_input":{"questions":[{"question":"Move saved cards into scope?","options":[{"label":"Yes"},{"label":"No"}]}]}}"#)
    var events = HookEvents.read("s1", in: ev)
    check(events.count == 2 && events[0].name == "UserPromptSubmit", "events append one per line, pretty payloads folded")
    var sum = HookEvents.summarize(events)
    check(sum?.kind == .pending && sum?.question == "Move saved cards into scope?" && sum?.options == ["Yes", "No"], "pending AskUserQuestion carries the verbatim question")
    fire(#"{"hook_event_name":"PostToolUse","tool_name":"AskUserQuestion"}"#)
    fire(###"{"hook_event_name":"Stop","last_assistant_message":"## Drafted the PRD section\nDetails…"}"###)
    events = HookEvents.read("s1", in: ev)
    sum = HookEvents.summarize(events)
    check(sum?.kind == .stopped && sum?.reason == .blocked, "answered, then the turn ended")
    func b(_ status: String, _ w: String? = nil) -> Beacon {
        Beacon(pid: 1, sessionId: "s1", cwd: "/", name: nil, status: status, waitingFor: w, statusUpdatedAt: 1000, entrypoint: nil, kind: nil)
    }
    fire(#"{"hook_event_name":"SessionStart","source":"resume"}"#)
    check(HookEvents.summarize(HookEvents.read("s1", in: ev))?.kind == .stopped, "resuming keeps the finished turn")
    let r = Attention.live(beacon: b("idle"), hooks: sum, seenAt: nil)
    check(r.state == .readyForReview && r.summary == "Drafted the PRD section", "finished turn: ready for review, headline as summary")
    check(Attention.live(beacon: b("idle"), hooks: sum, seenAt: sum!.at + 1).state == .idle, "seen after the turn: idle")
    check(HookEvents.headline("You prefer **red**.") == "You prefer red.", "summary drops bold markers")
    check(Attention.live(beacon: b("busy"), hooks: sum, seenAt: nil).state == .working, "busy beats hooks")
    check(Attention.live(beacon: b("waiting", "permission prompt"), hooks: nil, seenAt: nil).question == "Waiting for permission", "waiting without hooks: generic line")
    fire(#"{"hook_event_name":"UserPromptSubmit","prompt":"next"}"#)
    fire(#"{"hook_event_name":"Stop","last_assistant_message":"Done.\n\nShould I also update the FAQ?"}"#)
    let asked = Attention.live(beacon: b("idle"), hooks: HookEvents.summarize(HookEvents.read("s1", in: ev)), seenAt: nil)
    check(asked.state == .needsYou && asked.question == "Should I also update the FAQ?", "turn ending in a question: needs you, last paragraph")
    fire(#"{"hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"git push"}}"#)
    check(HookEvents.summarize(HookEvents.read("s1", in: ev))?.question == "Allow `git push`?", "permission prompt names the command")
    fire(#"{"hook_event_name":"PermissionRequest","tool_name":"Write","tool_input":{"file_path":"/x/refunds-note.md","content":"…"}}"#)
    check(HookEvents.summarize(HookEvents.read("s1", in: ev))?.question == "Allow Write to refunds-note.md?", "file permission names the file")
    fire(#"{"session_id":"s2-cleared","hook_event_name":"UserPromptSubmit","tool_input":{"note":"{\"session_id\": \"decoy\"}"}}"#)
    check(HookEvents.read("s2-cleared", in: ev).count == 1 && HookEvents.read("decoy", in: ev).isEmpty,
          "events follow the payload's session_id (/clear), first key only")
    // C-27: hooks fire together. 40 concurrent events of ~1 KB each must land as 40 whole lines.
    let stressPad = String(repeating: "x", count: 1100)
    DispatchQueue.concurrentPerform(iterations: 40) { n in
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.arguments = ["-c", stopCmd!]
        let pin = Pipe(); p.standardInput = pin
        try? p.run()
        pin.fileHandleForWriting.write(Data(#"{"session_id":"stress","hook_event_name":"Stop","last_assistant_message":"\#(n) \#(stressPad)"}"#.utf8))
        try? pin.fileHandleForWriting.close(); p.waitUntilExit()
    }
    let stressLines = (try? String(contentsOf: HookEvents.file(for: "stress", in: ev), encoding: .utf8))?.split(separator: "\n") ?? []
    check(stressLines.count == 40 && HookEvents.read("stress", in: ev).count == 40
          && Set(HookEvents.read("stress", in: ev).compactMap { $0.lastMessage?.split(separator: " ").first }).count == 40,
          "40 concurrent ~1 KB hook events: 40 lines, every one parses (one write each, C-27)")
    // C-79: the live refresh re-reads a log only when it changed.
    let sumA = HookEvents.summary(for: "s1", in: ev)
    check(sumA == HookEvents.summarize(HookEvents.read("s1", in: ev)), "summary(for:) equals summarize(read())")
    let reads0 = HookEvents.tailReads
    _ = HookEvents.summary(for: "s1", in: ev); _ = HookEvents.summary(for: "s1", in: ev)
    check(HookEvents.tailReads == reads0, "two builds with no change: 0 log parses (C-79)")
    fire(#"{"session_id":"s1","hook_event_name":"UserPromptSubmit","prompt":"again"}"#)
    fire(###"{"session_id":"s1","hook_event_name":"Stop","last_assistant_message":"## Fresh result"}"###)
    check(HookEvents.summary(for: "s1", in: ev)?.message == "## Fresh result" && HookEvents.tailReads == reads0 + 1, "an appended Stop updates the summary, one re-read")
    try? Data(#"{"at":1,"e":{"hook_event_name":"Stop","last_assistant_message":"rewritten"}}"#.utf8 + [10]).write(to: HookEvents.file(for: "s1", in: ev))
    check(HookEvents.summary(for: "s1", in: ev)?.message == "rewritten", "a truncated or rewritten log is re-read")
    check(HookEvents.summary(for: "no-such-log", in: ev) == nil, "no log: no summary")
    let store = TerminalStore()
    _ = store.session("old-id", command: .shell, cwd: NSTemporaryDirectory())
    store.rekey("old-id", to: "new-id")
    check(store.existing("old-id") == nil && store.existing("new-id")?.key == "new-id", "terminal re-keys to the new session id")
    store.terminateAll()
    try? FileManager.default.removeItem(at: ev)
    reapChecks()
    try pathChecks()
    try noteEditChecks()
    try editorChordChecks()
    try docSafetyChecks()
    try htmlViewerBlankChecks()
    try htmlEditChecks()
    try reviewChecks()
    try officeCommentChecks()
    try officeMarginChecks()
    try pdfChecks()
    taskPaneKeyChecks()
    dockBadgeChecks()
    try paneFocusChecks()
    try editorSetChecks()
    try editorWrapChecks()
    try splitDocsChecks()
    try formatBarChecks()
    try deckEditorChecks()
    try splitViewChecks()
    try tabOrderChecks()
    try appCoreChecks()
    try perfRegressionChecks()
    try multiWindowChecks()
    try newSessionChecks()
    try newSessionRowChecks()
    tabScrollChecks()
    shellTitleChecks()
    try gitChecks()
    try duoFilesMoveChecks()   // DuoFilesMoveChecks.swift: DL-259, Q-330
    try issueChecks()   // IssueChecks.swift: DL-226
    dockMenuChecks()

    print("titles")
    func rec(_ json: String) -> [String: Any] { try! JSONSerialization.jsonObject(with: Data(json.utf8)) as! [String: Any] }
    let prompt = rec(#"{"type":"user","message":{"role":"user","content":"<system-reminder>ignore me</system-reminder>  Draft the   refunds FAQ for support"}}"#)
    let meta = rec(#"{"type":"user","isMeta":true,"message":{"content":"Caveat: local commands"}}"#)
    let slash = rec(#"{"type":"user","message":{"content":"<command-name>/review</command-name><command-args></command-args>"}}"#)
    let ai = rec(#"{"type":"ai-title","aiTitle":"Refunds FAQ draft"}"#)
    let custom = rec(#"{"type":"custom-title","customTitle":"FAQ v2"}"#)
    check(SessionTitles.title(head: [meta, prompt], tail: []) == "“Draft the refunds FAQ for support”", "first prompt in quotes, wrapper tags stripped, meta skipped (DL-90)")
    check(SessionTitles.title(head: [slash, prompt], tail: []) == "/review", "slash command beats the prompt")
    check(SessionTitles.title(head: [prompt, ai], tail: []) == "Refunds FAQ draft", "AI title beats the prompt")
    check(SessionTitles.title(head: [prompt, ai], tail: [custom]) == "FAQ v2", "custom title beats all")
    check(SessionTitles.clean(String(repeating: "word ", count: 30))?.hasSuffix("word…") == true, "long prompts shorten on a word")
    check(SessionTitles.clean("[Image #1] What colour is this picture?") == "What colour is this picture?", "a pasted picture's token stays out of a session's first words (DL-161)")
    check(SessionTitles.clean("[Image #1] [Image #2]") == nil, "a message of pictures alone has no first words")
    let tdir = FileManager.default.temporaryDirectory.appending(path: "duo-t-\(UUID().uuidString).jsonl")
    let big = String(repeating: #"{"type":"assistant","message":{"content":"x"}}"# + "\n", count: 9000)
    try (#"{"type":"user","message":{"content":"Plan the launch"}}"# + "\n" + big + #"{"type":"ai-title","aiTitle":"Launch plan"}"# + "\n").write(to: tdir, atomically: true, encoding: .utf8)
    check(SessionTitles.title(transcript: tdir) == "Launch plan", "bounded head + tail read finds a late AI title")
    try? FileManager.default.removeItem(at: tdir)

    if let bench = ProcessInfo.processInfo.environment["DUO_BENCH"] {
        let root = URL(fileURLWithPath: bench)
        let beacons = Beacon.readAll()
        var times: [Double] = []
        for _ in 0..<5 {
            let t0 = Date()
            let (snap, _, _) = LiveSnapshot.build(.init(root: root, events: DuoPaths.events), beacons: beacons)
            times.append(Date().timeIntervalSince(t0) * 1000)
            if times.count == 1 { print("bench: \(snap.projects.count) projects, \(snap.sessions.count) sessions, \(beacons.count) beacons") }
        }
        let t0 = Date(); _ = Beacon.readAll(); let tb = Date().timeIntervalSince(t0) * 1000
        print("bench: build ms \(times.map { String(format: "%.1f", $0) }), beacons ms \(String(format: "%.1f", tb))")
    }

    print("fork lineage")
    func msg(_ uuid: String, _ parent: String?, _ ts: String, _ type: String = "user") -> [String: Any] {
        var d: [String: Any] = ["uuid": uuid, "timestamp": ts, "type": type]
        if let parent { d["parentUuid"] = parent }
        return d
    }
    // A: u1 → a1 → u2 → a2. B forks A after a1. C forks A after a2. D forks B.
    // Each file starts with a queue record stamped at the session's own start (as Claude writes).
    func start(_ ts: String) -> [String: Any] { ["type": "queue-operation", "timestamp": ts] }
    let msgsA = [msg("u1", nil, "t01"), msg("a1", "u1", "t02", "assistant"), msg("u2", "a1", "t03"), msg("a2", "u2", "t04", "assistant")]
    let A = [start("t00")] + msgsA
    let B = [start("t05")] + Array(msgsA.prefix(2)) + [msg("b1", "a1", "t05"), msg("b2", "b1", "t06", "assistant")]
    let C = [start("t07")] + msgsA + [msg("c1", "a2", "t07")]
    let D = [start("t08")] + Array(B.dropFirst()) + [msg("d1", "b2", "t08")]
    let recs = ["A": A, "B": B, "C": C, "D": D]
    let infos = recs.map { ForkLineage.info(sessionId: $0.key, records: $0.value) }
    check(Set(infos.map(\.root)) == ["u1"], "a thread shares its first user uuid")
    let parents = ForkLineage.parents(infos, records: recs)
    check(parents == ["B": "A", "C": "A", "D": "B"], "parents from fork points, including a fork of a fork")

    if let dir = ProcessInfo.processInfo.environment["DUO_LINEAGE"] {
        let files = (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: dir), includingPropertiesForKeys: nil)) ?? []
        var recs: [String: [[String: Any]]] = [:]
        for f in files where f.pathExtension == "jsonl" {
            recs[String(f.deletingPathExtension().lastPathComponent.prefix(8))] = (try? String(contentsOf: f, encoding: .utf8))?
                .split(separator: "\n").compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] } ?? []
        }
        let infos = recs.map { ForkLineage.info(sessionId: $0.key, records: $0.value) }
        print("lineage: roots \(Set(infos.compactMap(\.root)).count), parents \(ForkLineage.parents(infos, records: recs))")
    }

    print("search: pieces")
    check(GitIgnore_ignored("build/out.txt", rules: "build/\n*.log\n!keep.log\n/root-only.md\ndocs/**/draft*.md"), "gitignore: directory pattern")
    check(GitIgnore_ignored("a/b/x.txt", rules: "*.txt") && !GitIgnore_ignored("keep.txt", rules: "*.txt\n!keep.txt"), "gitignore: glob and negation")
    check(GitIgnore_ignored("docs/a/b/draft-1.md", rules: "docs/**/draft*.md") && !GitIgnore_ignored("other/draft.md", rules: "/draft.md"), "gitignore: ** and anchored")
    check(Secrets.isDenied("/p/.env.local") && Secrets.isDenied("/p/id_ed25519") && Secrets.isDenied("/p/cert.pem") && !Secrets.isDenied("/p/notes.md"), "secret files denied")
    let redacted = Secrets.redact("key AKIAABCDEFGHIJKLMNOP and sk-ant-api03-abcdefghijklmnopqrstuvwxyz0123 and ghp_abcdefghijklmnopqrstuvwxyz0123456789 password: hunter2hunter2")
    check(!redacted.contains("AKIA") && !redacted.contains("sk-ant") && !redacted.contains("ghp_") && !redacted.contains("hunter2"), "secrets redacted before storing")
    check(SearchIndex.literal(in: "\"exponential backoff\"") == "exponential backoff" && SearchIndex.literal(in: "retry_request") == "retry_request"
          && SearchIndex.literal(in: "camelCaseName") == "camelCaseName" && SearchIndex.literal(in: "why are tides") == nil, "exact-match detection")
    let fts = SearchIndex.ftsQuery("retry OR backoff* NEAR(x) -y", exact: false) ?? ""
    check(fts.components(separatedBy: " OR ").allSatisfy { $0.hasPrefix("\"") && $0.hasSuffix("\"") }, "every FTS term is quoted, so query syntax can't break it")

    // Task 7: the vector scan reads blobs in place; same bytes as the copying accessor.
    do {
        let path = FileManager.default.temporaryDirectory.appending(path: "duo-blob-\(UUID().uuidString).sqlite").path
        let db = try SQLiteDB(path: path, readOnly: false)
        try db.exec("CREATE TABLE v (id INTEGER PRIMARY KEY, b BLOB)")
        let vec: [Float] = (0..<384).map { Float($0) / 384 }
        _ = try db.prepare("INSERT INTO v (b) VALUES (?)").bind([vec.withUnsafeBufferPointer { Data(buffer: $0) }]).step()
        let s = try db.prepare("SELECT b FROM v")
        _ = try s.step()
        let viaCopy = s.blob(0)
        let viaView: [Float] = s.withBlob(0) { Array($0.bindMemory(to: Float.self)) }
        check(viaView == vec && viaCopy.count == 384 * 4, "withBlob reads the stored vector in place")
        try? FileManager.default.removeItem(atPath: path)
    }

    // Golden set (SRCH § 12, the POC's), through Duo's own chunker and index, when the model is here.
    let pkg = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Spikes/S13CoreML/out/bge-small-fp16.mlpackage")
    let vocabURL = pkg.deletingLastPathComponent().deletingLastPathComponent().appending(path: "hf/bge-small/vocab.txt")
    let poc = FileManager.default.homeDirectoryForCurrentUser.appending(path: "repos/smol-sim-search/tests/fixtures")
    if FileManager.default.fileExists(atPath: pkg.path), FileManager.default.fileExists(atPath: poc.path) {
        print("search: golden set (POC fixtures)")
        let scratch = FileManager.default.temporaryDirectory.appending(path: "duo-search-\(UUID().uuidString)")
        setenv("DUO_SEARCH_ROOT", scratch.path, 1)
        SearchSetup.registerExtractors()
        let proj = scratch.appending(path: "work/fx")
        try FileManager.default.createDirectory(at: proj.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: poc, to: proj)
        let t0 = Date()
        let compiled: URL = try blocking { try await Embedder.install(package: pkg, vocab: vocabURL) }
        let indexer = try Embedder(modelAt: compiled, vocab: SearchPaths.vocab, use: .indexing)
        let index = try SearchIndex(readOnly: false)
        let stats: IndexStats = try blocking { try await index.indexProject("fx", root: proj, embedder: indexer) }
        print("  indexed \(stats.files) files, \(stats.chunks) chunks in \(Int(Date().timeIntervalSince(t0) * 1000)) ms")
        let reader = try SearchIndex(readOnly: true)
        let queryEmbedder = try Embedder(use: .query)
        // Task 7: thirty keystrokes share one model load.
        let loadsBefore = QueryEmbedder.loads
        for _ in 0..<30 { _ = try QueryEmbedder.shared() }
        check(QueryEmbedder.loads - loadsBefore <= 1, "30 queries load the query model at most once (task 7)")
        QueryEmbedder.release()
        _ = try QueryEmbedder.shared()
        check(QueryEmbedder.loads - loadsBefore <= 2, "release() drops the model, the next query loads it again")
        check(!QueryEmbedder.releaseIfIdle(after: 180), "the query model stays while queries are recent (C-79)")
        check(QueryEmbedder.releaseIfIdle(after: 180, now: Date().addingTimeInterval(200)), "…and goes after 3 minutes without one")
        let golden = [("why are there two high tides every day", "docs/tides.md"),
                      ("feeding a sourdough starter with flour and water", "docs/sourdough.md"),
                      ("horizontal pod autoscaler adds replicas", "docs/kubernetes.md"),
                      ("retry a request with exponential backoff", "code/http_retry.py"),
                      ("customer credit card charged twice", "data/tickets.jsonl"),
                      ("magma erupts from a volcano", "papers/volcanoes.pdf"),
                      ("growing tomato seedlings in sunlight", "notes/garden.txt")]
        var top1 = 0
        for (q, want) in golden {
            let hits = try reader.search(SearchQuery(text: q), embedder: queryEmbedder)
            if hits.first?.path.hasSuffix(want) == true { top1 += 1 } else { print("    \(q) → \(hits.first?.title ?? "-")") }
        }
        check(top1 == golden.count, "golden top-1 \(top1)/\(golden.count) through Duo's index")
        // A small, unrelated file in the current project mustn't outrank the strong match (FR-7.4.3).
        try "---\ngoal: \"Lift day-7 activation to 40%\"\n---\n# onboarding\n".write(to: scratch.appending(path: "work/onb/PROJECT.md").creatingParent(), atomically: true, encoding: .utf8)
        _ = try blocking { try await index.indexProject("onb", root: scratch.appending(path: "work/onb"), embedder: indexer) }
        var boosted = SearchQuery(text: "why are there two high tides every day"); boosted.currentProject = "onb"
        check(try reader.search(boosted, embedder: queryEmbedder).first?.path.hasSuffix("docs/tides.md") == true,
              "the current-project boost doesn't crowd out a strong match elsewhere")
        let again: IndexStats = try blocking { try await index.indexProject("fx", root: proj, embedder: indexer) }
        check(again.changed == 0 && again.embedded == 0, "re-index with nothing changed embeds nothing")
        // C-79: a settled tree costs no tokenizing; an edit re-tokenizes only its changed paragraphs.
        let memo = indexer.tokenizer.counts
        let before0 = memo.computed
        let _: IndexStats = try blocking { try await index.indexProject("fx", root: proj, embedder: indexer, quiet: 180) }
        check(memo.computed == before0, "a pass over an unchanged tree tokenizes 0 units (C-79)")
        var big = (0..<6000).map { "Paragraph \($0) about tidal harmonics number \($0 * 7919 % 10007) and the moon\u{2019}s pull on the sea." }
        let bigText = big.joined(separator: "\n\n")
        check(bigText.utf8.count > 500_000, "the large-file case is large (\(bigText.utf8.count / 1000) KB)")
        let chunked = Chunker.chunks(path: "big.md", text: bigText, tokenizer: indexer.tokenizer)
        let m1 = memo.computed
        let rechunked = Chunker.chunks(path: "big.md", text: bigText, tokenizer: indexer.tokenizer)
        check(memo.computed == m1 && rechunked == chunked, "chunking the same text again tokenizes 0 units, same chunks")
        big.append("A brand new closing paragraph about neap tides and quadrature.")
        _ = Chunker.chunks(path: "big.md", text: big.joined(separator: "\n\n"), tokenizer: indexer.tokenizer)
        check(memo.computed - m1 <= 2, "appending one paragraph tokenizes \(memo.computed - m1) unit(s), at most a few")
        let quietFile = proj.appending(path: "notes/quiet-zone.md")
        try "# Quiet zone\n\nXylophone quartz lighthouse marmalade.\n".write(to: quietFile, atomically: true, encoding: .utf8)
        let fresh: IndexStats = try blocking { try await index.indexProject("fx", root: proj, embedder: indexer, quiet: 180) }
        check(fresh.changed == 1 && fresh.deferred == 0, "a new file is indexed at once")
        try "# Quiet zone\n\nXylophone quartz lighthouse marmalade.\n\nA second paragraph about velvet.\n".write(to: quietFile, atomically: true, encoding: .utf8)
        let busy: IndexStats = try blocking { try await index.indexProject("fx", root: proj, embedder: indexer, quiet: 180) }
        check(busy.changed == 0 && busy.deferred == 1, "an indexed file still being edited waits")
        let settled: IndexStats = try blocking { try await index.indexProject("fx", root: proj, embedder: indexer) }
        check(settled.changed == 1 && settled.replaced == 1, "…and is re-indexed once quiet")
        // C-79 (RSS): the indexing model loads when a pass has something to embed, goes after sitting idle, and comes back on demand.
        let lazy = EmbedderSource { try Embedder(modelAt: compiled, vocab: SearchPaths.vocab, use: .indexing) }
        let _: IndexStats = try blocking { try await index.indexProject("fx", root: proj, embedder: lazy) }
        check(!lazy.isLoaded && lazy.loads == 0, "a pass over an unchanged tree never loads the model")
        try "# Lazy\n\nPomegranate harpsichord isthmus.\n".write(to: proj.appending(path: "notes/lazy-load.md"), atomically: true, encoding: .utf8)
        let loaded: IndexStats = try blocking { try await index.indexProject("fx", root: proj, embedder: lazy) }
        check(loaded.changed == 1 && lazy.isLoaded && lazy.loads == 1, "a pass with a new file loads it")
        check(!lazy.releaseIfIdle(after: 180) && lazy.isLoaded, "…and keeps it while it is in use")
        check(lazy.releaseIfIdle(after: 180, now: Date().addingTimeInterval(200)) && !lazy.isLoaded, "…and lets it go after 3 idle minutes")
        try "# Lazy\n\nPomegranate harpsichord isthmus.\n\nA second paragraph about quince.\n".write(to: proj.appending(path: "notes/lazy-load.md"), atomically: true, encoding: .utf8)
        let again2: IndexStats = try blocking { try await index.indexProject("fx", root: proj, embedder: lazy) }
        check(again2.changed == 1 && lazy.loads == 2 && lazy.isLoaded, "a later change loads it again")
        try FileManager.default.moveItem(at: proj.appending(path: "docs/tides.md"), to: proj.appending(path: "notes/tides-moved.md"))
        let moved: IndexStats = try blocking { try await index.indexProject("fx", root: proj, embedder: indexer) }
        check(moved.changed == 1 && moved.removed == 1 && moved.embedded == 0, "a moved file reuses its vectors (FR-7.3.5)")
        var q = SearchQuery(text: "exponential backoff"); q.exactOnly = true
        let ex = try reader.search(q, embedder: nil)
        check(!ex.isEmpty && ex.allSatisfy { $0.matched.contains("exact") }, "exact-only mode returns literal matches only")
        var sim = SearchQuery(text: ""); sim.similarTo = proj.appending(path: "notes/moon-notes.md").resolvingSymlinksInPath().path
        let similar = try reader.search(sim, embedder: nil)
        check(similar.first?.path.hasSuffix("tides-moved.md") == true && !similar.contains { $0.path.hasSuffix("moon-notes.md") },
              "find similar: the copied article's source comes first, the item itself is left out")
        // Same passage in two files: shown once, with the other place listed (FR-7.4.5).
        try FileManager.default.copyItem(at: proj.appending(path: "docs/sourdough.md"), to: proj.appending(path: "notes/sourdough-copy.md"))
        _ = try blocking { try await index.indexProject("fx", root: proj, embedder: indexer) }
        let dup = try reader.search(SearchQuery(text: "feeding a sourdough starter with flour and water"), embedder: queryEmbedder)
        check(dup.filter { $0.path.contains("sourdough") }.count == 1 && dup.first?.alsoIn.count == 1, "identical content shown once, other place listed")
        let cov = try reader.coverage()
        check(cov.first?.complete == true && (cov.first?.known ?? 0) >= stats.files, "coverage reported")
        // Sessions (SRCH L7, FR-7.1.3-5, L17): conversation text only, by turn, attributed by cwd.
        let claudeProjects = scratch.appending(path: "claude-projects")
        let bucket = claudeProjects.appending(path: "-work-fx")
        try FileManager.default.createDirectory(at: bucket, withIntermediateDirectories: true)
        let lines = [
            #"{"type":"user","cwd":"\#(proj.path)","message":{"role":"user","content":"Why do spring tides happen at new moon?"}}"#,
            #"{"type":"assistant","message":{"content":[{"type":"thinking","thinking":"SECRET THOUGHT"},{"type":"text","text":"Because the Sun and Moon line up and their pulls add."}]}}"#,
            #"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Bash","input":{"command":"grep TOOLCALL"}}]}}"#,
            #"{"type":"user","message":{"content":[{"type":"tool_result","content":"TOOLOUTPUT"}]}}"#,
            #"{"type":"user","message":{"content":"Now draft the quarterly pricing readout outline."}}"#,
            #"{"type":"assistant","message":{"content":[{"type":"text","text":"Outline: goals, results, decision."}]}}"#,
            #"{"type":"ai-title","aiTitle":"Tides and pricing"}"#, "{not json",
        ]
        try lines.joined(separator: "\n").write(to: bucket.appending(path: "11111111-aaaa.jsonl"), atomically: true, encoding: .utf8)
        try #"{"type":"user","cwd":"/elsewhere","message":{"content":"Unrelated chat about lunch"}}"#.write(to: bucket.appending(path: "22222222-bbbb.jsonl"), atomically: true, encoding: .utf8)
        let ss: IndexStats = try blocking { try await index.indexSessions(projects: ["fx": proj], claudeProjects: claudeProjects, embedder: indexer) }
        check(ss.changed == 2, "two transcripts indexed")
        var sq = SearchQuery(text: "why spring tides at new moon"); sq.kinds = ["session"]
        let sh = try reader.search(sq, embedder: queryEmbedder)
        check(sh.first?.title == "Tides and pricing" && sh.first?.project == "fx" && sh.first?.locator == "turn 1", "session found by meaning, titled, attributed, at its turn")
        var pq = SearchQuery(text: "quarterly pricing readout outline"); pq.kinds = ["session"]
        check(try reader.search(pq, embedder: queryEmbedder).first?.locator == "turn 2", "second turn located")
        do {
            // All projects' List filter on the real index (DL-142 (4), F-170): search's session hits by
            // meaning and words, fused with the names Duo holds, one row per session.
            var dict = try JSONSerialization.jsonObject(with: JSONEncoder().encode(f)) as! [String: Any]
            dict["projects"] = [["name": "fx", "path": proj.path, "goal": ""]]
            dict["groups"] = [[String: Any]]()
            dict["sessions"] = [["name": "Tides and pricing", "project": "fx", "state": "idle", "wait": "2h", "sessionId": "11111111-aaaa"],
                                ["name": "Moon phase notes", "project": "fx", "state": "idle", "wait": "1d"],
                                ["name": "Grocery list", "project": "fx", "state": "idle", "wait": "3h", "sessionId": "33333333-cccc"]]
            let lf = try JSONDecoder().decode(Fixture.self, from: JSONSerialization.data(withJSONObject: dict))
            var fq = SearchQuery(text: "why the sea rises with the moon"); fq.kinds = ["session"]; fq.passagesPerItem = 1
            let found = try reader.search(fq, embedder: queryEmbedder).map { SessionList.SearchMatch(sessionId: URL(fileURLWithPath: $0.path).deletingPathExtension().lastPathComponent, snippet: $0.snippet) }
            let m = SessionList.build(lf, isOpen: { _ in false }).matches("why the sea rises with the moon", search: found, in: lf)
            check(m.first?.row.session.name == "Tides and pricing" && m.first?.passage != nil, "the List's filter finds a session by what was said in it, with the passage (meaning, not words)")
            check(m.contains { $0.row.session.name == "Moon phase notes" && $0.passage == nil } && !m.contains { $0.row.session.name == "Grocery list" },
                  "and by its name, which search doesn't index (F-170); nothing for a session that matches neither")
        }
        for leak in ["SECRET THOUGHT", "TOOLCALL", "TOOLOUTPUT"] {
            var lq = SearchQuery(text: leak); lq.exactOnly = true
            check(try reader.search(lq, embedder: nil).isEmpty, "\(leak.lowercased()) not indexed (conversation text only)")
        }
        var uq = SearchQuery(text: "lunch"); uq.kinds = ["session"]
        check(try reader.search(uq, embedder: queryEmbedder).first?.project == SearchIndex.unfiled, "a session outside every project is Unfiled")
        try FileManager.default.removeItem(at: bucket.appending(path: "22222222-bbbb.jsonl"))
        let swept: IndexStats = try blocking { try await index.indexSessions(projects: ["fx": proj], claudeProjects: claudeProjects, embedder: indexer) }
        // DL-49: a purged session kept by Duo's archive stays findable, marked archived.
        let archivedCopy = scratch.appending(path: "archive/33333333-cccc.jsonl")
        try FileManager.default.createDirectory(at: archivedCopy.deletingLastPathComponent(), withIntermediateDirectories: true)
        try #"{"type":"user","cwd":"\#(proj.path)","message":{"content":"Draft the lighthouse keeper rota for winter"}}"#.write(to: archivedCopy, atomically: true, encoding: .utf8)
        _ = try blocking { try await index.indexSessions(projects: ["fx": proj], claudeProjects: claudeProjects, embedder: indexer,
                                                         archived: [(id: "33333333-cccc", copy: archivedCopy, cwd: proj.path)]) }
        var aq = SearchQuery(text: "lighthouse keeper rota"); aq.kinds = ["session"]
        let ah = try reader.search(aq, embedder: queryEmbedder).first
        check(ah?.archived == true && ah?.project == "fx", "a purged session is found from Duo's archive, marked archived (DL-49)")
        let afterSweep = try reader.search(uq, embedder: nil)
        check(swept.removed == 1 && afterSweep.allSatisfy { $0.project != SearchIndex.unfiled }, "a deleted transcript leaves the index (L17)")
        unsetenv("DUO_SEARCH_ROOT")
        try? FileManager.default.removeItem(at: scratch)
    }

    print("legacy duo (DL-39)")
    let lg = FileManager.default.temporaryDirectory.appending(path: "legacy-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: lg.appending(path: "skills/duo"), withIntermediateDirectories: true)
    let lgSettings = #"{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"a","_duo":"managed-v3"}]},{"hooks":[{"type":"command","command":"mine"}]}]},"model":"opus"}"#
    let lgMD = "# Mine\n\nKeep this.\n\n<!-- duo:managed-v3 -->\nDuo\n<!-- duo:end -->\n\nAnd this.\n"
    try lgSettings.write(to: lg.appending(path: "settings.json"), atomically: true, encoding: .utf8)
    try lgMD.write(to: lg.appending(path: "CLAUDE.md"), atomically: true, encoding: .utf8)
    check(LegacyDuo.detect(in: lg).count == 3, "detects legacy hooks, block and skill")
    let lgBackup = try LegacyDuo.disable(in: lg, backupRoot: lg.appending(path: "backups"))
    let mdAfter = try String(contentsOf: lg.appending(path: "CLAUDE.md"), encoding: .utf8)
    let setAfter = try String(contentsOf: lg.appending(path: "settings.json"), encoding: .utf8)
    check(LegacyDuo.detect(in: lg).isEmpty && mdAfter == "# Mine\n\nKeep this.\n\nAnd this.\n" && setAfter.contains("mine") && setAfter.contains("opus"),
          "disable removes only legacy's parts")
    try LegacyDuo.restore(from: lgBackup)
    check(try String(contentsOf: lg.appending(path: "CLAUDE.md"), encoding: .utf8) == lgMD
          && (try String(contentsOf: lg.appending(path: "settings.json"), encoding: .utf8)) == lgSettings
          && FileManager.default.fileExists(atPath: lg.appending(path: "skills/duo").path), "restore puts everything back exactly")
    try? FileManager.default.removeItem(at: lg)

    print("retention (DL-44, DL-47)")
    let ar = FileManager.default.temporaryDirectory.appending(path: "archive-\(UUID().uuidString)")
    setenv("DUO_ARCHIVE_ROOT", ar.appending(path: "archive").path, 1)
    let bucketDir = ar.appending(path: "claude/projects/-work-p")
    try FileManager.default.createDirectory(at: bucketDir.appending(path: "s-old/tool-results"), withIntermediateDirectories: true)
    let oldT = bucketDir.appending(path: "s-old.jsonl"), freshT = bucketDir.appending(path: "s-new.jsonl")
    try #"{"type":"user","cwd":"/work/p","message":{"content":"Plan the readout"}}"#.write(to: oldT, atomically: true, encoding: .utf8)
    try #"{"type":"user","cwd":"/work/p","message":{"content":"Fresh one"}}"#.write(to: freshT, atomically: true, encoding: .utf8)
    try "big output".write(to: bucketDir.appending(path: "s-old/tool-results/r1.txt"), atomically: true, encoding: .utf8)
    let keepNow = Date()
    for u in [oldT, bucketDir.appending(path: "s-old/tool-results/r1.txt"), bucketDir.appending(path: "s-old/tool-results"), bucketDir.appending(path: "s-old")] {
        try FileManager.default.setAttributes([.modificationDate: keepNow.addingTimeInterval(-25 * 86_400)], ofItemAtPath: u.path)
    }
    check(try SessionArchive.sync([("s-old", oldT), ("s-new", freshT)]) == 2 && FileManager.default.fileExists(atPath: SessionArchive.copyURL("s-old").path), "listed transcripts are copied to Duo's archive")
    check(try SessionArchive.sync([("s-old", oldT), ("s-new", freshT)]) == 0, "unchanged transcripts aren't copied again")
    let refreshed = SessionArchive.keepAlive([oldT, freshT], periodDays: 30, now: keepNow)
    let oldMod = try FileManager.default.attributesOfItem(atPath: oldT.path)[.modificationDate] as! Date
    let freshMod = try FileManager.default.attributesOfItem(atPath: freshT.path)[.modificationDate] as! Date
    check(refreshed == 4 && abs(oldMod.timeIntervalSince(keepNow.addingTimeInterval(-15 * 86_400))) < 2 && keepNow.timeIntervalSince(freshMod) < 60,
          "keep-alive moves a quiet session to half the period ago (with its sidecars), leaves fresh ones alone")
    // F-597: a minute later (and a day later) nothing moves again: the same files were rewritten every minute before.
    check(SessionArchive.keepAlive([oldT, freshT], periodDays: 30, now: keepNow.addingTimeInterval(60)) == 0
          && SessionArchive.keepAlive([oldT, freshT], periodDays: 30, now: keepNow.addingTimeInterval(86_400)) == 0,
          "keep-alive leaves a session it just moved alone a minute and a day later (F-597)")
    check(SessionArchive.keepAlive([oldT], periodDays: 30, now: keepNow.addingTimeInterval(3 * 86_400)) >= 1,
          "and moves it again once it is two more days past half the period")
    // F-597: run hourly for 40 days on a session that goes quiet now: it never gets older than half the period plus the
    // margin (plus the hour between runs), so Claude Code's cleanup (older than the period) never reaches it, and it moves
    // about once per margin, not every run. Periods of 30, 7 and 4 days (margin 2 days, 21 h, 12 h).
    for period in [30, 7, 4] {
        let f = bucketDir.appending(path: "s-window-\(period).jsonl")
        try "{}".write(to: f, atomically: true, encoding: .utf8)
        let start = Date()
        try FileManager.default.setAttributes([.modificationDate: start], ofItemAtPath: f.path)
        let half = Double(period) * 86_400 / 2, margin = min(2 * 86_400, half / 4)
        var oldest = 0.0, moves = 0
        for hour in stride(from: 0.0, through: 40 * 24, by: 1) {
            let now = start.addingTimeInterval(hour * 3600)
            moves += SessionArchive.keepAlive([f], periodDays: period, now: now)
            let mod = try FileManager.default.attributesOfItem(atPath: f.path)[.modificationDate] as! Date
            oldest = max(oldest, now.timeIntervalSince(mod))
        }
        let expected = (40 * 86_400 - half) / margin
        check(oldest <= half + margin + 3600 && oldest < Double(period) * 86_400,
              "keep-alive, \(period)-day period: a listed session is never older than half the period + margin (oldest \(Int(oldest / 3600)) h; cleanup at \(period * 24) h)")
        check(Double(moves) <= expected + 2 && moves >= 1, "and moves about once per margin over 40 days (\(moves) moves, not one an hour)")
        try? FileManager.default.removeItem(at: f)
    }
    check(SessionArchive.carryOnPrompt("s-old")?.contains(SessionArchive.copyURL("s-old").path) == true, "carry-on prompt points at the archived transcript")
    check(FileManager.default.fileExists(atPath: SessionArchive.sidecarURL("s-old").appending(path: "tool-results/r1.txt").path),
          "the sidecar folder is archived too (DL-48)")
    unsetenv("DUO_ARCHIVE_ROOT")
    try? FileManager.default.removeItem(at: ar)

    print("threads and groups (DL-24, Phase G)")
    do {
        check(LiveSnapshot.threads(["PRD v2 edits", "quick q about tax rules", "Interview synth"], in: f.sessions)
              == [["Interview synth", "PRD v2 edits"], ["quick q about tax rules"]], "a group's threads: fork families, parent first")
        let dir = FileManager.default.temporaryDirectory.appending(path: "duo-threads-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        func write(_ name: String, _ lines: [String]) -> URL {
            let u = dir.appending(path: name + ".jsonl"); try? (lines.joined(separator: "\n") + "\n").write(to: u, atomically: true, encoding: .utf8); return u
        }
        func rec(_ type: String, _ uuid: String, _ parent: String?, _ t: String) -> String {
            #"{"type":"\#(type)","uuid":"\#(uuid)","parentUuid":\#(parent.map { "\"\($0)\"" } ?? "null"),"timestamp":"\#(t)"}"#
        }
        let parent = write("p", [#"{"type":"mode","timestamp":"2026-10-04T10:00:00Z"}"#, rec("user", "u1", nil, "2026-10-04T10:00:01Z"),
                                 rec("assistant", "u2", "u1", "2026-10-04T10:00:02Z"), rec("user", "u3", "u2", "2026-10-04T10:00:03Z")])
        let fork = write("f", [#"{"type":"mode","timestamp":"2026-10-04T11:00:00Z"}"#, rec("user", "u1", nil, "2026-10-04T10:00:01Z"),
                               rec("assistant", "u2", "u1", "2026-10-04T10:00:02Z"), rec("user", "u9", "u2", "2026-10-04T11:00:05Z")])
        let other = write("o", [rec("user", "x1", nil, "2026-10-04T09:00:00Z")])
        let cache = ThreadCache()
        let pairs: [(id: String, transcript: URL)] = [("p", parent), ("f", fork), ("o", other)]
        check(cache.parents(pairs) == ["f": "p"], "a fork's parent from shared uuids and its fork point (S11)")
        let h = try FileHandle(forWritingTo: fork); try h.seekToEnd(); try h.write(contentsOf: Data((rec("assistant", "u10", "u9", "2026-10-04T11:00:06Z") + "\n").utf8)); try h.close()
        check(cache.parents(pairs) == ["f": "p"], "a growing transcript is read on from where it stopped")
        try? FileManager.default.removeItem(at: dir)
    }

    print("inventory and evidence (CONS FR-7.1, 7.8, 7.10; DL-41)")
    do {
        let h = FileManager.default.homeDirectoryForCurrentUser.path
        check(Inventory.candidateHome(["\(h)/w/a/x.md", "\(h)/w/a/b/y.md"], cwd: h) == "\(h)/w/a", "candidate home: the deepest folder holding every edit")
        check(Inventory.candidateHome(["\(h)/w/a/x.md", "\(h)/v/y.md"], cwd: h) == nil, "disjoint edits under the cwd: no home")
        check(Inventory.candidateHome(["/tmp/x", "\(h)/.claude/projects/p", "\(h)/w/a/x.md"], cwd: h) == "\(h)/w/a", "system, temp and ~/.claude paths don't count")
        check(Inventory.candidateHome([], cwd: h) == nil, "nothing edited: no home")
        let dir = FileManager.default.temporaryDirectory.appending(path: "duo-inv-\(UUID().uuidString)")
        let claude = dir.appending(path: "claude")
        func bucket(_ name: String, _ id: String, _ lines: [String]) throws -> URL {
            let d = claude.appending(path: "projects/\(name)"); try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
            let u = d.appending(path: "\(id).jsonl"); try (lines.joined(separator: "\n") + "\n").write(to: u, atomically: true, encoding: .utf8); return u
        }
        let t = try bucket("-x-junk", "s1", [
            #"{"type":"user","cwd":"/x/junk","uuid":"a","timestamp":"2026-09-01T10:00:00.000Z","message":{"content":"go"}}"#,
            #"{"type":"assistant","timestamp":"2026-09-01T10:01:00.000Z","message":{"content":[{"type":"tool_use","name":"Edit","input":{"file_path":"/x/w/a/one.md"}},{"type":"tool_use","name":"Read","input":{"file_path":"/x/w/read-only.md"}}]}}"#,
            #"{"type":"file-history-snapshot","snapshot":{"trackedFileBackups":{"/x/w/a/b/two.md":{}}}}"#,
            #"{"type":"user","timestamp":"2026-09-01T10:02:00.000Z","toolUseResult":{"type":"create","filePath":"/x/w/a/three.md"}}"#])
        let e = Inventory.evidence(t, cwd: "/x/junk")
        check(Set(e.edited) == ["/x/w/a/one.md", "/x/w/a/b/two.md", "/x/w/a/three.md"], "edits from the editing tools, file-history and results; reads don't count")
        check(e.candidateHome == "/x/w/a", "that session's candidate home")
        _ = try bucket("-x-junk", "s2", [#"{"type":"user","cwd":"/x/other","uuid":"b","timestamp":"2026-09-05T10:00:00.000Z","message":{"content":"go"}}"#])
        _ = try bucket("-x-copy", "s1", [#"{"type":"user","cwd":"/x/junk","uuid":"a","timestamp":"2026-09-01T10:00:00.000Z","message":{"content":"go"}}"#])
        let r = Inventory.build(claudeDir: claude, now: ISO8601DateFormatter().date(from: "2026-10-04T00:00:00Z")!, periodDays: 30)
        check(r.buckets.first { $0.folder == "-x-junk" }?.collision == true, "a folder holding sessions from two cwds is a collision (FR-7.8.2)")
        check(r.duplicates["s1"]?.count == 2, "the same id in two folders is a duplicate (FR-7.8.1)")
        check(r.buckets.first { $0.folder == "-x-junk" }?.cwdMissing == true, "folders whose cwds are all gone are flagged")
        func ev(_ id: String, _ from: String, _ to: String) -> Inventory.Evidence {
            let f = ISO8601DateFormatter()
            return .init(sessionId: id, title: nil, first: f.date(from: from), last: f.date(from: to), edited: [], candidateHome: nil, partial: false)
        }
        let c = Inventory.clusters([ev("a", "2026-09-01T00:00:00Z", "2026-09-01T02:00:00Z"), ev("b", "2026-09-03T02:00:00Z", "2026-09-03T03:00:00Z"),
                                    ev("c", "2026-09-05T03:00:01Z", "2026-09-05T04:00:00Z")])
        check(c.map { $0.map(\.sessionId) } == [["a", "b"], ["c"]], "date clusters split at a 48-hour gap (FR-7.10.4)")
        try? FileManager.default.removeItem(at: dir)
    }

    print("migrator (CONS §6.3, §7.4, §7.5; DL-41) on a throwaway Claude config")
    do {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appending(path: "duo-mig-\(UUID().uuidString)").realURL   // Claude's spelling, /private/var (F-200)
        let claude = root.appending(path: "claude"), work = root.appending(path: "work")
        let a = work.appending(path: "a").path, b = work.appending(path: "b").path
        try fm.createDirectory(atPath: a + "/sub", withIntermediateDirectories: true)
        try fm.createDirectory(atPath: b, withIntermediateDirectories: true)
        func session(_ id: String, cwd: String) throws -> URL {
            let d = claude.appending(path: "projects/" + ClaudeStorage.encode(cwd)); try fm.createDirectory(at: d, withIntermediateDirectories: true)
            let u = d.appending(path: "\(id).jsonl")
            try (#"{"type":"user","cwd":"\#(cwd)","uuid":"u-\#(id)","sessionId":"\#(id)","message":{"content":"hi"}}"# + "\n").write(to: u, atomically: true, encoding: .utf8)
            try fm.createDirectory(at: d.appending(path: id), withIntermediateDirectories: true)
            try "tool output".write(to: d.appending(path: "\(id)/tool.txt"), atomically: true, encoding: .utf8)
            try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_790_000_000)], ofItemAtPath: u.path)
            return u
        }
        let s1 = try session("s1", cwd: a), original = try Data(contentsOf: s1)
        _ = try session("s2", cwd: a + "/sub")
        let m = Migrator(claudeDir: claude, journalDir: root.appending(path: "migrations"))
        let plan = try m.planRelocate("s1", to: b)
        let done = try m.apply(plan)
        let moved = claude.appending(path: "projects/\(ClaudeStorage.encode(b))/s1.jsonl")
        let text = (try? String(contentsOf: moved, encoding: .utf8)) ?? ""
        check(done.state == .committed && !fm.fileExists(atPath: s1.path) && fm.fileExists(atPath: moved.deletingLastPathComponent().appending(path: "s1/tool.txt").path),
              "relocate moves the transcript and its sidecar folder, as /cd does")
        check(text.hasPrefix(String(decoding: original, as: UTF8.self)) && text.contains(#""relocatedCwd":"\#(b)""#) && text.hasSuffix("}\n"),
              "history untouched; one relocated record appended, last (R1, FR-7.4.3)")
        check((try? fm.attributesOfItem(atPath: moved.path)[.modificationDate] as? Date)?.timeIntervalSince1970 == 1_790_000_000, "the mtime is kept, so Claude's cleanup clock is unchanged")
        try m.undo(done)
        check((try? Data(contentsOf: s1)) == original && !fm.fileExists(atPath: moved.path), "undo puts it back byte for byte")
        check((try? m.planRelocate("s1", to: b, live: ["s1"])) == nil, "a running session is refused")
        _ = try session("s1", cwd: b)   // the same id already in the target
        check((try? m.planRelocate("s1", to: b)) == nil, "a same-id transcript in the target stops the plan (FR-7.4.4)")
        try fm.removeItem(at: claude.appending(path: "projects/\(ClaudeStorage.encode(b))"))
        let dest = work.appending(path: "moved").path
        let move = try m.apply(try m.planFolderMove(a, to: dest))
        let sub2 = claude.appending(path: "projects/\(ClaudeStorage.encode(dest + "/sub"))/s2.jsonl")
        check(move.state == .committed && fm.fileExists(atPath: dest + "/sub") && fm.fileExists(atPath: sub2.path)
              && ((try? String(contentsOf: sub2, encoding: .utf8)) ?? "").contains(#""relocatedCwd":"\#(dest)/sub""#),
              "a folder move renames the folder and relocates every session under it to the mapped path (FR-7.5.4)")
        let bucket = { (p: String) in claude.appending(path: "projects/" + ClaudeStorage.encode(p)).path }
        check(!fm.fileExists(atPath: bucket(a)) && !fm.fileExists(atPath: bucket(a + "/sub")), "the emptied buckets are swept after the move")
        try m.undo(move)
        check(fm.fileExists(atPath: a + "/sub") && !fm.fileExists(atPath: dest) && (try? Data(contentsOf: s1)) == original, "and undo puts the folder and every transcript back")
        check(!fm.fileExists(atPath: bucket(dest)) && !fm.fileExists(atPath: bucket(dest + "/sub")), "and sweeps the buckets the undo emptied")
        // A folder moved outside Duo (DB-8): its sessions follow without moving the folder again.
        let elsewhere = work.appending(path: "elsewhere").path
        try fm.moveItem(atPath: a, toPath: elsewhere)
        let reconnect = try m.apply(try m.planReconnect(a, to: elsewhere))
        let s2there = claude.appending(path: "projects/\(ClaudeStorage.encode(elsewhere + "/sub"))/s2.jsonl")
        check(reconnect.state == .committed && fm.fileExists(atPath: s2there.path) && !fm.fileExists(atPath: s1.path)
              && ((try? String(contentsOf: s2there, encoding: .utf8)) ?? "").contains(#""relocatedCwd":"\#(elsewhere)/sub""#),
              "reconnect moves a moved folder's sessions to where it is now, mapped path by path (DB-8)")
        try m.undo(reconnect)
        try fm.moveItem(atPath: elsewhere, toPath: a)
        check((try? Data(contentsOf: s1)) == original, "and undo puts them back")
        check((try? m.planReconnect(a, to: work.appending(path: "nowhere").path)) == nil, "reconnect needs a folder that's there")
        var stuck = try m.planRelocate("s1", to: b); stuck.state = .applying; try m.save(stuck)
        check((try? m.apply(try m.planRelocate("s2", to: b))) == nil, "an interrupted migration blocks new ones until it's completed or undone (FR-7.8.4)")
        try m.undo(stuck)
        try fm.createDirectory(at: claude.appending(path: "projects/-wrong-name"), withIntermediateDirectories: true)
        try fm.copyItem(at: s1, to: claude.appending(path: "projects/-wrong-name/x.jsonl"))
        check(m.calibrationProblem() != nil && (try? m.apply(try m.planRelocate("s2", to: b))) == nil, "a folder name Duo can't reproduce stops every physical operation (§6.3 5)")
        // Delete (FR-7.6.2): the transcript, sidecar, and Claude's per-session folders; never memory or history.
        try fm.removeItem(at: claude.appending(path: "projects/-wrong-name"))
        // A bucket can rightly hold a session whose first cwd is elsewhere: a fork opens with its parent's
        // records (F-31), a `/cd` keeps the old head cwd. Neither is an encoder change.
        let host = work.appending(path: "host").path, parentDir = claude.appending(path: "projects/" + ClaudeStorage.encode(host))
        try fm.createDirectory(at: parentDir, withIntermediateDirectories: true)
        try ([#"{"type":"user","cwd":"\#(host)/kb","uuid":"u-p","sessionId":"f1"}"#, #"{"type":"user","cwd":"\#(host)","uuid":"u-f","sessionId":"f1"}"#]
            .joined(separator: "\n") + "\n").write(to: parentDir.appending(path: "f1.jsonl"), atomically: true, encoding: .utf8)
        try ([#"{"type":"user","cwd":"\#(host)/kb","sessionId":"c1"}"#, #"{"type":"relocated","relocatedCwd":"\#(host)"}"#]
            .joined(separator: "\n") + "\n").write(to: parentDir.appending(path: "c1.jsonl"), atomically: true, encoding: .utf8)
        check(m.calibrationProblem() == nil, "a bucket holding a fork or a /cd'd session that started in another folder still calibrates")
        try fm.removeItem(at: parentDir)
        let gone = try session("s9", cwd: b)
        let fh = claude.appending(path: "file-history/s9"); try fm.createDirectory(at: fh, withIntermediateDirectories: true)
        let env = claude.appending(path: "session-env/s9"); try fm.createDirectory(at: env, withIntermediateDirectories: true)
        try "keep".write(to: claude.appending(path: "history.jsonl"), atomically: true, encoding: .utf8)
        check((try? m.planDelete("s9", live: ["s9"])) == nil, "a running session can't be deleted")
        let del = try m.apply(try m.planDelete("s9"))
        check(del.state == .committed && !fm.fileExists(atPath: gone.path) && !fm.fileExists(atPath: fh.path) && !fm.fileExists(atPath: env.path)
              && !fm.fileExists(atPath: gone.deletingLastPathComponent().appending(path: "s9").path) && fm.fileExists(atPath: claude.appending(path: "history.jsonl").path),
              "delete removes the transcript, sidecar, file history and environment; history.jsonl stays")
        check((try? m.undo(del)) == nil && del.steps.count == 4, "a delete can't be undone, and its journal lists what went")
        try? fm.removeItem(at: root)
    }

    print("surfaces slice 1 (DB-1 to DB-4)")
    do {
        // Saturday 3 Oct 2026, 12:00: this week began Sunday 27 Sep (or Monday 28, by locale).
        let now = ISO8601DateFormatter().date(from: "2026-10-03T12:00:00Z")!
        func r(_ n: String, _ days: Int) -> IdleRow { IdleRow(id: n, name: n, project: "p", age: "\(days)d", seconds: days * 86_400) }
        let b = AppModel.idleBuckets([r("a", 1), r("b", 9), r("c", 40)], now: now)
        check(b.map(\.label) == ["This week", "Last week", "Earlier"] && b.map { $0.rows.count } == [1, 1, 1], "idle list: this week, last week, then a short tail as Earlier")
        let many = (0..<40).map { r("s\($0)", 15 + $0 * 3) }
        check(AppModel.idleBuckets(many, now: now).dropFirst(0).contains { $0.label == "August" }, "a long tail is grouped by month")
        check(ForegroundCommand.arguments(getpid()).first?.hasSuffix("DuoChecks") == true, "a process's argv, for a shell tab's title (DB-4)")
        check(DuoTerminalPalette.light.ansi.count == 16 && DuoTerminalPalette.light.ansiIncreaseContrast.count == 16, "the terminal palette has 16 colours and an Increase Contrast set (DB-2)")
    }

    print("search modal (DL-76, DL-79, DL-80)")
    do {
        func hit(_ path: String, _ kind: String, _ start: Int, archived: Bool = false) -> SearchHit {
            let j = #"{"project":"checkout","kind":"\#(kind)","path":"\#(path)","title":"t","locator":"L\#(start)-\#(start + 2)","startLine":\#(start),"endLine":\#(start + 2),"score":1,"matched":["words"],"snippet":"saved cards","alsoIn":[],"archived":\#(archived)}"#
            return try! JSONDecoder().decode(SearchHit.self, from: Data(j.utf8))
        }
        let rows = AppModel.rows([hit("/x/a.md", "file", 40), hit("/x/b.md", "file", 1), hit("/x/a.md", "file", 71), hit("/x/c.jsonl", "session", 3, archived: true)],
                                 words: "saved cards", includeArchived: false, time: .any)
        check(rows.map(\.path) == ["/x/a.md", "/x/b.md"], "one row per item; archived hidden unless asked")
        check(rows.first?.passages.map(\.location) == ["L40–42", "L71–73"], "later hits become the item's passages, with en dashes")
        check(AppModel.rows([hit("/x/c.jsonl", "session", 3, archived: true)], words: "", includeArchived: true, time: .any).first?.archived == true, "Include archived shows them, labelled")
        check(AppModel.queryWords("where did we land on saved cards") == ["where", "did", "land", "saved", "cards"], "matched words skip short ones")
        check(AppModel.queryWords("\"saved cards\"") == ["saved cards"], "a quoted phrase is one matched word")

        let m = AppModel(fixture: f)
        let names = m.nameMatches("prd")
        check(names.first?.kind == .group && names.first?.title == "PRD v2", "Go to: groups before sessions, by name (DL-80)")
        check(names.allSatisfy(\.goTo) && names.contains { $0.title == "PRD v2 edits" }, "Go to: sessions by name")
        check(m.nameMatches("checkout").first?.kind == .project, "Go to: projects first")

        let s = m.search
        s.items = rows + [SearchItem(id: "s", kind: .session, project: "checkout", title: "PRD v2 edits")]
        s.phase = .results; s.sendTargetName = "Morning triage"
        s.move(1, extend: true)
        check(s.multi == [0, 1] && s.returnLabel == "Send 2 to Claude in Morning triage", "⇧↓ selects several; Return sends them (DL-79 c)")
        var archived = SearchItem(id: "a", kind: .session, project: "refunds", title: "Old"); archived.archived = true
        check(s.actions(for: archived).contains { $0.id == .carryOn }, "archived sessions offer Carry on in a new session (DL-47)")
        check(s.actions(for: rows[0]).first { $0.id == .sendToClaude }?.chord == "⌘D", "Send to Claude is ⌘D (DL-79 e)")
        s.isOpen = true; s.menuOpen = true
        m.searchKey(.escape)
        check(s.isOpen && !s.menuOpen, "Esc closes the menu first (DL-79 h)")
        s.similarTo = rows[0]; s.similarReturnsTo = "saved cards"
        m.searchKey(.escape)
        check(s.isOpen && s.similarTo == nil && s.query == "saved cards", "then leaves find similar for the previous search")
        m.searchKey(.escape)
        check(!s.isOpen, "then closes")
    }

    print("closing a busy tab asks first (Q-71, DL-127)")
    do {
        let m = AppModel(fixture: f)
        let working = f.sessions.first { $0.state == .working }!, idle = f.sessions.first { $0.state == .idle }!
        check(m.busy(working.tabKey) == .claudeWorking(name: working.name, project: working.project) && m.busy(idle.tabKey) == nil,
              "Claude working in a session makes its tab busy; an idle one isn't")
        var closed = 0
        m.confirmClose(idle.tabKey) { closed += 1 }
        check(closed == 1 && SheetCenter.shared.current == nil, "an idle tab closes at once, with no question")
        m.confirmClose(working.tabKey) { closed += 1 }
        let q = SheetCenter.shared.current
        check(closed == 1 && q?.title == "Stop Claude and close “\(working.name)”?"
              && q?.choices.map(\.label) == ["Cancel", "Close Tab"], "a working session asks first: Cancel, Close Tab")
        SheetCenter.shared.cancelCurrent()
        check(closed == 1 && SheetCenter.shared.current == nil, "Cancel leaves it open")
        m.confirmClose(working.tabKey) { closed += 1 }
        if let c = SheetCenter.shared.current?.choices.first(where: { $0.label == "Close Tab" }) { SheetCenter.shared.answer(c) }
        check(closed == 2, "Close Tab closes it")
        let inv = Invocation(["--force", "abc"])
        check(inv.has("force") && inv[0] == "abc", "duo2 session close takes --force, which takes no value")

        // A real shell: idle at its prompt, busy while a command runs.
        let key = "shell:busy-check"
        let t = m.terminals.session(key, command: .shell, cwd: NSTemporaryDirectory())
        let until = Date().addingTimeInterval(5)
        while Date() < until, t.view.process?.running != true { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        check(m.busy(key) == nil, "a shell at its prompt isn't busy")
        t.view.send(txt: "sleep 30\n")
        let busyBy = Date().addingTimeInterval(5)
        while Date() < busyBy, m.busy(key) == nil { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        check(m.busy(key) == .shellRunning(command: "sleep 30"), "a shell running a command is busy, named by the command (\(String(describing: m.busy(key))))")
        m.confirmClose(key) { closed += 1 }
        check(SheetCenter.shared.current?.title == "Stop “sleep 30” and close the tab?", "and asks first")
        SheetCenter.shared.cancelCurrent()
        m.terminals.close(key)
    }

    print("launch options")
    let o = LaunchOptions(arguments: ["Duo", "--state", "flow-zoom-3", "--capture", "/tmp/x.png", "--left", "collapsed"])
    check(o.state == .flowZoom3 && o.capturePath == "/tmp/x.png" && o.collapseLeft && o.capturing, "flags parse")

    check(LaunchOptions(arguments: ["Duo", "--state", "narrow-project", "--window", "1280x800"]).windowSize == CGSize(width: 1280, height: 800), "--window takes <w>x<h> (DL-129)")
    check(SupportFolder.scriptedFlags.contains("--window"), "--window marks a scripted run")

    print("narrow windows (DL-129)")
    do {
        // Project at 1440 → 1280: sides hold at 300 and 460 (each less its divider), the console takes the change.
        let mins: [CGFloat] = [239, 480, 359]
        var w = PaneWidths.resized(current: [299, 679, 459], hidden: [false, false, false], total: 1278, flex: 1, minimums: mins)
        check(w == [299, 520, 459], "1280 wide: 300 | 520 | 460, the console flexes (got \(w))")
        w = PaneWidths.resized(current: [299, 520, 459], hidden: [false, false, false], total: 1218, flex: 1, minimums: mins)
        check(w == [299, 480, 439], "under the console's minimum the right pane gives way first (got \(w))")
        w = PaneWidths.resized(current: [299, 480, 359], hidden: [false, false, false], total: 1078, flex: 1, minimums: mins)
        check(w == [239, 480, 359], "then the left, down to its minimum (got \(w))")
        w = PaneWidths.resized(current: [299, 520, 0], hidden: [false, false, true], total: 1278, flex: 1, minimums: mins)
        check(w == [299, 979, 0], "a hidden right pane stays hidden; the console takes its width (got \(w))")
        check(MapPacking.columnCount(width: 568, items: 6, minWidth: 220, spacing: 14, maxPerRow: 3) == 2, "a 600 map packs two across")
        check(MapPacking.columnCount(width: 908, items: 6, minWidth: 220, spacing: 14, maxPerRow: 3) == 3, "with the action column hidden, three")
        check(MapPacking.columnCount(width: 1400, items: 2, minWidth: 220, spacing: 14, maxPerRow: 3) == 2, "never more columns than topics")
        check(MapPacking.columnCount(width: 200, items: 6, minWidth: 220, spacing: 14, maxPerRow: 3) == 1, "at least one")
        check(MapPacking.columns(heights: [300, 400, 200, 100], count: 2, rowSpacing: 20) == [0, 1, 0, 1], "each topic goes to the shortest column, in order")
        check(DuoAction.resolve(["view", "right", "hide"]) != nil, "duo2 view right (DL-71)")
        check(DuoCommand.toggleRightPane.isEnabled(in: AppModel(fixture: try repoFixture())), "⌥⌘0 is built")
    }

    print("support folder: scripted runs never use the real one (C-21, F-89)")
    do {
        let none: [String: String] = ["HOME": NSHomeDirectory()]
        let given = ["DUO_SUPPORT_DIR": "/tmp/duo-given"]
        for flag in ["--workspace", "--state", "--capture", "--capture-window", "--then"] {
            check(SupportFolder.choose(arguments: ["Duo", flag, "x"], environment: none) == .temporary, "\(flag) without DUO_SUPPORT_DIR → a temporary folder")
        }
        check(SupportFolder.choose(arguments: ["Duo", "--workspace", "/tmp/ws", "--capture-window", "/tmp/x.png", "--then", "wait"], environment: given) == .given("/tmp/duo-given"), "DUO_SUPPORT_DIR always wins")
        check(SupportFolder.choose(arguments: ["Duo"], environment: given) == .given("/tmp/duo-given"), "DUO_SUPPORT_DIR wins on a plain launch too")
        check(SupportFolder.choose(arguments: ["Duo"], environment: none) == .real, "a plain launch uses the real folder")
        check(SupportFolder.choose(arguments: ["Duo", "-NSDocumentRevisionsDebugMode", "YES"], environment: none) == .real, "AppKit's own flags aren't a scripted run")
        check(SupportFolder.choose(arguments: ["Duo", "--state", "overview"], environment: ["DUO_SUPPORT_DIR": ""]) == .temporary, "an empty DUO_SUPPORT_DIR counts as unset")
        // A test build (work tree, bisect, scratch clone) never runs on the real folder, however it's opened (F-198, DL-151).
        check(SupportFolder.choose(arguments: ["Duo"], environment: none, bundleID: SupportFolder.testBundleID) == .temporary, "a plain launch of a test build → a temporary folder")
        check(SupportFolder.choose(arguments: ["Duo"], environment: given, bundleID: SupportFolder.testBundleID) == .given("/tmp/duo-given"), "a test build keeps an explicit DUO_SUPPORT_DIR")
        check(SupportFolder.choose(arguments: ["Duo"], environment: none, bundleID: "com.dudgeon.duo") == .real, "a plain launch of the main build or a release uses the real folder")
        // Only the main checkout's build and releases are com.dudgeon.duo, own duo2:// and register with Launch Services (F-198).
        let bundle = (try? String(contentsOf: repoRoot().appending(path: "scripts/bundle.sh"), encoding: .utf8)) ?? ""
        let plist = bundle.components(separatedBy: "<<PLIST").last?.components(separatedBy: "\nPLIST").first ?? ""
        check(bundle.contains("bundle_id=\"\(SupportFolder.testBundleID)\"; url_types=\"<key>LSUIElement</key><true/>\""), "bundle.sh names test builds \(SupportFolder.testBundleID), with no duo2:// scheme, an accessory until Duo decides (F-227)")
        check(plist.contains("<string>${bundle_id}</string>") && !plist.contains("<string>com.dudgeon.duo</string>") && !plist.contains("<string>duo2</string>"), "bundle.sh's Info.plist takes its bundle id and URL scheme from the build's kind")
        let registers = bundle.components(separatedBy: "\n").enumerated().filter { $0.element.contains("lsregister\" -f") }
        let lines = bundle.components(separatedBy: "\n")
        check(registers.count == 1 && registers.allSatisfy { $0.offset > 0 && lines[$0.offset - 1].contains("\"$kind\" = main") }, "bundle.sh registers only the main checkout's build with Launch Services")
        // Third-party notices (C-82): an entry for every vendored component bundle.sh ships and every linked package, and the file in the bundle.
        let notices = (try? String(contentsOf: repoRoot().appending(path: "THIRD-PARTY-NOTICES.md"), encoding: .utf8)) ?? ""
        let vendored = ["Sparkle": "## Sparkle", "codemirror": "## CodeMirror", "pptx-renderer": "## @aiden0z/pptx-renderer", "docx-viewer": "## @file-viewer/docx"]
        for (dir, heading) in vendored.sorted(by: { $0.key < $1.key }) {
            check(bundle.contains("Vendor/\(dir)/") && notices.contains(heading), "THIRD-PARTY-NOTICES.md has an entry for Vendor/\(dir)")
        }
        let vendorDirs = ((try? FileManager.default.contentsOfDirectory(atPath: repoRoot().appending(path: "Vendor").path)) ?? []).filter { !$0.hasPrefix(".") }
        let shippedDirs = vendorDirs.filter { bundle.contains("Vendor/\($0)/") }
        check(!shippedDirs.isEmpty && Set(shippedDirs).isSubset(of: Set(vendored.keys)), "every Vendor/ folder bundle.sh ships has a notices entry (missing: \(Set(shippedDirs).subtracting(vendored.keys).sorted()))")
        let resolved = (try? String(contentsOf: repoRoot().appending(path: "Package.resolved"), encoding: .utf8)) ?? ""
        let linkedPins = resolved.matches(of: /"identity" : "([^"]+)"/).map { String($0.1) }.filter { !["h", "swift-argument-parser", "swift-png"].contains($0) }
        check(linkedPins == ["swiftterm"] && notices.contains("## SwiftTerm (MIT)"), "every linked Package.resolved dependency has a notices entry (\(linkedPins))")
        check(notices.contains("bge-small-en-v1.5") && notices.contains("JSZip") && notices.contains("mtx-decompressor") && notices.contains("Permission is hereby granted"), "THIRD-PARTY-NOTICES.md carries the model's, JSZip's and the MPL component's notices with licence text")
        // About Duo's credits (DL-176): every component in the standard panel is in the notices file, with its licence and a link to it.
        let tableRows = notices.components(separatedBy: "\n").filter { $0.hasPrefix("| ") }.joined(separator: "\n")
        let creditNames = AboutCredits.components.map { $0.name.components(separatedBy: " (").first! }
        check(!creditNames.isEmpty && creditNames.allSatisfy { n in tableRows.contains(n == "CodeMirror and Lezer" ? "CodeMirror" : n == "pptx-renderer" ? "pptx-renderer" : n) }, "every component in About Duo's credits is in THIRD-PARTY-NOTICES.md's table (\(creditNames))")
        let noticesFile = URL(fileURLWithPath: "/x/Resources/THIRD-PARTY-NOTICES.md")
        let credits = AboutCredits.attributed(noticesURL: noticesFile)
        check(AboutCredits.components.allSatisfy { credits.string.contains($0.name) && credits.string.contains($0.licence) }, "the About credits name each component and its licence")
        var linked: URL?
        credits.enumerateAttribute(.link, in: NSRange(location: 0, length: credits.length)) { v, _, _ in if let u = v as? URL { linked = u } }
        check(linked == noticesFile && AboutCredits.attributed(noticesURL: nil).string == credits.string, "the About credits link to the bundled notices file")
        let commandsSource = (try? String(contentsOf: repoRoot().appending(path: "Sources/DuoKit/Navigation/Commands.swift"), encoding: .utf8)) ?? ""
        check(commandsSource.contains("CommandGroup(replacing: .appInfo)") && commandsSource.contains("Button(\"About Duo\") { AboutCredits.show() }") && Parity.uiOnly["About Duo"] != nil, "the app menu's About Duo opens the panel with the credits, and is listed as UI-only")
        check(bundle.contains("cp \"$root/THIRD-PARTY-NOTICES.md\" \"$app/Contents/Resources/"), "bundle.sh copies THIRD-PARTY-NOTICES.md into Resources")
        // Every flag LaunchOptions reads marks a scripted run.
        let src = (try? String(contentsOf: repoRoot().appending(path: "Sources/DuoKit/Debug/LaunchOptions.swift"), encoding: .utf8)) ?? ""
        let flags = Set(src.matches(of: /case "(--[a-z-]+)"/).map { String($0.1) })
        check(!flags.isEmpty && flags.isSubset(of: SupportFolder.scriptedFlags), "every LaunchOptions flag is a scripted flag (missing: \(flags.subtracting(SupportFolder.scriptedFlags).sorted()))")
        // No other place resolves the folder itself.
        let strays = (FileManager.default.enumerator(at: repoRoot().appending(path: "Sources"), includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? [])
            .filter { $0.pathExtension == "swift" && $0.lastPathComponent != "SupportFolder.swift" && !$0.path.contains("/DuoChecks/") }
            .filter { ((try? String(contentsOf: $0, encoding: .utf8)) ?? "").contains(".applicationSupportDirectory") }
        check(strays.isEmpty, "only SupportFolder resolves Application Support (\(strays.map(\.lastPathComponent)))")
        // The launch step, in this process: a temporary folder, short, exported; then put back.
        let saved = getenv("DUO_SUPPORT_DIR").map { String(cString: $0) }
        unsetenv("DUO_SUPPORT_DIR")
        let real = SupportFolder.duo.path
        check(real.hasSuffix("/Library/Application Support/Duo"), "unset → the real folder (\(real))")
        let choice = SupportFolder.prepareForLaunch(arguments: ["Duo", "--workspace", "/tmp/ws"], environment: [:])
        let temp = ProcessInfo.processInfo.environment["DUO_SUPPORT_DIR"] ?? ""
        check(choice == .temporary && temp.hasPrefix("/tmp/duo-") && FileManager.default.fileExists(atPath: temp), "a scripted launch makes and exports \(temp)")
        check(SupportFolder.duo.path == temp + "/Duo" && ControlEndpoint.file.path.hasPrefix(temp) && DuoPaths.state.path.hasPrefix(temp) && SessionArchive.root.path.hasPrefix(temp) && Migrator.defaultJournalDir.path.hasPrefix(temp), "state, archive, journals and endpoint follow it")
        check(ControlEndpoint.privateSocket.utf8.count < 104, "its socket path is short (\(ControlEndpoint.privateSocket.utf8.count) bytes)")
        check(ChildEnvironment.make(sessionID: nil).contains("DUO_SUPPORT_DIR=\(temp)"), "terminals inherit it, so duo2 in them finds the instance")
        check(SupportFolder.prepareForLaunch(arguments: ["Duo"], environment: ProcessInfo.processInfo.environment) == .given(temp), "an explicit folder is kept, not replaced")
        try? FileManager.default.removeItem(atPath: temp)
        if let saved { setenv("DUO_SUPPORT_DIR", saved, 1) } else { unsetenv("DUO_SUPPORT_DIR") }
    }

    print("isolated instances: no install questions, no focus, no writes outside (C-28, F-113)")
    do {
        let real = SupportFolder.real
        check(!SupportFolder.isIsolated(given: nil) && !SupportFolder.isIsolated(given: ""), "no DUO_SUPPORT_DIR: the real folder, not isolated")
        check(!SupportFolder.isIsolated(given: real.path) && !SupportFolder.isIsolated(given: real.path + "/"), "DUO_SUPPORT_DIR = the real Application Support (Geoff's --workspace Duo): not isolated")
        check(SupportFolder.isIsolated(given: "/tmp/duo-AbC123"), "a temporary folder (F-89): isolated")
        check(SupportFolder.isIsolated(given: NSHomeDirectory() + "/scratch/support"), "an explicit other folder: isolated")
        // Geoff's own launch: --workspace with the real folder keeps it, and installs as before.
        check(SupportFolder.choose(arguments: ["Duo", "--workspace", "/tmp/ws"], environment: ["DUO_SUPPORT_DIR": real.path]) == .given(real.path), "Geoff's --workspace launch keeps the real folder")
        let saved = getenv("DUO_SUPPORT_DIR").map { String(cString: $0) }
        let savedRoot = Installer.testRoot
        Installer.testRoot = nil
        setenv("DUO_SUPPORT_DIR", real.path, 1)
        check(!SupportFolder.isIsolated && Installer.refusal == nil, "with the real folder, the Installer installs as before")
        check(!ChildEnvironment.make(sessionID: nil).contains { $0.hasPrefix("DUO_SUPPORT_DIR=") }, "the real folder isn't handed to terminals, so a test Duo a session launches is isolated")
        unsetenv("DUO_SUPPORT_DIR")
        check(!SupportFolder.isIsolated && Installer.refusal == nil, "a plain launch (no DUO_SUPPORT_DIR) installs as before")
        // An isolated instance: the Installer refuses before touching anything, and the prompt doesn't ask.
        let temp = FileManager.default.temporaryDirectory.appending(path: "duo-iso-\(UUID().uuidString)")
        setenv("DUO_SUPPORT_DIR", temp.path, 1)
        let linkBefore = try? FileManager.default.destinationOfSymbolicLink(atPath: Installer.link.path)
        let mdBefore = try? Data(contentsOf: Installer.claudeMD)
        let ins = Installer.install(cli: "/tmp/elsewhere/Duo.app/Contents/Helpers/duo2"), un = Installer.uninstall()
        check(SupportFolder.isIsolated && ins.lines.count == 1 && ins.lines[0].hasPrefix("Not installed") && un.lines.count == 1 && un.lines[0].hasPrefix("Nothing removed"),
              "isolated: install and uninstall refuse with a line saying why")
        check((try? FileManager.default.destinationOfSymbolicLink(atPath: Installer.link.path)) == linkBefore && (try? Data(contentsOf: Installer.claudeMD)) == mdBefore,
              "isolated: ~/.local/bin/duo2 and CLAUDE.md untouched")
        InstallPrompt.run(cli: "/tmp/elsewhere/Duo.app/Contents/Helpers/duo2")
        check(SheetCenter.shared.queue.isEmpty, "isolated: the launch asks neither the install nor the legacy question")
        let iroot = FileManager.default.temporaryDirectory.appending(path: "duo-iso-root-\(UUID().uuidString)")
        Installer.testRoot = iroot
        check(Installer.refusal == nil && Installer.link.path.hasPrefix(iroot.path), "isolated with DUO_INSTALL_ROOT: allowed, inside the install root")
        Installer.testRoot = savedRoot
        try? FileManager.default.removeItem(at: iroot)
        try? FileManager.default.removeItem(at: temp)
        if let saved { setenv("DUO_SUPPORT_DIR", saved, 1) } else { unsetenv("DUO_SUPPORT_DIR") }
        // Focus goes through DuoFocus (or the debug harness's own key events), so isolation covers it.
        let activators = (FileManager.default.enumerator(at: repoRoot().appending(path: "Sources"), includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? [])
            .filter { $0.pathExtension == "swift" && !["DuoQuestion.swift", "FixtureHarness.swift", "DuoApp.swift"].contains($0.lastPathComponent) && !$0.path.contains("/DuoChecks/") }
            .filter { ((try? String(contentsOf: $0, encoding: .utf8)) ?? "").contains("NSApp.activate") }
        check(activators.isEmpty, "only DuoFocus takes focus (\(activators.map(\.lastPathComponent)))")
        let app = (try? String(contentsOf: repoRoot().appending(path: "Sources/Duo/DuoApp.swift"), encoding: .utf8)) ?? ""
        check(app.contains("if !SupportFolder.isIsolated { NSApp.activate() }"), "the window opens without taking focus when isolated")

        // F-227: a test launch a script started runs in the background; the user's own Duo never does.
        let bg = TestBackground.decide
        check(!bg(["Duo"], [:], false) && !bg(["Duo", "--workspace", "/tmp/ws"], ["DUO_SUPPORT_DIR": real.path], false),
              "the user's own Duo (the real folder, plain or --workspace): never background")
        check(bg(["Duo", "--state", "overview", "--capture", "/tmp/x.png"], [:], true), "a scripted run (temporary folder): background")
        check(bg(["Duo"], ["DUO_SUPPORT_DIR": "/tmp/d-x"], true) && bg(["Duo", "--workspace", "/tmp/ws"], ["DUO_SUPPORT_DIR": "/tmp/d-x"], true),
              "a launch with its own DUO_SUPPORT_DIR: background")
        check(!bg(["Duo"], [:], true), "a test build opened plainly (Finder): shows as before")
        check(!bg(["Duo", "--state", "overview"], ["DUO_TEST_FOREGROUND": "1"], true) && bg(["Duo", "--state", "overview"], ["DUO_TEST_FOREGROUND": "0"], true),
              "DUO_TEST_FOREGROUND=1 (and only 1) brings a test launch forward")
        check(app.contains("DuoFocus.hide(w)") && app.contains("TestBackground.decide(") && app.contains("DuoFocus.startBackground()"),
              "a background launch hides the main window and runs as an accessory")
        let harness = (try? String(contentsOf: repoRoot().appending(path: "Sources/DuoKit/Debug/FixtureHarness.swift"), encoding: .utf8)) ?? ""
        check(harness.components(separatedBy: "NSApp.activate(").count == harness.components(separatedBy: "if !TestBackground.isOn { NSApp.activate(").count,
              "the harness's key events never activate a background launch")
        let notify = (try? String(contentsOf: repoRoot().appending(path: "Sources/DuoKit/Model/AppModel+Notify.swift"), encoding: .utf8)) ?? ""
        check(notify.contains("if TestBackground.isOn { return then(false) }"), "a background launch never asks for notification permission")
        // Every script that launches Duo through LaunchServices does it in the background (open -g).
        let scripts = (try? FileManager.default.contentsOfDirectory(at: repoRoot().appending(path: "scripts"), includingPropertiesForKeys: nil)) ?? []
        let foreground = scripts.filter { $0.pathExtension == "sh" }.filter { url in
            ((try? String(contentsOf: url, encoding: .utf8)) ?? "").split(separator: "\n").contains { line in
                let l = line.trimmingCharacters(in: .whitespaces)
                return !l.hasPrefix("#") && l.range(of: #"(^|[ ;&(])open (-[A-Za-z]+ )*-n "#, options: .regularExpression) != nil && !l.contains("open -g ")
            }
        }
        check(foreground.isEmpty, "scripts open test instances in the background, open -g (\(foreground.map(\.lastPathComponent)))")
    }

    print("tokens")
    check(DuoTextStyle.body.spec.size == 13 && DuoTextStyle.body.spec.lineHeight == 20, "body 13/20")
    check(DuoTextStyle.sectionLabel.spec.uppercase && DuoTextStyle.sectionLabel.spec.tracking == 0.66, "section label caps +0.66")
    check(DuoMetric.paneOverviewActionColumn == 340 && DuoMetric.paneProjectRight == 460, "pane widths")
    // C-22: the editor's H2 and smaller sit 4 lower, from the token the app hands the page.
    let editorSource = (try? String(contentsOf: repoRoot().appending(path: "Vendor/codemirror/src/duo-editor.js"), encoding: .utf8)) ?? ""
    check(EditorController.tokenCSS().contains("--duo-heading-above: \(Int(DuoSpace.gapAboveDocumentHeading))px")
          && editorSource.contains("paddingTop: \"var(--duo-heading-above)\""), "the editor's space above H2 and smaller comes from space.gap.aboveDocumentHeading")

    print("motion (DL-129, DL-130)")
    check(DuoMotionToken.allCases.count == 30 && DuoMotionToken.rowHold.seconds == 5 && DuoMotionToken.sheetIn.ease == .out
          && DuoMotionToken.sheetOut.ease == .in && DuoMotionToken.rowMove.ease == .inOut, "motion tokens: durations and easings from tokens.json")
    // One Reduce Motion flag: no view reads the system setting itself, and nothing springs.
    let motionStrays = (FileManager.default.enumerator(at: repoRoot().appending(path: "Sources/DuoKit"), includingPropertiesForKeys: nil)?
        .compactMap { $0 as? URL } ?? [])
        .filter { $0.pathExtension == "swift" && $0.lastPathComponent != "Motion.swift" }
        .filter { let t = (try? String(contentsOf: $0, encoding: .utf8)) ?? ""
                  return t.contains("accessibilityReduceMotion") || t.contains("accessibilityDisplayShouldReduceMotion") || t.contains(".spring(") }
    check(motionStrays.isEmpty, "motion reads Reduce Motion only through MotionSettings, with no springs (\(motionStrays.map(\.lastPathComponent)))")

    // Q-80: while the pointer is in the session list, rows keep their place; new rows join; gone rows go.
    do {
        func r(_ id: String, _ st: SessionState) -> SidebarRow { SidebarRow(id: id, name: id, state: st, wait: "1m", kind: .session) }
        let fresh = [SidebarSection(id: "needs", title: "Needs you", rows: [r("b", .needsYou), r("a", .needsYou)], needsYou: true),
                     SidebarSection(id: "today", title: "Today", rows: [r("new", .idle), r("c", .idle)])]
        let held = SidebarRow.held(fresh, order: ["needs": ["a"], "today": ["b", "c", "gone"]])
        check(held.map(\.id) == ["needs", "today"] && held[0].rows.map(\.id) == ["a"] && held[1].rows.map(\.id) == ["new", "b", "c"]
              && held[1].rows[1].state == SessionState.needsYou, "a held list keeps rows in place with fresh state, adds new rows, drops gone ones (Q-80)")
    }

    // DL-130, DL-186: the editor page gets Claude's highlight timings from the tokens (zero with Reduce Motion).
    check(EditorController.tokenCSS().contains("--duo-motion-highlight-in-ms: \(MotionSettings.shared.reduce ? 0 : 400)")
          && EditorController.tokenCSS().contains("--duo-motion-highlight-out-ms: \(MotionSettings.shared.reduce ? 0 : 600)")
          && editorSource.contains("--duo-motion-") && editorSource.contains("prefers-reduced-motion"),
          "the editor's highlight fades from motion.highlightIn and highlightOut, and honours Reduce Motion")
    // DL-186: Claude's changes sit on the claudeEdit green, not the selected grey.
    check(EditorController.tokenCSS().contains("--duo-claude-edit: #D6EDDC") || EditorController.tokenCSS().contains("--duo-claude-edit: #1F3A28"),
          "the editor page gets the claudeEdit token")
    check(editorSource.contains("\".duo-added\": { backgroundColor: \"var(--duo-claude-edit)\"") && !editorSource.contains("to { background-color: var(--duo-selected)"),
          "Claude's highlight is drawn on claudeEdit (DL-186)")

    print("cli parity (DL-71, DL-72)")
    check(Set(DuoAction.all.map(\.id)) == Set(ActionID.allCases) && DuoAction.all.count == ActionID.allCases.count, "every action is in the registry once")
    let gaps = parityGaps()
    if !gaps.isEmpty { print("    UI with no verb: " + gaps.joined(separator: "; ")) }
    check(gaps.isEmpty, "every button, menu item, click and drag in the app names a duo2 action (or is listed in Parity.uiOnly)")
    let primerVerbs = DuoAction.primer().matches(of: /`duo2 ([a-z-]+(?: [a-z-]+)?)/).map { String($0.1) }
    check(!primerVerbs.isEmpty && primerVerbs.allSatisfy { DuoAction.resolve($0.split(separator: " ").map(String.init)) != nil }, "the primer names only verbs that exist")
    let forkPrimer = DuoAction.primer(sessionID: "11111111-2222-3333-4444-555555555555", cli: "/Applications/Duo.app/Contents/Helpers/duo2")
    check(forkPrimer.contains("11111111-2222-3333-4444-555555555555") && forkPrimer.contains("/Applications/Duo.app/Contents/Helpers/duo2") && forkPrimer.contains("CLAUDE_CODE_SESSION_ID"),
          "the primer carries the session id and the full path of duo2 (DL-256)")
    check(!forkPrimer.localizedCaseInsensitiveContains("DUO_TOKEN") && !forkPrimer.localizedCaseInsensitiveContains("DUO_SOCKET") && !forkPrimer.contains("endpoint.json"),
          "the primer carries no socket or token (DL-256)")
    check(DuoAction.primer() == DuoAction.primer(sessionID: nil, cli: nil) && !DuoAction.primer().contains("CLAUDE_CODE_SESSION_ID"), "without an id the primer is unchanged")
    check(DuoAction.resolve(["file", "rename", "a.md", "b.md"]).map { $0.0.id == .fileRename && $0.rest == ["a.md", "b.md"] } == true, "two-word verbs resolve")
    check(DuoAction.resolve(["doc-status", "x.md"])?.0.id == .docStatus && DuoAction.resolve(["needs-you"])?.0.id == .needsYou, "old spellings resolve")
    let inv = Invocation(["a.md", "--to", "abc", "--new", "--json", "b"])
    check(inv.positional == ["a.md", "b"] && inv.flags["to"] == "abc" && inv.has("new") && inv.json, "flags and positionals parse")
    let reference = try? String(contentsOf: repoRoot().appending(path: "docs/cli/duo2.md"), encoding: .utf8)
    check(reference == DuoAction.markdown(), "docs/cli/duo2.md is current (regenerate: build/Duo.app/Contents/Helpers/duo2 help --markdown > docs/cli/duo2.md)")
    // The design system Claude Design reads (docs/design/system) is generated from tokens.json.
    let gen = Process()
    gen.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
    gen.arguments = [repoRoot().appending(path: "scripts/gen-design-system.py").path, "--check"]
    gen.standardOutput = FileHandle.nullDevice
    try? gen.run(); gen.waitUntilExit()
    check(gen.terminationStatus == 0, "docs/design/system tokens and icons are current (regenerate: python3 scripts/gen-design-system.py)")

    print("install loop (DL-74, DL-75)")
    let iroot = FileManager.default.temporaryDirectory.appending(path: "duo-install-\(UUID().uuidString)")
    Installer.testRoot = iroot
    defer { Installer.testRoot = nil; try? FileManager.default.removeItem(at: iroot) }
    let cli = iroot.appending(path: "Duo.app/Contents/Helpers/duo2").creatingParent()
    FileManager.default.createFile(atPath: cli.path, contents: Data())
    try? FileManager.default.createDirectory(at: Installer.claudeDir, withIntermediateDirectories: true)
    let mine = "# My rules\n\nBe brief.\n\n<!-- duo:managed-v0.13.0 -->\nlegacy\n<!-- duo:end -->\n"
    try? mine.write(to: Installer.claudeMD, atomically: true, encoding: .utf8)
    check(Installer.needsConsent(cli: cli.path), "asks before installing anything")
    Installer.recordConsent(false, cli: cli.path)
    Installer.install(cli: cli.path)
    check((try? String(contentsOf: Installer.claudeMD, encoding: .utf8)) == mine && !Installer.needsConsent(cli: cli.path), "declined: nothing written, not asked again")
    Installer.recordConsent(true, cli: cli.path)
    Installer.install(cli: cli.path)
    let md1 = (try? String(contentsOf: Installer.claudeMD, encoding: .utf8)) ?? ""
    check(md1.hasPrefix(mine) && md1.contains(Installer.block()) && LegacyDuo.detect(in: Installer.claudeDir).count == 1, "block added after the user's text; legacy's block untouched and still detected as legacy's alone")
    check((try? String(contentsOf: Installer.skillFile, encoding: .utf8)) == Installer.skill(), "skill written")
    check((try? FileManager.default.destinationOfSymbolicLink(atPath: Installer.link.path)) == cli.path, "duo2 linked onto PATH")
    check(Installer.install(cli: cli.path).lines.isEmpty, "a second launch changes nothing")
    let edited = md1.replacingOccurrences(of: "## Duo", with: "## Duo (mine)")
    try? edited.write(to: Installer.claudeMD, atomically: true, encoding: .utf8)
    Installer.install(cli: cli.path)
    check((try? String(contentsOf: Installer.claudeMD, encoding: .utf8)) == edited, "an edited block is left alone")
    try? md1.replacingOccurrences(of: Installer.block() + "\n", with: "").write(to: Installer.claudeMD, atomically: true, encoding: .utf8)
    Installer.install(cli: cli.path)
    Installer.install(cli: cli.path)
    check(!((try? String(contentsOf: Installer.claudeMD, encoding: .utf8)) ?? "").contains("duo2:begin"), "a removed block is never added back")
    Installer.uninstall()
    check(!FileManager.default.fileExists(atPath: Installer.skillFile.path) && (try? FileManager.default.destinationOfSymbolicLink(atPath: Installer.link.path)) == nil
          && ((try? String(contentsOf: Installer.claudeMD, encoding: .utf8)) ?? "").hasPrefix("# My rules"), "uninstall removes exactly what Duo wrote")
    let before = "# Mine\n\n" + Installer.block() + "\n"
    let restored = iroot.appending(path: "restore/CLAUDE.md").creatingParent()
    try? "# Mine\n".write(to: restored, atomically: true, encoding: .utf8)
    Installer.reapplyBlock(ifPresentIn: before, to: restored)
    check(((try? String(contentsOf: restored, encoding: .utf8)) ?? "").contains(Installer.block()), "legacy restore keeps Duo v2's block")
    check(Installer.block().split(separator: " ").count < 110, "the always-on block stays short")

    print("collisions (DL-77, DL-78)")
    let hroot = FileManager.default.temporaryDirectory.appending(path: "duo-history-\(UUID().uuidString)")
    FileHistory.root = hroot
    let doc = URL(fileURLWithPath: "/tmp/some/doc.md")
    FileHistory.snapshot(doc, Data("one".utf8), source: "open")
    FileHistory.snapshot(doc, Data("one".utf8), source: "open")
    FileHistory.snapshot(doc, Data("two".utf8), source: "conflict-theirs")
    let kept = FileHistory.index(doc)
    check(kept.map(\.source) == ["open", "conflict-theirs"] && (try? String(contentsOf: FileHistory.blob(doc, hash: kept[1].hash), encoding: .utf8)) == "two",
          "history keeps each version once, readable")
    try? FileManager.default.removeItem(at: hroot)
    let hookDir = FileManager.default.temporaryDirectory.appending(path: "duo-hooks-\(UUID().uuidString)")
    let withHook = (try? HookEvents.settingsFile(for: "s9", in: hookDir, cli: "/Apps/Duo.app/Contents/Helpers/duo2")).flatMap { try? Data(contentsOf: $0) }
        .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    let pre = ((withHook?["hooks"] as? [String: Any])?["PreToolUse"] as? [[String: Any]])?.first
    check(pre?["matcher"] as? String == "Edit|MultiEdit|Write" && ((pre?["hooks"] as? [[String: Any]])?.first?["command"] as? String)?.hasSuffix("duo2' hook pre-edit") == true,
          "Duo's sessions route Edit, MultiEdit and Write through the edit hook")
    let noHook = (try? HookEvents.settingsFile(for: "s10", in: hookDir)).flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    check((noHook?["hooks"] as? [String: Any])?["PreToolUse"] == nil, "no CLI, no edit hook (the primer and the merge still hold)")
    let ctxHooks = withHook?["hooks"] as? [String: Any]
    for e in ["SessionStart", "UserPromptSubmit"] {
        let cmds = ((ctxHooks?[e] as? [[String: Any]])?.first?["hooks"] as? [[String: Any]])?.compactMap { $0["command"] as? String } ?? []
        check(cmds.count == 2 && cmds[0].hasPrefix("/usr/bin/perl") && cmds[1].hasSuffix("duo2' hook context"), "\(e): the event hook, then the task context hook (DL-116)")
    }
    check((((noHook?["hooks"] as? [String: Any])?["SessionStart"] as? [[String: Any]])?.first?["hooks"] as? [[String: Any]])?.count == 1, "no CLI, no task context hook")
    try? FileManager.default.removeItem(at: hookDir)

    print("task context (DL-116)")
    let tc = FileManager.default.temporaryDirectory.appending(path: "duo-tc-\(UUID().uuidString)")
    let tcProj = tc.appending(path: "proj"), tcOther = tc.appending(path: "other"), told = tc.appending(path: "events")
    for f in [tcProj, tcOther] { try FileManager.default.createDirectory(at: f.appending(path: "tasks"), withIntermediateDirectories: true) }
    let sA = "11111111-2222-3333-4444-555555555555", sB = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
    func note(_ folder: URL, _ name: String, _ text: String) { try? Data(text.utf8).write(to: folder.appending(path: "tasks/\(name)")) }
    func gone(_ folder: URL, _ name: String) { try? FileManager.default.removeItem(at: folder.appending(path: "tasks/\(name)")) }
    let tcFolders = ["proj": tcProj, "other": tcOther]
    func ctx(_ event: String, _ sid: String = sA, cwd: String? = tcProj.path) -> String {
        TaskContext.hook(event, sessionId: sid, now: TaskContext.entries(for: [sid], folders: tcFolders), cwd: cwd, in: told)
    }
    note(tcProj, "exec-review-prep.md", TaskNotes.newNote(title: "Exec review prep", links: [TaskNotes.link(title: "Draft", id: sA)]))
    note(tcProj, "unrelated.md", TaskNotes.newNote(title: "Unrelated", links: [TaskNotes.link(title: "Other", id: sB)]))
    let start = ctx("start")
    print("    start: " + start.replacingOccurrences(of: "\n", with: "\n           "))
    check(start.hasPrefix("Duo: This session is attributed to the task “Exec review prep” (status: open).")
          && start.contains("Its note, tasks/exec-review-prep.md, is the task's brief") && start.contains("`duo2 session task`")
          && !start.contains("Unrelated") && start.split(separator: "\n").count == 3, "start: the one task, its status and note, in three lines")
    check(ctx("prompt") == "", "a prompt with nothing changed adds nothing")
    check(ctx("start", cwd: "/elsewhere").contains(tcProj.appending(path: "tasks/exec-review-prep.md").path), "outside the project the note's path is absolute")
    check(ctx("start") == start && ctx("prompt") == "", "resume and compact (SessionStart again) say it all again; the next prompt nothing")
    // Status changes, then the session joins a second task in another project.
    note(tcProj, "exec-review-prep.md", TaskNotes.settingStatus("review", in: TaskNotes.newNote(title: "Exec review prep", links: [TaskNotes.link(title: "Draft", id: sA)])))
    note(tcOther, "q4-plan.md", TaskNotes.newNote(title: "Q4 plan", links: [TaskNotes.link(title: "Draft", id: sA)]))
    let two = ctx("prompt")
    print("    two:   " + two.replacingOccurrences(of: "\n", with: "\n           "))
    check(two.contains("The task “Exec review prep” is now review (was open).") && two.contains("This session was added to the task “Q4 plan”.")
          && two.contains("This session is attributed to 2 tasks:") && two.contains("- “Q4 plan” (status: open): " + tcOther.appending(path: "tasks/q4-plan.md").path),
          "linked to a second task mid-session: told once, on the next prompt, with both listed")
    check(ctx("prompt") == "", "…and only once")
    // Renamed (the note follows its title, C-24), given an id and archived.
    gone(tcOther, "q4-plan.md")
    note(tcOther, "q4-plan-final.md", "---\nid: 0b9e7c1e-1111-2222-3333-444455556666\narchived: true\n" + TaskNotes.newNote(title: "Q4 plan final", links: [TaskNotes.link(title: "Draft", id: sA)]).dropFirst(4))
    let renamed = ctx("prompt")
    print("    renamed: " + renamed.replacingOccurrences(of: "\n", with: "\n           "))
    check(renamed.contains("The task “Q4 plan” was renamed “Q4 plan final”.") && renamed.contains("q4-plan.md to ") && renamed.contains("q4-plan-final.md")
          && renamed.contains("was archived") && renamed.contains("(status: open, archived, id: 0b9e7c1e-1111-2222-3333-444455556666)"),
          "renamed, moved, archived: told the new title and path, archived tasks still told (marked)")
    // Unlinked from both.
    note(tcProj, "exec-review-prep.md", TaskNotes.newNote(title: "Exec review prep", links: []))
    gone(tcOther, "q4-plan-final.md")
    let unlinked = ctx("prompt")
    print("    unlinked: " + unlinked.replacingOccurrences(of: "\n", with: "\n           "))
    check(unlinked.contains("This session was removed from the task “Exec review prep” (tasks/exec-review-prep.md).")
          && unlinked.contains("removed from the task “Q4 plan final”") && unlinked.hasSuffix("This session has no task now."), "unlinked: told once which tasks it left")
    check(ctx("prompt") == "" && ctx("start") == "", "no task: no output at prompt or start")
    // A session with no task that's never been told: nothing; linked later: told on the next prompt.
    check(ctx("start", sB + "x") == "" && ctx("prompt", "99999999-2222-3333-4444-555555555555") == "", "never attributed: nothing, ever")
    note(tcProj, "exec-review-prep.md", TaskNotes.newNote(title: "Exec review prep", links: [TaskNotes.link(title: "Draft", id: sA)]))
    let added = ctx("prompt")
    check(added.hasPrefix("Duo: This session was added to the task “Exec review prep”.\nThis session is attributed to the task"), "linked mid-session (Make a Task, Add to Task): told on the next prompt")
    check(TaskContext.onPrompt(TaskContext.entries(for: [sA], folders: tcFolders), told: nil, cwd: nil) == TaskContext.atStart(TaskContext.entries(for: [sA], folders: tcFolders), cwd: nil),
          "a session never told (older settings) hears it all on its next prompt")
    let launch = TaskContext.Entry(project: "proj", folder: "/w/proj", path: "tasks/launch.md", title: "Launch", status: "open")
    var after = launch; after.project = "other"; after.folder = "/w/other"
    let movedCtx = TaskContext.onPrompt([after], told: [launch], cwd: "/w/proj") ?? ""
    check(movedCtx.hasPrefix("Duo: The task “Launch” moved to the project other; its note is now /w/other/tasks/launch.md.") && !movedCtx.contains("removed"),
          "Move to Project: told the note's new place, not removed and added")

    print("open sessions read what they're doing (ENH-7, DL-133)")
    check(SessionState.idle.waitText("2d", open: true) == "at prompt" && SessionState.working.waitText("6m", open: true) == "working",
          "open in Duo: idle reads “at prompt”, working reads “working”, in place of the time")
    check(SessionState.needsYou.waitText("4m", open: true) == "4m", "open and needing you: keeps its wait (the longest wait leads)")
    check(SessionState.allCases.allSatisfy { $0.waitText("3d", open: false) == "3d" } && SessionState.idle.waitText(nil, open: false) == nil,
          "not open: the time as before, for every state")
    check(SessionState.readyForReview.waitText(nil, open: true) == nil && SessionState.resolved.waitText("1h", open: true) == "1h",
          "ready for review shows no time, open or not; resolved keeps its own")

    print("@ in chat's composer (ENH-3, DL-133)")
    func tok(_ t: String) -> String? { FileMention.token(in: t, caret: (t as NSString).length)?.query }
    check(tok("Summarise @chec") == "chec" && tok("@") == "" && tok("@docs/che") == "docs/che" && tok("line one\n@x") == "x",
          "the @ word at the caret: after a space, a new line, or at the start; slashes are part of it")
    check(tok("mail me at geoff@example") == nil && tok("@done next") == nil && tok("plain") == nil,
          "not a mention: an @ inside a word (an address), or the caret past a space")
    check(tok("\u{FFFC}@pr") == "pr", "after a dropped file's chip")
    let mid = FileMention.token(in: "Summarise @chec and more", caret: 15)
    check(mid?.range == NSRange(location: 10, length: 5) && mid?.query == "chec", "mid-text: the range covers the @ and the query, up to the caret")
    let tree = ["checklist.md", "data/", "data/guest-checkout.csv", "docs/", "docs/checkout-flow.md", "docs/notes.md", "README.md",
                "research/", "research/checkout-interviews.md", "src/", "src/checkout/", "src/checkout/cart.ts", "src/pay.ts"]
    let chec = FileMention.matches("chec", in: tree).map(\.path)
    print("    @chec: " + chec.joined(separator: ", "))
    check(chec.first == "checklist.md" && chec.prefix(4).allSatisfy { ($0 as NSString).lastPathComponent.lowercased().hasPrefix("chec") || $0.hasSuffix("checkout/") }
          && chec.firstIndex(of: "data/guest-checkout.csv")! > chec.firstIndex(of: "docs/checkout-flow.md")!,
          "a name that starts with it first (shallower, then A–Z), then one that contains it")
    check(FileMention.matches("CHEC", in: tree).map(\.path) == chec, "case doesn't matter")
    check(FileMention.matches("src/c", in: tree).map(\.path) == ["src/checkout/", "src/checkout/cart.ts"], "a path matches too, after names")
    check(FileMention.matches("", in: tree).map(\.path) == ["data/", "docs/", "research/", "src/", "checklist.md", "README.md"],
          "just @: the top level, folders first")
    check(FileMention.matches("zzq", in: tree).isEmpty, "nothing matches: no rows (the menu says so)")
    check(FileMention.matches("", in: (0..<20).map { "f\($0).md" }).count == 8, "eight at most")
    let folderMatch = FileMention.Match(path: "src/checkout/"), fileMatch = FileMention.Match(path: "docs/checkout-flow.md"), top = FileMention.Match(path: "README.md")
    check(folderMatch.isFolder && folderMatch.name == "checkout/" && folderMatch.folder == "src/" && fileMatch.name == "checkout-flow.md"
          && fileMatch.folder == "docs/" && top.folder == "", "a row: the name (a folder keeps its /), and the folder it's in")
    check(fileMatch.inserted == "@docs/checkout-flow.md " && folderMatch.inserted == "@src/checkout/ ", "what goes in: Claude Code's own mention, relative, then a space")
    let mroot = FileManager.default.temporaryDirectory.appending(path: "duo-mention-\(UUID().uuidString)")
    for d in ["docs", ".git", "node_modules/x", "build", ".hidden", "src/deep/er"] { try? FileManager.default.createDirectory(at: mroot.appending(path: d), withIntermediateDirectories: true) }
    for f in ["docs/a.md", ".git/HEAD", "node_modules/x/i.js", "build/out.o", ".hidden/s.md", ".env", "src/deep/er/z.swift", "README.md"] { try? Data().write(to: mroot.appending(path: f)) }
    let walked = Set(FileMention.paths(in: mroot))
    check(walked == ["docs/", "docs/a.md", "src/", "src/deep/", "src/deep/er/", "src/deep/er/z.swift", "README.md"],
          "the project's files and folders at any depth, as the tree lists them: no hidden files, .git, node_modules or build")
    try? FileManager.default.removeItem(at: mroot)

    print("project context (ENH-16, F-146)")
    func brief(_ folder: URL, _ fm: String, claude: String? = nil) {
        try? Data("---\n\(fm)\n---\n\n# \(folder.lastPathComponent)\n".utf8).write(to: folder.appending(path: "PROJECT.md"))
        if let claude { try? Data(claude.utf8).write(to: folder.appending(path: "CLAUDE.md")) }
        else { try? FileManager.default.removeItem(at: folder.appending(path: "CLAUDE.md")) }
    }
    func pctx(_ event: String, _ sid: String = sA, project: String? = nil, cwd: String? = tcProj.path) -> String {
        let b = ProjectContext.folder(project: project, cwd: cwd, folders: tcFolders).flatMap { ProjectContext.brief(name: $0.name, folder: $0.folder) }
        return ProjectContext.hook(event, sessionId: sid, now: b, in: told)
    }
    check(pctx("start", cwd: tc.path) == "" && pctx("prompt", cwd: tc.path) == "", "no PROJECT.md around Claude's folder: nothing, at start or prompt")
    brief(tcProj, "goal: Ship the Q4 plan to the exec team\nhealth: at-risk\nnext: Draft the budget section")
    let pStart = pctx("start")
    print("    start: " + pStart.replacingOccurrences(of: "\n", with: "\n           "))
    check(pStart == "Duo: This session is in the project “proj” (\(tcProj.standardizedFileURL.path)). Its brief, from PROJECT.md (the user sees it on the project's tile in Duo):\n"
          + "- Goal: Ship the Q4 plan to the exec team\n- Health: at risk\n- Next step: Draft the budget section\n" + ProjectContext.tasksLine, "start: name, folder, goal, health, next step, in four lines")
    check(pctx("prompt") == "", "a prompt with nothing changed adds nothing")
    check(pctx("start", cwd: tcProj.appending(path: "tasks").path) == pStart, "a session in a subfolder is told its enclosing project (DL-82)")
    check(pctx("start", project: "proj", cwd: "/elsewhere") == pStart, "a session Duo files under the project is told it, wherever Claude runs")
    check(pctx("start") == pStart && pctx("prompt") == "", "resume, clear and compact (SessionStart again) say it all again; the next prompt nothing")
    brief(tcProj, "goal: Ship the Q4 plan to the exec team\nhealth: on-track\nnext: Review with finance")
    let pChanged = pctx("prompt")
    print("    changed: " + pChanged.replacingOccurrences(of: "\n", with: "\n             "))
    check(pChanged == "Duo: The project's health is now “on track” (was “at risk”).\nThe project's next step is now “Review with finance” (was “Draft the budget section”).",
          "health and next changed: told once, on the next prompt, one line each")
    check(pctx("prompt") == "", "…and only once")
    brief(tcProj, "goal: \"\"\nhealth: on-track\nnext: Review with finance")
    check(pctx("prompt") == "Duo: The project's goal was cleared (was “Ship the Q4 plan to the exec team”).", "goal cleared: told")
    // The guide's workaround: CLAUDE.md imports the brief, so only the name and folder.
    brief(tcProj, "goal: Ship it\nhealth: on-track\nnext: Review", claude: "# proj\n\nSee @PROJECT.md for the brief.\n")
    let pImported = pctx("start")
    check(pImported == "Duo: This session is in the project “proj” (\(tcProj.standardizedFileURL.path)). Its CLAUDE.md imports PROJECT.md, so you already have its goal, health and next step.\n" + ProjectContext.tasksLine,
          "CLAUDE.md imports @PROJECT.md: not repeated, one line")
    brief(tcProj, "goal: Ship it\nhealth: on-track\nnext: Review", claude: "Mentions PROJECT.md and @PROJECT.mdx but imports neither.\n")
    check(pctx("start").contains("- Goal: Ship it"), "a mention of PROJECT.md, or another file, isn't an import")
    brief(tcProj, "goal: Ship it\nhealth: on-track\nnext: Review", claude: "@./PROJECT.md\n")
    check(pctx("start") == pImported, "@./PROJECT.md is an import too")
    check(pctx("prompt") == "", "imported: a prompt with nothing changed adds nothing")
    brief(tcProj, "goal: Ship it by Friday\nhealth: on-track\nnext: Review", claude: "@PROJECT.md\n")
    check(pctx("prompt") == "Duo: The project's goal is now “Ship it by Friday” (was “Ship it”).", "imported: a change mid-session is still told (CLAUDE.md was read at start)")
    // A new project's PROJECT.md (health only).
    brief(tcProj, "goal: \"\"\nhealth: on-track\nnext: \"\"")
    check(pctx("start") == "Duo: This session is in the project “proj” (\(tcProj.standardizedFileURL.path)). Its PROJECT.md has no goal or next step yet.\n" + ProjectContext.tasksLine,
          "a brand-new brief: one line, no empty fields")
    // Never told (a session started before ENH-16) hears it all on its next prompt; a session moving out of the project is told so.
    brief(tcProj, "goal: Ship it\nhealth: on-track\nnext: Review")
    check(pctx("prompt", sB) == pctx("start", sB + "-fresh"), "a session never told hears it all on its next prompt")
    check(pctx("prompt", sB, cwd: tc.path) == "Duo: This session is no longer in a project with a _PROJECT.md (it was in “proj”).", "left the project: told once")
    check(pctx("prompt", sB, cwd: tc.path) == "", "…and only once")
    brief(tcOther, "goal: Other goal\nhealth: on-track\nnext: Other next")
    check(pctx("prompt", sB, cwd: tcOther.path).hasPrefix("Duo: This session is in the project “other”"), "joined a project mid-session: told it in full")
    check(pctx("prompt", sB, cwd: tcProj.path).hasPrefix("Duo: This session's project is now “proj” (was “other”).\nThis session is in the project “proj”"), "moved to another project: told which, then the brief")
    // With a task too: the project first, then the task, one blank line apart, all in one additionalContext.
    let both = ProjectContext.joined(pctx("start", "33333333-2222-3333-4444-555555555555"), ctx("start"))
    print("    both:  " + both.replacingOccurrences(of: "\n", with: "\n           "))
    check(both.hasPrefix("Duo: This session is in the project “proj”") && both.contains("- Next step: Review\n" + ProjectContext.tasksLine + "\n\nDuo: This session is attributed to the task “Exec review prep”"), "project then task, one blank line apart")
    check(ProjectContext.joined("", "") == "" && ProjectContext.joined("", "a") == "a", "nothing to say: no output; one part: just it")
    try? FileManager.default.removeItem(at: tc)

    check(DuoAction.primer().contains("duo2 doc edit --stdin") && DuoAction.primer().contains("not with Edit, Write or shell redirection"),
          "the primer tells Claude how to edit open documents without the hook")
    check(DuoAction.primer().contains("`duo2 task new") && DuoAction.primer().contains("`duo2 tasks") && DuoAction.primer().contains("TASKS.md"),
          "the primer lists the task verbs and says not to write a TASKS.md (F-343)")
    check(Installer.skill().contains("tasks, to-dos") && Installer.skill().contains("## Tasks") && Installer.skill().contains("--no-open"),
          "the duo2 skill's trigger and a Tasks section mention tasks (F-343)")
    check(ProjectContext.atStart(.init(name: "p", folder: "/p"))?.contains("duo2 task new") == true, "the hook context names tasks even with none (F-343)")
    check(Invocation(["--no-open", "A title"]).positional == ["A title"], "--no-open takes no value")

    print("checking documents: guidance and doc layout (F-378, C-115)")
    let skillText = Installer.skill(), primerText = DuoAction.primer()
    check(skillText.contains("## Checking documents") && skillText.contains("structure, not pixels") && skillText.contains("`duo2 doc layout") && skillText.contains("`duo2 doc outline")
          && skillText.contains("Don't start `soffice`") && skillText.contains("Google Docs"), "the duo2 skill has a Checking documents section: structure for Google Docs, no soffice")
    check(primerText.contains("`duo2 doc layout") && primerText.contains("soffice") && primerText.contains("structure, not pixels") && primerText.contains("`duo2 doc screenshot"),
          "the primer has one line on checking documents, naming only verbs that exist")
    check(skillText.contains("`duo2 doc screenshot <file.docx> [--all]`") && skillText.contains(".duo/screenshots/"), "the skill says how to see a document: doc screenshot")
    check(!skillText.contains("convert --as pdf") && skillText.contains("There are no page numbers"), "the guidance says there are no page numbers and offers no PDF route")
    do {
        let dir = FileManager.default.temporaryDirectory.appending(path: "duo-layout-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir.appending(path: "word"), withIntermediateDirectories: true)
        let ns = "xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\" xmlns:wp=\"http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing\""
        func cell(_ w: Int, _ t: String) -> String { "<w:tc><w:tcPr><w:tcW w:w=\"\(w)\" w:type=\"dxa\"/></w:tcPr><w:p><w:r><w:t>\(t)</w:t></w:r></w:p></w:tc>" }
        func image(_ cx: Int, _ name: String) -> String {
            "<w:p><w:r><w:drawing><wp:inline><wp:extent cx=\"\(cx)\" cy=\"914400\"/><wp:docPr id=\"1\" name=\"\(name)\" descr=\"a chart\"/></wp:inline></w:drawing></w:r></w:p>"
        }
        let body = """
        <w:p><w:r><w:t>Intro</w:t></w:r></w:p>
        <w:tbl><w:tblPr><w:tblW w:w="9360" w:type="dxa"/></w:tblPr><w:tblGrid><w:gridCol w:w="3000"/><w:gridCol w:w="3000"/><w:gridCol w:w="3720"/></w:tblGrid>
        <w:tr>\(cell(3000, "Wide one"))\(cell(3000, "b"))\(cell(3720, "c"))</w:tr></w:tbl>
        \(image(6858000, "Big chart"))
        <w:p><w:pPr><w:sectPr><w:pgSz w:w="12240" w:h="15840"/><w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440" w:header="720" w:footer="720" w:gutter="0"/></w:sectPr></w:pPr></w:p>
        <w:tbl><w:tblPr><w:tblW w:w="100%" w:type="pct"/></w:tblPr><w:tblGrid><w:gridCol w:w="4680"/><w:gridCol w:w="4680"/></w:tblGrid>
        <w:tr>\(cell(4680, "Percent"))\(cell(4680, "x"))</w:tr></w:tbl>
        <w:tbl><w:tblPr><w:tblW w:w="9360" w:type="dxa"/></w:tblPr><w:tblGrid><w:gridCol w:w="4680"/><w:gridCol w:w="4680"/></w:tblGrid>
        <w:tr>\(cell(4680, "Fits"))\(cell(4680, "y"))</w:tr></w:tbl>
        \(image(2743200, "Small chart"))
        <w:sectPr><w:pgSz w:w="15840" w:h="12240" w:orient="landscape"/><w:pgMar w:top="720" w:right="720" w:bottom="720" w:left="720" w:header="720" w:footer="720" w:gutter="0"/></w:sectPr>
        """
        try "<?xml version=\"1.0\"?><w:document \(ns)><w:body>\(body)</w:body></w:document>".write(to: dir.appending(path: "word/document.xml"), atomically: true, encoding: .utf8)
        try "<?xml version=\"1.0\"?><Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/word/document.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml\"/></Types>".write(to: dir.appending(path: "[Content_Types].xml"), atomically: true, encoding: .utf8)
        try FileManager.default.createDirectory(at: dir.appending(path: "_rels"), withIntermediateDirectories: true)
        try "<?xml version=\"1.0\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"word/document.xml\"/></Relationships>".write(to: dir.appending(path: "_rels/.rels"), atomically: true, encoding: .utf8)
        let zipP = Process(); zipP.executableURL = URL(fileURLWithPath: "/usr/bin/zip"); zipP.currentDirectoryURL = dir
        zipP.arguments = ["-q", "-r", "layout.docx", "[Content_Types].xml", "_rels", "word"]; try zipP.run(); zipP.waitUntilExit()
        let l = try Docx.layout(dir.appending(path: "layout.docx"))
        check(l.sections.count == 2 && l.sections[0].textWidth == 468 && l.sections[0].orientation == "portrait" && l.sections[0].marginLeft == 72 && !l.sections[0].assumed,
              "doc layout: section 1 is Letter portrait with 1 in margins, text width 468 pt")
        check(l.sections[1].textWidth == 720 && l.sections[1].orientation == "landscape" && l.sections[1].pageWidth == 792, "…section 2 is landscape with 0.5 in margins, text width 720 pt")
        check(l.tables.count == 3 && l.tables.map(\.section) == [1, 2, 2] && l.tables[0].columns == [150, 150, 186] && l.tables[0].gridWidth == 486 && l.tables[0].declaredWidth == 468,
              "…tables: their section, column widths, grid and declared width")
        check(l.tables[0].warnings.count == 2 && l.tables[0].warnings.contains { $0.contains("wider than the 468 pt") } && l.tables[0].warnings.contains { $0.contains("differs from its columns") },
              "…a table wider than the text width, and one whose width disagrees with its columns, are warned")
        check(l.tables[1].widthType == "pct" && l.tables[1].warnings.contains { $0.contains("percentage") } && l.tables[2].warnings.isEmpty,
              "…a percentage width is warned; a table that fits in its landscape section is not")
        check(l.images.count == 2 && l.images[0].width == 540 && l.images[0].warnings.count == 1 && l.images[0].section == 1 && l.images[1].section == 2 && l.images[1].warnings.isEmpty && l.images[0].alt == "a chart",
              "…pictures: 540 pt wide is wider than 468; 216 pt fits the landscape section")
        check(l.tables[0].afterParagraph == 1 && l.images[0].paragraph == 5 && l.images[1].paragraph == 11, "…each says which paragraph it follows or is in, counted as doc outline counts")
        let text = AppModel.layoutText(l, path: "~/x.docx")
        check(text.contains("text width 468 pt") && text.contains("Warnings:") && text.contains("Table 1") && !text.lowercased().contains("page number"), "…the text report lists sections, tables, pictures and warnings, with no page numbers")
        check(DuoAction.resolve(["doc", "layout", "a.docx"]).map { $0.0.id == .docLayout } == true, "doc layout is a duo2 verb (DL-71)")

        // Tables at the document's own widths (Q-258, option A): in the viewer a wide table scrolls in a box of its own,
        // and `doc screenshot` draws it whole, with the text still flowing at the pane's width.
        DocxViewer.defaultResources = repoRoot().appending(path: "Vendor/docx-viewer")
        let tableViewer = DocxViewer()
        let tableWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 800), styleMask: [.borderless], backing: .buffered, defer: false)
        tableWindow.contentView = tableViewer.webView
        func spin(_ s: TimeInterval, until ready: () -> Bool = { false }) { let end = Date().addingTimeInterval(s); while Date() < end, !ready() { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) } }
        var drawn = false
        tableViewer.open(dir.appending(path: "layout.docx"))
        tableViewer.whenSettled { drawn = true }
        spin(40) { drawn }
        spin(0.5)
        var probe: Any??
        tableViewer.inspect("const b = document.querySelector('#host .duo-tablebox'); const t = b && b.querySelector('table'); return b ? { boxes: document.querySelectorAll('#host .duo-tablebox').length, overflow: getComputedStyle(b).overflowX, scrolls: b.scrollWidth > b.clientWidth + 1, box: b.clientWidth, table: t.getBoundingClientRect().width, tableMax: getComputedStyle(t).maxWidth, nested: document.querySelectorAll('#host td .duo-tablebox').length } : null") { probe = .some($0) }
        spin(5) { probe != nil }
        let p = (probe.flatMap { $0 }) as? [String: Any]
        check(tableViewer.state == .ready && p != nil, "the layout fixture is drawn in the viewer (\(tableViewer.state))")
        check((p?["boxes"] as? Int) == 3 && (p?["overflow"] as? String) == "auto" && (p?["scrolls"] as? Bool) == true && (p?["tableMax"] as? String) == "none" && (p?["nested"] as? Int) == 0,
              "the viewer boxes each table, which scrolls sideways when wider than the sheet, with no max-width on it (\(String(describing: p)))")
        check(((p?["table"] as? Double) ?? 0) > ((p?["box"] as? Double) ?? 1000) + 100, "…and the table keeps the document's own column widths rather than being squeezed to the box")

        var shot: ([String], String?, String?)?
        OffscreenShot.word(dir.appending(path: "layout.docx"), width: 460, all: false, name: "layout", into: dir.appending(path: "shots")) { shot = ($0, $1, $2) }
        spin(60) { shot != nil }
        let shotFile = shot?.0.first.map { URL(fileURLWithPath: $0) }
        let shotRep = shotFile.flatMap { try? Data(contentsOf: $0) }.flatMap { NSBitmapImageRep(data: $0) }
        check(shot?.2 == nil && shotRep != nil && (shotRep?.pixelsWide ?? 0) > 460 * 2 + 40 && (shotRep?.pixelsHigh ?? 0) > 200,
              "doc screenshot draws the document out of sight, wider than the pane when a table is (\(shotRep?.pixelsWide ?? 0)×\(shotRep?.pixelsHigh ?? 0) px, \(shot?.2 ?? "no error"))")
        check(shot?.0.first?.contains("/shots/layout-01.png") == true, "…as a numbered PNG in the folder asked for")
        var plain: ([String], String?, String?)?
        OffscreenShot.word(dir.appending(path: "layout.docx"), width: 800, all: false, name: "plain", into: dir.appending(path: "shots")) { plain = ($0, $1, $2) }
        spin(60) { plain != nil }
        let plainRep = plain?.0.first.flatMap { try? Data(contentsOf: URL(fileURLWithPath: $0)) }.flatMap { NSBitmapImageRep(data: $0) }
        check(plain?.2 == nil && [800, 1600].contains(plainRep?.pixelsWide ?? 0), "…and at the width asked for (--width 800) when nothing is wider (\(plainRep?.pixelsWide ?? 0) px)")
        check(DuoAction.resolve(["doc", "screenshot", "a.docx"]).map { $0.0.id == .docScreenshot } == true && DuoAction.resolve(["browser", "scroll", "down"]).map { $0.0.id == .browserScroll } == true,
              "doc screenshot and browser scroll are duo2 verbs (DL-71)")
        try? FileManager.default.removeItem(at: dir)
    } catch { check(false, "doc layout checks ran: \(error)") }

    print("privacy prompts (F-53)")
    let home = FileManager.default.homeDirectoryForCurrentUser
    check(FileSource.files(in: home).isEmpty, "the home folder is never walked for files")
    check(ProtectedFolders.skip(home.appending(path: "Music"), root: home) == true
          && ProtectedFolders.skip(home.appending(path: "Pictures"), root: home) == true
          && ProtectedFolders.skip(home.appending(path: "Documents"), root: home.appending(path: "Documents")) == false
          && ProtectedFolders.skip(home.appending(path: "repos"), root: home) == false,
          "walks never enter Music, Photos, Documents… unless the project lives inside them")
    check(FileSource.files(in: URL(fileURLWithPath: "/")).isEmpty && FileSource.files(in: home.deletingLastPathComponent()).isEmpty,
          "folders above home are never walked for files (a session started in / or /Users)")
    try midTurnChecks()  // MidTurnChecks.swift: messages typed mid-turn (C-173, F-638)
    try cli325Checks()  // Cli325Checks.swift: Claude Code 2.1.323 to 2.1.325 (F-731 to F-734)
    try cli337Checks()  // Cli337Checks.swift: Claude Code 2.1.337 (F-765)
    try cli346Checks()  // Cli346Checks.swift: Claude Code 2.1.346 (F-767)
    try cli353Checks()  // Cli353Checks.swift: Claude Code 2.1.353 (F-769)
    try btwChecks()  // BtwChecks.swift: /btw in chat, the side card (DL-344, F-688 to F-690)
    try rewindChecks()  // RewindChecks.swift: a rewound transcript's live branch (F-656)
    walkGuardChecks()  // WalkGuardChecks.swift: every walk goes through ProtectedFolders (F-302)

    print("Claude folders (DL-103)")
    let cw = FileManager.default.temporaryDirectory.appending(path: "duo-claude-\(UUID().uuidString)")
    for (dir, file) in [("", "HOME.md"), ("tool", "CLAUDE.md"), ("tool/pkg", "CLAUDE.md"), ("tool/inner", "PROJECT.md"),
                        ("proj", "PROJECT.md"), ("proj/sub", "CLAUDE.md"), ("plain", "notes.md")] {
        try FileManager.default.createDirectory(at: cw.appending(path: dir), withIntermediateDirectories: true)
        try "---\ngoal: x\n---\n".write(to: cw.appending(path: dir).appending(path: file), atomically: true, encoding: .utf8)
    }
    let cscan = ProjectDiscovery.scanAll(root: cw)
    check(cscan.claudeFolders.map(\.lastPathComponent) == ["tool"],
          "a CLAUDE.md folder is found; one inside it or inside a project is part of that one")
    check(Set(cscan.projects.map(\.folder.lastPathComponent)) == [cw.lastPathComponent, "inner", "proj"],
          "projects are still found, inside a Claude folder too")
    let (csnap, cfolders, _) = LiveSnapshot.build(noHistory(cw), beacons: [])
    let toolEntry = csnap.projects.first { $0.name == "tool" }
    check(toolEntry?.isFolderOnly == true && toolEntry?.hasClaudeMD == true && cfolders["tool"] != nil
          && csnap.sessions(inProject: "tool").isEmpty && csnap.projects.contains { $0.name == "plain" } == false,
          "a Claude folder without sessions is on the map as a folder; a plain folder isn't")
    let toolFiles = FileSource.files(in: cw.appending(path: "tool"), excluding: [cw.appending(path: "tool/inner").path]).map(\.relative)
    check(toolFiles.contains("CLAUDE.md") && toolFiles.contains("pkg/CLAUDE.md") && !toolFiles.contains("inner/PROJECT.md"),
          "a folder's files leave out a searched folder inside it, so no file is indexed twice")
    try? FileManager.default.removeItem(at: cw)

    print("send to claude (DL-67, DL-68)")
    let hostile = SendFormat.documentSelection("ok\u{1b}[201~rm -rf ~\r\nnext", path: "a\nb.md", fromLine: 1, toLine: 2)
    check(!hostile.contains("\u{1b}") && !hostile.contains("\r") && hostile.hasPrefix("From a b.md, lines 1–2:\n> ok[201~rm -rf ~\n> next"), "control characters can't escape the paste; fields stay on one line")
    check(SendFormat.file("docs/my notes.md") == "@\"docs/my notes.md\" " && SendFormat.file("docs/prd.md") == "@docs/prd.md ", "file references, quoted when they have spaces")
    let el = SendFormat.Element(tag: "button", label: "button#pay", selector: "#pay", trail: ["Checkout", "Payment"], text: "Pay", attributes: ["type": "submit"],
                                styles: ["color": "red"], rect: [1, 2, 30, 40], html: "<button>```</button>", url: "file:///x.html", title: "T")
    let ep = SendFormat.element(el, path: "x.html", screenshot: "/tmp/e.png")
    check(ep.contains("````html\n<button>```</button>\n````") && ep.contains("under: Checkout › Payment") && ep.contains("screenshot: /tmp/e.png"), "element payload: fence outgrows backticks, trail, screenshot")
    check(SendFormat.documentSelection(String(repeating: "x", count: 9000), path: "a", fromLine: 1, toLine: 1).count < SendFormat.cap + 100, "payloads are capped")

    print("the map with many projects (DL-104)")
    var many = f
    many.topics += ["~/repos", "~/Desktop"]
    func decoded<T: Decodable>(_ value: [String: Any]) -> T {
        try! JSONDecoder().decode(T.self, from: JSONSerialization.data(withJSONObject: value))
    }
    func folder(_ name: String, _ parent: String) -> Fixture.Project {
        decoded(["name": name, "topic": parent, "path": "\(parent)/\(name)", "goal": "", "kind": "folder"])
    }
    func idle(_ name: String, _ project: String, _ wait: String, _ state: SessionState = .idle) -> Fixture.Session {
        decoded(["name": name, "project": project, "state": state.rawValue, "wait": wait])
    }
    for (i, n) in ["alpha", "bravo", "charlie", "delta", "echo", "foxtrot", "golf"].enumerated() {
        many.projects.append(folder(n, "~/repos"))
        many.sessions.append(idle("s-\(n)", n, "\(i + 1)d"))
    }
    many.projects.append(folder("zulu", "~/Desktop"))
    many.sessions.append(idle("s-zulu", "zulu", "2h"))
    many.projects.append(folder("board-deck", "~/Desktop"))
    many.sessions.append(idle("Slide 7", "board-deck", "9m", .needsYou))
    let m1 = MapLayout.build(many, sort: .recent, filter: "")
    check(m1.home?.name == "home" && m1.homeColumns.map(\.topic) == ["", "Payments", "Growth", "Platform"], "Home's tile, then Home's columns as tiles")
    check(m1.active.map(\.name) == ["board-deck"], "a folder outside Home that needs you is a tile, not a row")
    check(m1.outside.map(\.topic) == ["~/Desktop", "~/repos"], "Recent: the group with the newest activity first")
    check(m1.outside.last?.projects.map(\.name) == ["alpha", "bravo", "charlie", "delta", "echo"] && m1.outside.last?.hidden == 2,
          "rows newest first, five, then + n more")
    let m2 = MapLayout.build(many, sort: .name, filter: "", openGroups: ["~/repos"])
    check(m2.outside.map(\.topic) == ["~/Desktop", "~/repos"] && m2.outside.last?.projects.count == 7 && m2.outside.last?.hidden == 0,
          "Name: groups and rows by name; an opened group shows every row")
    check(m2.homeColumns.first { $0.topic == "Payments" }?.projects.map(\.name) == ["checkout-redesign", "fraud-rules-review", "refunds-api-spec"], "Name orders Home's tiles too")
    let m3 = MapLayout.build(many, sort: .name, filter: "ECH")
    check(m3.home == nil && m3.homeColumns.isEmpty && m3.outside.flatMap(\.projects).map(\.name) == ["echo"] && m3.shown == 1,
          "the filter matches names and paths, ignoring case")
    check(m3.total == many.projects.count && m1.outsideTotal == 9, "counts before the filter")
    let settled = MapLayout.build(many, sort: .recent, filter: "", settled: ["golf": .greatestFiniteMagnitude])
    check(settled.outside.first?.topic == "~/repos" && settled.outside.first?.projects.first?.name == "golf", "the order holds what was settled on arrival")
    check(MapLayout.minutesAgo("3d") == 4320 && MapLayout.minutesAgo("at prompt") == 0 && MapLayout.minutesAgo(nil) == nil, "wait words to minutes")
    check(MapLayout.homeSessions(many).first?.state == .needsYou, "Home's tile lists its sessions in attention order")

    print("files that aren't text never open in the editor (C-26, F-102)")
    let binDir = FileManager.default.temporaryDirectory.appending(path: "duo-bin-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: binDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: binDir) }
    let zipBytes = Data([0x50, 0x4B, 0x03, 0x04, 0x14, 0x00, 0x06, 0x00]) + Data("[Content_Types].xml".utf8)
    for (name, data) in [("deck.pptx", Data("not even a zip".utf8)), ("mystery.blob", zipBytes), ("notes.md", Data("# Notes\n\tcafé ✓\n".utf8)),
                         ("app.ts", Data("export const a = 1\n".utf8)), ("logo.svg", Data("<svg xmlns='http://www.w3.org/2000/svg'/>".utf8)),
                         ("Makefile", Data("all:\n\tswift build\n".utf8)), ("table.data", Data("a,b\n1,2\n".utf8)),
                         ("raw.bin", Data((0..<200).map { UInt8(1 + $0 % 8) })), ("empty.txt", Data()), ("shot.png", Data("x".utf8))] {
        try data.write(to: binDir.appending(path: name))
    }
    let bin = { (n: String) in FileKind.isBinary(binDir.appending(path: n)) }
    check(bin("deck.pptx") && bin("shot.png"), "a PowerPoint deck or an image is binary by its type, whatever is in it")
    check(bin("mystery.blob") && bin("raw.bin"), "an unknown type is sniffed: NUL bytes or control characters make it binary")
    check(!bin("notes.md") && !bin("Makefile") && !bin("table.data") && !bin("empty.txt"), "Markdown, a Makefile, text in an unknown type and an empty file are text")
    check(!bin("app.ts") && !bin("logo.svg"), "TypeScript (an MPEG stream to the system) and SVG (an image that is text) open as text")
    check(FileKind.quickLookPreviews(binDir.appending(path: "deck.pptx")) && !FileKind.quickLookPreviews(binDir.appending(path: "raw.bin")),
          "Quick Look previews a deck; an unknown binary gets the note")

    print("reading a PowerPoint deck for the agent (ENH-12, DL-121)")
    let decks = repoRoot().appending(path: "Spikes/PptxViewer/decks")
    let shapesDeck = try Pptx.outline(decks.appending(path: "shapes.pptx"))
    let diamond = shapesDeck.last?.shapes.first { $0.name == "Diamond 6" }
    check(shapesDeck.count == 2 && diamond?.id == 7 && diamond?.inGroups == ["Group 2", "Group 4"] && diamond?.text == "Ship?",
          "a shape in a group in a group: its id, its groups outermost first, its text")
    check(diamond?.box == Pptx.Box(x: 912, y: 173, w: 230, h: 154), "its box in slide pixels, the same the viewer reported (\(String(describing: diamond?.box)))")
    let dataDeck = try Pptx.outline(decks.appending(path: "data.pptx"))
    check(dataDeck[0].shapes.first { $0.type == "table" }?.text == "Region\tQ2\tQ3\nNorth\t1.2m\t1.4m\nSouth\t0.9m\t1.1m\nWest\t2.0m\t1.8m", "a table reads as tab-separated rows")
    let bar = dataDeck[1].shapes.first { $0.type == "chart" }
    check(bar?.chart == "bar" && bar?.series == [.init(name: "Q2", values: [1.2, 0.9, 2.0]), .init(name: "Q3", values: [1.4, 1.1, 1.8])], "a chart gives its kind and series")
    let basics = try Pptx.outline(decks.appending(path: "basics.pptx"), slide: 2)
    check(basics.count == 1 && basics[0].number == 2 && basics[0].notes == "Mention the churn number first."
          && basics[0].shapes.contains { $0.text?.hasPrefix("Revenue up 12% on the quarter\nNew customers: 41") == true }, "one slide: its bullets as lines and its speaker notes")
    check((try? Pptx.outline(binDir.appending(path: "notes.md"))) == nil && (try? Pptx.outline(binDir.appending(path: "mystery.blob"))) == nil,
          "a file that isn't a deck is refused, not misread")

    print("the PowerPoint viewer draws what the outline names (ENH-12, DL-125)")
    do {
        _ = NSApplication.shared
        let viewer = DeckViewer(resources: repoRoot().appending(path: "Vendor/pptx-renderer"))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 800), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = viewer.webView
        func settle(_ deck: URL) -> Bool {
            var done = false
            viewer.open(deck)
            viewer.whenSettled { done = true }
            let until = Date().addingTimeInterval(30)
            while !done, Date() < until { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
            return done
        }
        for name in ["basics", "data", "shapes"] {
            let deck = decks.appending(path: "\(name).pptx")
            guard settle(deck), viewer.state == .ready else { check(false, "\(name).pptx is drawn (\(viewer.state))"); continue }
            var drawn: [[String: Any]]?
            viewer.drawnShapes { drawn = $0 }
            while drawn == nil { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
            let outline = try Pptx.outline(deck)
            // Every shape the file has, on its slide with its id, name and groups, is on screen with
            // the same identity (placeholders the layout leaves empty draw nothing, as in PowerPoint).
            let seen = Set(drawn!.map { "\($0["slide"] ?? "")/\($0["id"] ?? "")/\($0["name"] ?? "")/\(($0["groups"] as? [String] ?? []).joined(separator: ">"))" })
            let want = outline.flatMap { s in s.shapes.map { "\(s.number)/\($0.id)/\($0.name)/\($0.inGroups.joined(separator: ">"))" } }
            let missing = want.filter { !seen.contains($0) }
            check(viewer.count == outline.count && missing.isEmpty && seen.count == Set(want).count,
                  "\(name).pptx: \(viewer.count) slides, and all \(want.count) shapes drawn carry the outline's slide, id, name and groups\(missing.isEmpty ? "" : "; missing \(missing)")")
        }
        check(viewer.blocked.isEmpty, "the page's policy blocked nothing the renderer needs, charts included (\(viewer.blocked))")
        // The picker: a shape frozen by its slide and id is described as the outline gives it.
        var picked = false
        viewer.pick(selector: "2/7") { picked = $0 }
        let until = Date().addingTimeInterval(5)
        while !picked, Date() < until { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        let s = viewer.pickedShape
        check(s?.name == "Diamond 6" && s?.slide == 2 && s?.count == 2 && s?.groups == ["Group 2", "Group 4"] && s?.text == "Ship?",
              "picking slide 2's shape 7 gives Diamond 6 in its two groups, with its text (\(String(describing: s)))")
        if let b = s?.box, b.count == 4 {
            check(abs(b[0] - 912) <= 2 && abs(b[1] - 173) <= 2 && abs(b[2] - 230) <= 2 && abs(b[3] - 154) <= 2, "its box matches the outline's 912,173 230×154 (\(b))")
        } else { check(false, "the picked shape has a box") }
        if let s {
            let text = SendFormat.shape(s, path: "decks/Garden plan.pptx", screenshot: "/tmp/x.png")
            check(text.hasPrefix("From decks/Garden plan.pptx, slide 2 of 2, the shape \"Diamond 6\" (id 7):\ntype: shape · in groups: Group 2 › Group 4\ntext: \"Ship?\"\nbox: ")
                  && text.contains(" on a 1280×720 slide\nthe whole slide: duo2 slide shapes \"decks/Garden plan.pptx\" 2\nscreenshot: /tmp/x.png"),
                  "what Claude receives reads as board D")
        }
        viewer.stopPicking()
        // A deck Duo can't draw says why before trying (board E).
        let locked = binDir.appending(path: "locked.pptx")
        try Data([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1] + [UInt8](repeating: 0, count: 504)).write(to: locked)
        _ = settle(locked)
        check(viewer.state == .failed("it’s protected with a password"), "an encrypted deck is called password-protected (\(viewer.state))")
        let broken = binDir.appending(path: "broken.pptx")
        try Data("PK\u{3}\u{4} not really".utf8).write(to: broken)
        _ = settle(broken)
        check(viewer.state == .failed("it’s damaged, or isn’t a PowerPoint deck"), "a damaged deck is called damaged (\(viewer.state))")
    }

    print("duo2 hangs: the hang log (DL-139)")
    do {
        let f = FileManager.default.temporaryDirectory.appending(path: "duo-hangs-\(UUID().uuidString)/hangs.jsonl")
        let t0 = Date(timeIntervalSince1970: 1_791_000_000)
        HangLog.append(.init(at: t0, ms: 300, screen: "project a · chat, 10 items, 40 steps · right: md · 1 terminals", version: "0.2.4 (1)"), to: f)
        HangLog.append(.init(at: t0.addingTimeInterval(60), ms: 2400, screen: "all projects · terminal · 2 terminals", version: "0.2.4 (1)",
                             samples: [["Duo@0x10", "objc_msgSend (libobjc.A.dylib)"], ["Duo@0x10", "Duo@0x20"]], binary: "/x/Duo@0x100000000"), to: f)
        let back = HangLog.read(from: f)
        check(back.count == 2 && back[1].ms == 2400 && back[1].samples?.count == 2 && back[0].at == t0, "stalls are written as lines and read back whole")
        let named = HangLog.report(back, stacks: true) { frames, _ in frames.map { $0 == "Duo@0x10" ? "ChatFeed.tick() (Duo)" : $0 == "Duo@0x20" ? "main (Duo)" : $0 } }
        check(named.hasPrefix("2 stalls, 1 of 2 s or more") && named.contains("2/2  ChatFeed.tick() (Duo)") && named.contains("1/2  main (Duo)")
              && named.contains("in: ChatFeed.tick() (Duo)"), "the report counts beach balls and names where Duo was stuck, most often first")
        check(!HangLog.report(back, stacks: false).contains("ChatFeed"), "stacks only with --stacks")
        check(HangLog.report([], stacks: false) == "No stalls of 250 ms or more logged.", "an empty log says so")
        // Capped: past 512 KB only the newer half stays, in whole lines.
        let big = HangLog.Record(at: t0, ms: 999, screen: String(repeating: "x", count: 4000), version: "v")
        for _ in 0..<200 { HangLog.append(big, to: f) }
        let size = (try? FileManager.default.attributesOfItem(atPath: f.path)[.size] as? Int) ?? 0
        let after = HangLog.read(from: f)
        check(size <= HangLog.cap && size > HangLog.cap / 4 && !after.isEmpty && after.allSatisfy { $0.ms == 999 }, "the log keeps under 512 KB, newest kept (\(size) bytes, \(after.count) lines)")
        check(HangLog.file.path.hasPrefix(SupportFolder.duo.path), "it lives in Duo's own folder, so an isolated copy writes its own")
        check(ActionID.hangs.action.local && ActionID.hangs.action.family == .app, "duo2 hangs reads the log without the app")
        HangLog.clear(f)
        check(HangLog.read(from: f).isEmpty, "--clear empties it")

        // F-208: a stall is written while it goes on, so a freeze that never ends leaves stacks.
        let t1 = t0.addingTimeInterval(500.37)
        HangLog.append(.init(at: t1, ms: 2050, screen: "all projects · chat", version: "v", samples: [["Duo@0x10"]], binary: "/x", ongoing: true), to: f)
        HangLog.append(.init(at: t1, ms: 12100, screen: "all projects · chat", version: "v", samples: [["Duo@0x10"], ["Duo@0x20"]], binary: "/x", ongoing: true), to: f)
        var ongoing = HangLog.read(from: f)
        check(ongoing.count == 1 && ongoing[0].ms == 12100 && ongoing[0].ongoing == true, "a stall still going is one record, rewritten as it goes on")
        check(HangLog.report(ongoing, stacks: false).contains("12100 ms+ (still stuck when last written)"), "the report says a stall was still going")
        HangLog.append(.init(at: t1, ms: 15000, screen: "all projects · chat", version: "v"), to: f)
        HangLog.append(.init(at: t1.addingTimeInterval(30), ms: 300, screen: "s", version: "v"), to: f)
        ongoing = HangLog.read(from: f)
        check(ongoing.map(\.ms) == [15000, 300] && ongoing[0].ongoing == nil, "once it ends, the whole stall replaces it")
        HangLog.clear(f)
    }

    print("the window's root reads no session's state (F-208, ENH-46)")
    do {
        freezeGuardChecks()  // FreezeGuardChecks.swift: F-208 and F-225 scans, by declaration (C-84)
        searchScrimToolbarChecks()  // F-522
        // F-226: a chat the size of the one that froze (24 items, 86 steps) has no lazy stack at all.
        check(!ChatFeedShape.isLazy(items: 24, steps: 86) && !ChatFeedShape.isLazy(items: 48, steps: 250)
              && ChatFeedShape.isLazy(items: 49, steps: 10) && ChatFeedShape.isLazy(items: 10, steps: 251) && ChatFeedShape.isLazy(items: 100, steps: 1945),
              "the feed is a plain stack up to 48 items and 250 steps, lazy past either")
        // C-85: a long Claude turn is several rows (pieces) in the lazy feed.
        print("the lazy feed draws a long Claude turn in pieces (C-85)")
        let n = ChatFeedProof.size
        func turnLog(_ sections: Int, prompt: Bool, tag: String) -> ChatSession {
            let c = ChatSession(key: "pieces-\(tag)", mode: .chat)
            if prompt { c.log.prompt("go", time: nil, fromHook: false) }
            for k in 0..<sections {
                if k % 2 == 0 { c.log.display(message: "m-\(tag)-\(k)", delta: "text \(tag) \(k)", final: true, time: nil) }
                else { c.log.toolUse(id: "t-\(tag)-\(k)", name: "Bash", input: ["command": "echo \(k)"], time: nil) }
            }
            return c
        }
        func lastTurn(_ c: ChatSession) -> ChatTurn? { if case .claude(let t)? = c.log.items.last { t } else { nil } }
        let short = turnLog(n, prompt: true, tag: "short")
        let shortRows = ChatFeedProof.rows(short)
        if let t = lastTurn(short) {
            check(ChatFeedProof.sections(t).count == n && shortRows.count == 2 && shortRows[1].isItem && shortRows[1].id == t.id,
                  "C-85: a turn of \(n) sections is one row, drawn whole, with the turn's id")
        } else { check(false, "C-85: the short turn exists") }
        let longChat = turnLog(20, prompt: true, tag: "long")
        let longRows = ChatFeedProof.rows(longChat)
        if let t = lastTurn(longChat) {
            let all = ChatFeedProof.sections(t)
            let ps = Array(longRows.dropFirst())
            check(all.count == 20 && ps.count == (20 + n - 1) / n, "C-85: 20 sections make ceil(20/\(n)) rows (\(ps.count))")
            check(ps.indices.allSatisfy { ps[$0].id == ($0 == 0 ? t.id : "\(t.id)|\($0)") }, "C-85: the pieces' ids are the turn's, then turn|1, turn|2")
            check(ps.indices.allSatisfy { ps[$0].first == ($0 == 0) && ps[$0].last == ($0 == ps.count - 1) }, "C-85: only the first piece is first, only the last is last")
            check(ps.first?.gap == 16 && ps.dropFirst().allSatisfy { $0.gap == 0 }, "C-85: the first piece has the 16 gap above, later pieces none")
            check(ps.allSatisfy { !$0.isItem } && ps.flatMap { $0.sections } == all, "C-85: every section appears once across the pieces, in order")
        } else { check(false, "C-85: the long turn exists") }
        let bare = turnLog(20, prompt: false, tag: "bare")
        check(ChatFeedProof.rows(bare).first?.gap == 0, "C-85: a first turn with nothing above it has no gap")
        // The memo: an event rebuilds only the turn it touched.
        let memo = turnLog(20, prompt: true, tag: "memo")
        memo.log.prompt("again", time: nil, fromHook: false)
        memo.log.display(message: "m-memo-2", delta: "second turn start", final: true, time: nil)
        let b0 = ChatFeedProof.built
        _ = ChatFeedProof.rows(memo)
        let b1 = ChatFeedProof.built
        _ = ChatFeedProof.rows(memo)
        check(b1 - b0 == 2 && ChatFeedProof.built == b1, "C-85: the first pass builds both turns (\(b1 - b0)), the second rebuilds nothing")
        memo.log.toolUse(id: "t-memo-late", name: "Bash", input: ["command": "date"], time: nil)
        _ = ChatFeedProof.rows(memo)
        check(ChatFeedProof.built - b1 == 1, "C-85: changing only the last turn rebuilds exactly that turn (\(ChatFeedProof.built - b1))")
        let pane = SourceIndex().declarations(of: "ChatPane").map(\.body).joined(separator: "\n")
        check(pane.contains("LazyVStack(alignment: .leading, spacing: 0) { pieces }"), "C-85: ChatPane's lazy branch draws the pieces (found by declaration, C-84)")
    }

    print("the console's tab strip measures each title once (F-224)")
    do {
        let font = DuoTextStyle.mono.spec.nsFont
        let titles = ["✳ Fix 🚀 deploy — cora…", "風險分析 review", "∑ totals ┌─┐", "risk-imperative-and-cora 🧭", "plain"]
        let before = TextWidth.measured
        for _ in 0..<50 { for t in titles { _ = TextWidth.of(t, font: font) } }
        check(TextWidth.measured - before == titles.count, "50 passes over 5 titles measure each once (\(TextWidth.measured - before))")
        check(TextWidth.of("plain", font: font) == ("plain" as NSString).size(withAttributes: [.font: font]).width, "the width is the string's own")
    }

    print("duo2 slide … (ENH-12, DL-125)")
    do {
        let proj = FileManager.default.temporaryDirectory.appending(path: "duo-deck-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: proj.appending(path: "decks"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: proj) }
        try FileManager.default.copyItem(at: decks.appending(path: "garden.pptx"), to: proj.appending(path: "decks/Garden plan.pptx"))
        var fx = try repoFixture()
        fx.projects.append(try JSONDecoder().decode(Fixture.Project.self, from: JSONSerialization.data(withJSONObject: ["name": "garden", "topic": "Platform", "path": proj.path, "goal": "g"])))
        DeckViewer.defaultResources = repoRoot().appending(path: "Vendor/pptx-renderer")
        let m = AppModel(fixture: fx)
        m.terminalsMode = .live
        m.liveFolders["garden"] = proj
        m.altitude = .project("garden")
        func duo2(_ args: String...) -> ControlResponse {
            var out: ControlResponse?
            m.handle(ControlRequest(token: "", command: args[0], args: Array(args.dropFirst()), cwd: proj.path)) { out = $0 }
            let until = Date().addingTimeInterval(10)
            while out == nil, Date() < until { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
            return out ?? ControlResponse(ok: false, output: "timed out")
        }
        check(!duo2("slide").ok, "no deck showing: `slide` says so")
        check(duo2("slide", "shapes", "decks/Garden plan.pptx", "2").output.contains("7  Diamond 6 (shape) 250×182 at (922, 154)\n          Harvest?"),
              "`slide shapes <file> 2` lists slide 2's shapes by id, indented by group, without the app showing it")
        m.openDocument("decks/Garden plan.pptx")
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 800), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = m.deckViewer.webView
        var ready = false
        m.deckViewer.open(proj.appending(path: "decks/Garden plan.pptx"))
        m.deckViewer.whenSettled { ready = true }
        let until = Date().addingTimeInterval(30)
        while !ready, Date() < until { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        check(duo2("slide").output.hasPrefix("decks/Garden plan.pptx, slide 1 of 5 on screen.") || duo2("slide").output.contains("slide 1 of 5 on screen."), "`slide`: the deck and the slide on screen (\(duo2("slide").output.prefix(80)))")
        check(duo2("slide", "go", "3").output == "Slide 3 of 5." && m.deckViewer.slide == 3, "`slide go 3` shows slide 3")
        check(duo2("slide", "go", "next").output == "Slide 4 of 5." && duo2("slide", "go", "9").output.hasPrefix("Slide 5 of 5."), "`slide go next` counts from there; past the end stops at the last")
        check(duo2("slide", "notes", "2").output.hasSuffix("Walk through the order: prepare, plant, then decide on the harvest."), "`slide notes 2` gives the speaker notes")
        check(duo2("slide", "pick", "2/7").ok && m.deckViewer.pickedShape?.name == "Diamond 6", "`slide pick 2/7` selects the diamond for the user")
        let element = duo2("slide", "element").output
        check(element.contains("slide 2 of 5, the shape \"Diamond 6\" (id 7):") && element.contains("\nscreenshot: "), "`slide element` describes it with a screenshot")
        // The bars fit the narrowest right pane as well as the board's (Q-68: two rows of buttons there).
        for w in [DuoMetric.paneProjectRight, DuoMetric.paneMinRight] {
            let shot = FileManager.default.temporaryDirectory.appending(path: "duo-deck-bars-\(Int(w)).png")
            let need = DeckChromeCheck.layout(m, width: w, png: shot)
            check(need.width <= w + 0.5 && need.height > 0, "at \(Int(w)) pt the deck's bar and picker bar fit (\(Int(need.width))×\(Int(need.height)); \(shot.path))")
        }
        check(!duo2("slide", "pick", "2/99").ok, "a shape that isn't there is refused")
        check(!duo2("doc", "read", "decks/Garden plan.pptx").ok && duo2("doc", "read", "decks/Garden plan.pptx").output.contains("isn't text"),
              "`doc read` never returns a deck's bytes (C-26)")
        m.editor.open(proj.appending(path: "decks/Garden plan.pptx"))
        check(m.editor.url == nil, "the editor won't open a deck, whoever asks (C-26)")
    }

    print("the Word viewer (DL-162, docx-viewer-handoff)")
    do {
        let fx = repoRoot().appending(path: "docs/design/docx-viewer-handoff/fixture")
        let board = fx.appending(path: "board/Garden plan.docx"), full = fx.appending(path: "full/Garden plan.docx"), long = fx.appending(path: "long/Long plan.docx")
        let locked = fx.appending(path: "locked/Contract draft.docx"), damaged = fx.appending(path: "damaged/Broken plan.docx")
        // What the question counts: the document's own parts.
        let invFull = Docx.inventory(full), invBoard = Docx.inventory(board)
        check(invFull.changes == 12 && invFull.comments == 4 && invFull.columns == 0 && invFull.textBoxes == 0, "the full Garden plan has 12 tracked changes and 4 comments (\(invFull))")
        check(invBoard.changes == 8 && invBoard.comments == 3, "the board's Garden plan has 8 tracked changes and 3 comments (\(invBoard))")
        check(AppModel.lossNote(invFull) == "Its 12 tracked changes come over as suggestions and its 4 comments as threads. Page layout is left out.",
              "the question says what's lost, with the document's counts (\(AppModel.lossNote(invFull)))")
        check(AppModel.lossNote(.init(changes: 1, comments: 0, columns: 2, textBoxes: 1)) == "Its 1 tracked change comes over as a suggestion. Page layout, columns and text boxes are left out.",
              "only the parts it has, and the README's wording for all three")
        let lossless = (try FileManager.default.contentsOfDirectory(at: repoRoot().appending(path: "Spikes/DocxToMarkdown/docs"), includingPropertiesForKeys: nil)).filter { $0.pathExtension == "docx" }.contains { Docx.inventory($0).isLossless }
        check(lossless, "a document with no changes, comments, columns or text boxes has nothing lost (the question is skipped)")
        check(Docx.readability(board) == nil && Docx.readability(locked) == .passwordProtected && Docx.readability(damaged) == .damaged,
              "a readable document, a password-protected one and a damaged one are told apart")
        check(DocxViewer.problem(URL(fileURLWithPath: "/x/Old.doc")) == "it’s a Word 97–2004 document", "the old .doc format is a reason to fall back")

        _ = NSApplication.shared
        let proj = FileManager.default.temporaryDirectory.appending(path: "duo-docx-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: proj.appending(path: "docs"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: proj) }
        for (name, src) in [("Garden plan.docx", board), ("Garden full.docx", full), ("Long plan.docx", long), ("Contract draft.docx", locked)] {
            try FileManager.default.copyItem(at: src, to: proj.appending(path: "docs/\(name)"))
        }
        DocxViewer.defaultResources = repoRoot().appending(path: "Vendor/docx-viewer")
        var fixture = try repoFixture()
        fixture.projects.append(try JSONDecoder().decode(Fixture.Project.self, from: JSONSerialization.data(withJSONObject: ["name": "garden", "topic": "Platform", "path": proj.path, "goal": "g"])))
        let m = AppModel(fixture: fixture)
        m.terminalsMode = .live
        m.liveFolders["garden"] = proj
        m.altitude = .project("garden")
        func duo2(_ args: String...) -> ControlResponse {
            var out: ControlResponse?
            m.handle(ControlRequest(token: "", command: args[0], args: Array(args.dropFirst()), cwd: proj.path)) { out = $0 }
            let until = Date().addingTimeInterval(10)
            while out == nil, Date() < until { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
            return out ?? ControlResponse(ok: false, output: "timed out")
        }
        let viewer = m.docxViewer
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 800), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = viewer.webView
        func settle(_ file: URL, limit: TimeInterval = 40) -> Bool {
            var done = false
            viewer.open(file)
            viewer.whenSettled { done = true }
            let until = Date().addingTimeInterval(limit)
            while !done, Date() < until { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
            return done
        }
        func wait(_ s: TimeInterval) { let until = Date().addingTimeInterval(s); while Date() < until { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) } }
        func bytesAndStamp(_ u: URL) -> (Data, Date?) { ((try? Data(contentsOf: u)) ?? Data(), DocxViewer.modified(u)) }

        // Read only: draw each document and the file is the same bytes with the same modification time.
        let docs = proj.appending(path: "docs")
        let before = ["Garden plan.docx", "Garden full.docx"].map { bytesAndStamp(docs.appending(path: $0)) }
        for name in ["Garden plan.docx", "Garden full.docx"] {
            let file = docs.appending(path: name)
            guard settle(file), viewer.state == .ready else { check(false, "\(name) is drawn (\(viewer.state))"); continue }
            var drawn: [[String: Any]]?
            viewer.drawnParagraphs { drawn = $0 }
            while drawn == nil { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
            // Every paragraph the file names is on screen under the same w14:paraId.
            let unzip = Process()
            unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip"); unzip.arguments = ["-p", file.path, "word/document.xml"]
            let pipe = Pipe(); unzip.standardOutput = pipe
            try unzip.run()
            let xml = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            unzip.waitUntilExit()
            let ids = xml.matches(of: /<w:p w14:paraId="([0-9A-F]+)"/).map { String($0.1) }
            let want = Set(ids), seen = Set(drawn!.compactMap { ($0["target"] as? String)?.components(separatedBy: "#p:").last })
            check(!want.isEmpty && want.isSubset(of: seen), "\(name): all \(want.count) paragraphs are drawn with the file's own w14:paraId (missing \(want.subtracting(seen)))")
            check(viewer.people.map(\.name) == ["Avery Reviewer", "Blake Editor", "Casey Counsel"], "\(name): people in the order they first appear (\(viewer.people.map(\.name)))")
        }
        check(viewer.people.map(\.count) == [5, 9, 2] && viewer.changeCount == 12 && viewer.comments.count == 4, "the full document: Avery 5, Blake 9, Casey 2; 12 changes, 4 comments (\(viewer.people.map(\.count)))")
        check(viewer.blocked.isEmpty, "the page's policy blocked nothing the renderer needs (\(viewer.blocked))")
        let after = ["Garden plan.docx", "Garden full.docx"].map { bytesAndStamp(docs.appending(path: $0)) }
        check(before.map(\.0) == after.map(\.0) && before.map(\.1) == after.map(\.1), "drawing a document leaves its bytes and its modification time alone")
        // And nothing in the viewer's own code can write: no write API on a document URL, none in the page.
        let swiftSrc = try String(contentsOf: repoRoot().appending(path: "Sources/DuoKit/Editor/DocxViewer.swift"), encoding: .utf8)
        let pageSrc = try String(contentsOf: repoRoot().appending(path: "Vendor/docx-viewer/docx.js"), encoding: .utf8) + (try String(contentsOf: repoRoot().appending(path: "Vendor/docx-viewer/docx.html"), encoding: .utf8))
        let writes = ["forWritingAtPath", "forUpdatingAtPath", ".write(to", "atomically", "createFile", "removeItem", "trashItem", "moveItem", "copyItem", "O_WRONLY", "O_RDWR", "truncate(", "setAttributes", "FileHandle(forWriting"]
        check(writes.allSatisfy { !swiftSrc.contains($0) }, "DocxViewer.swift has no write API (\(writes.filter { swiftSrc.contains($0) }))")
        check(!pageSrc.contains("method:") && !pageSrc.contains("XMLHttpRequest") && !pageSrc.contains("sendBeacon") && pageSrc.components(separatedBy: "fetch(").count == 2, "the page's one fetch is a plain GET of the document")

        // The verbs.
        _ = settle(docs.appending(path: "Garden plan.docx"))
        m.openDocument("docs/Garden plan.docx")
        check(duo2("doc", "markup").output.contains("All Markup, comments shown, resolved comments folded, everyone’s marks"), "`doc markup` says what the viewer shows (\(duo2("doc", "markup").output.prefix(120)))")
        check(duo2("doc", "markup", "simple").ok && viewer.markup.mode == "simple", "`doc markup simple` switches the view")
        check(duo2("doc", "markup", "original", "--person", "blake").ok && viewer.markup.person == "Blake Editor", "--person picks one person by part of the name")
        check(!duo2("doc", "markup", "sideways").ok && !duo2("doc", "markup", "--person", "nobody").ok, "a mode or person that isn't there is refused")
        check(duo2("doc", "markup", "all", "--person", "everyone", "--comments", "off", "--show-resolved", "on").ok && !viewer.markup.comments && viewer.markup.resolved && viewer.markup.person == nil, "the toggles and everyone again")
        _ = duo2("doc", "markup", "all", "--comments", "on", "--show-resolved", "off")
        check(duo2("doc", "comments").output.contains("[resolved] Blake Editor") && duo2("doc", "comments").output.contains("↳"), "`doc comments` lists threads with replies and the resolved state")
        check(duo2("doc", "comments", "--resolved").output.contains("Typo here, fixed.") && !duo2("doc", "comments", "--resolved").output.contains("forty"), "`doc comments --resolved` lists only those")
        _ = settle(docs.appending(path: "Garden full.docx"))
        check(viewer.markup.mode == "all", "another document starts at All Markup")
        _ = duo2("doc", "markup", "none")
        _ = settle(docs.appending(path: "Garden plan.docx"))
        check(viewer.markup.mode == "simple" || viewer.markup.mode == "original" || viewer.markup.mode == "all", "markup is kept per document")
        check(viewer.markup(for: docs.appending(path: "Garden full.docx")).mode == "none" && viewer.markup.mode != "none", "…each its own: the full plan keeps No Markup")

        // Select Text (W5): the outline reads the file, and names paragraphs as the page does.
        for name in ["Garden plan.docx", "Garden full.docx"] {
            let file = docs.appending(path: name)
            let outline = try Docx.outline(file)
            guard settle(file), viewer.state == .ready else { check(false, "\(name) is drawn again"); continue }
            var drawn: [[String: Any]]?
            viewer.drawnParagraphs { drawn = $0 }
            while drawn == nil { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
            let seen = Set(drawn!.compactMap { ($0["target"] as? String)?.components(separatedBy: "#p:").last })
            let want = outline.compactMap(\.id)
            check(!want.isEmpty && want.count == outline.count && Set(want).isSubset(of: seen), "\(name): all \(outline.count) paragraphs of `doc outline` are drawn under the same w14:paraId (missing \(Set(want).subtracting(seen)))")
        }
        let ol = try Docx.outline(board)
        let casey = ol.first { $0.text.hasPrefix("Casey ") }
        check(casey?.text == "Casey (a third author) added text, and Blake replaced four words." && casey?.heading == "Beds and crops" && casey?.changes.count == 3
              && casey?.changes.map(\.kind) == ["insert", "delete", "insert"] && casey?.level == nil, "the outline: accepted text, the heading it's under, and its three changes (\(String(describing: casey?.changes.map(\.kind))))")
        let forty = ol.first { $0.text.contains("forty") }
        check(forty?.comments.map(\.author) == ["Avery Reviewer", "Blake Editor"] && forty?.comments.last?.parent == "0" && forty?.comments.allSatisfy { !$0.resolved } == true, "a comment and its reply end in the paragraph they cover, open")
        check(ol.first { $0.comments.contains { $0.resolved } }?.comments.first?.text == "Typo here, fixed." && ol.first?.level == 0 && ol.first?.style == "Title", "a resolved comment, and a Title is level 0")
        check(ol.contains { $0.changes.first?.kind == "move-from" && $0.text.isEmpty } && ol.last?.changes.first?.kind == "move-to", "a move is a move-from and a move-to")
        let home = NSHomeDirectory()
        let sendText = SendFormat.paragraph(casey!, path: home + "/garden/Garden plan.docx")
        check(sendText == "From ~/garden/Garden plan.docx, paragraph \(casey!.id!) under “Beds and crops”:\n"
              + "text: Casey (a third author) added text, and Blake replaced four words.\n"
              + "tracked changes: Casey Counsel inserted “(a third author)” 7 Sep; Blake Editor deleted “three” and inserted “four” 6 Sep\n"
              + "the whole document: duo2 doc outline \"~/garden/Garden plan.docx\"\n", "Send to Claude's text for a paragraph is the README's (\(sendText.debugDescription))")
        let withComments = SendFormat.paragraph(forty!, path: "/tmp/x.docx")
        check(withComments.contains("\ncomments: Avery Reviewer 1 Sep: “Is “forty” right? The spreadsheet says forty-two.” (reply Blake Editor: “Checked: forty-two. I'll fix it.”)\n") && !withComments.contains("tracked changes:"),
              "a paragraph's comments with their reply, and no line for changes it hasn't")
        check(SendFormat.paragraphSummary(casey!) == "3 tracked changes: Casey Counsel inserted, Blake Editor deleted and inserted", "the picker bar's second line (\(SendFormat.paragraphSummary(casey!)))")
        // The picker, driven as `duo2 doc pick` and `doc element` drive it.
        _ = settle(docs.appending(path: "Garden plan.docx"))
        m.openDocument("docs/Garden plan.docx")
        check(duo2("doc", "pick", casey!.id!).ok && viewer.picking && viewer.pickedParagraph?.id == casey!.id && viewer.pickedKind == "paragraph", "`doc pick <paragraph id>` selects it for the user")
        let element = duo2("doc", "element").output
        check(element.hasPrefix("From ") && element.contains("paragraph \(casey!.id!) under “Beds and crops”:") && element.contains("tracked changes: Casey Counsel inserted “(a third author)” 7 Sep"), "`doc element` describes the picked paragraph as it would be sent")
        var payload: String?? = .none
        m.pickedElementPayload { payload = .some($0) }
        while payload == nil { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        check(payload! == SendFormat.paragraph(casey!, path: m.displayPath(proj.appending(path: "docs/Garden plan.docx"))), "the payload `send element` pastes is the same text")
        check(duo2("doc", "pick", "c:0").ok && viewer.pickedKind == "comment" && viewer.pickedThread == "0" && viewer.pickedParagraph?.id == forty!.id, "a picked comment card is its thread, on the paragraph it's on")
        check(!duo2("doc", "pick", "NOSUCH").ok, "an id that isn't there is refused")
        viewer.stopPicking()
        check(!viewer.picking && viewer.picked == nil, "Cancel stops picking")
        let outlineOut = duo2("doc", "outline", docs.appending(path: "Garden full.docx").path)
        check(outlineOut.ok && outlineOut.output.contains("paragraphs, 12 tracked changes, 4 comments"), "`doc outline <file>` summarises a document from the file (\(outlineOut.output.prefix(80)))")
        check(duo2("doc", "outline", "docs/Garden plan.docx", "--json").ok, "`doc outline --json`")

        // The fallback.
        check(settle(docs.appending(path: "Contract draft.docx")) && viewer.state == .failed("it’s protected with a password") && viewer.failureExtra == "Claude can’t read it either.",
              "a password-protected document falls back, and says Claude can't read it either (\(viewer.state))")

        // Convert asks first, then makes the copy in a tab of its own beside the viewer.
        m.openDocument("docs/Garden full.docx")
        m.askConvertToMarkdown("docs/Garden full.docx")
        let q = SheetCenter.shared.current
        check(q?.title == "Convert Garden full.docx to Markdown?" && q?.paragraphs == ["Duo makes an editable copy, Garden full.md, beside it. The Word document isn’t changed."]
              && q?.note?.hasPrefix("Its 12 tracked changes come over as suggestions") == true && q?.choices.map(\.label) == ["Cancel", "Convert"], "Convert to Markdown… asks first, in the README's words")
        if let c = q?.choices.last { SheetCenter.shared.answer(c) }
        let until = Date().addingTimeInterval(20)
        while m.conversions.isEmpty, Date() < until { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        check(m.openDocuments.contains("docs/Garden full.docx") && m.openDocuments.contains("docs/Garden full.md") && m.rightTab == "docs/Garden full.md"
              && (m.openDocuments.firstIndex(of: "docs/Garden full.md") ?? 0) == (m.openDocuments.firstIndex(of: "docs/Garden full.docx") ?? -9) + 1,
              "the copy opens in a tab of its own right after the viewer's (\(m.openDocuments))")
        if let c = m.conversions.values.first { m.undoConversion(c) }
        check(!FileManager.default.fileExists(atPath: docs.appending(path: "Garden full.md").path) && m.openDocuments.contains("docs/Garden full.docx") && !m.openDocuments.contains("docs/Garden full.md"),
              "Undo Conversion takes the copy's tab and files away and leaves the viewer's tab")
        check(DuoAction.resolve(["doc", "markup"]) != nil && DuoAction.resolve(["doc", "comments"]) != nil, "the verbs are in the registry")
        check(duo2("file", "convert", "docs/Garden plan.docx", "--yes").ok, "`file convert --yes` still converts, without asking")
        if let c = m.conversions.values.first { m.undoConversion(c) }

        // Dormant when not on screen: a changed file isn't drawn again until the viewer wakes.
        let copy = docs.appending(path: "Copy.docx")
        try FileManager.default.copyItem(at: board, to: copy)
        _ = settle(copy)
        let drawsBefore = viewer.draws
        viewer.sleep()
        try Data(contentsOf: full).write(to: copy)
        wait(2.5)
        check(viewer.draws == drawsBefore, "a viewer that isn't on screen doesn't redraw when the file changes")
        viewer.wake()
        wait(1.0)
        check(viewer.draws == drawsBefore + 1, "…and redraws once, when it is shown again")

        // A long document draws once, never lays out again (F-225, F-226).
        var statsBefore: [String: Any] = [:]
        viewer.pageStats { statsBefore = $0 }
        while statsBefore.isEmpty { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        let started = Date()
        guard settle(docs.appending(path: "Long plan.docx"), limit: 60), viewer.state == .ready else { check(false, "the 73-section document is drawn (\(viewer.state))"); return }
        let first = Date().timeIntervalSince(started)
        wait(1.5)   // the page counts layout changes from half a second after it draws; let any late one (a font) land first
        var stats1: [String: Any] = [:]
        viewer.pageStats { stats1 = $0 }
        while stats1.isEmpty { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        let frames0 = viewer.frameChanges
        wait(10)
        var stats2: [String: Any] = [:]
        viewer.pageStats { stats2 = $0 }
        while stats2.isEmpty { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        print("  the 73-section document: drawn in \(viewer.drawMillis) ms (page said ready; \(Int(first * 1000)) ms with the check's loop), \(stats2["height"] ?? 0) px tall; after 10 s: \(stats2)")
        check(stats2["opens"] as? Int == (statsBefore["opens"] as? Int ?? -9) + 1 && stats2["mutations"] as? Int == stats1["mutations"] as? Int && stats2["sheetResizes"] as? Int == stats1["sheetResizes"] as? Int && stats2["height"] as? Int == stats1["height"] as? Int && viewer.frameChanges == frames0 && viewer.draws >= 1,
              "a 73-section document draws once: one draw, then no DOM change, no resize of the sheet and no change of the web view's frame in 10 s")
        check(viewer.drawMillis < 15_000, "…in \(viewer.drawMillis) ms")
        try? FileManager.default.removeItem(at: copy)
    }

    try docxLookChecks()
    try deckChecks()
    try deckP3aChecks()
    try deckP3bChecks()
    try deckHiddenChecks()

    print("a Word document as Markdown (ENH-14, DL-123)")
    let wordDocs = repoRoot().appending(path: "Spikes/DocxToMarkdown/docs")
    let golden = repoRoot().appending(path: "Spikes/DocxToMarkdown/out/duo")
    func md(_ name: String, _ tweak: (inout Docx.Options) -> Void = { _ in }) throws -> Docx.Result {
        var o = Docx.Options(imagesFolder: "\(name)-images")
        tweak(&o)
        return try Docx.convert(wordDocs.appending(path: "\(name).docx"), options: o)
    }
    let names = ["01-clean", "02-fake-headings", "03-fake-lists", "04-layout-table", "05-tracked-changes", "06-comments", "07-images", "08-footnotes-fields", "09-mixed"]
    var outputs: [String: String] = [:]
    for n in names { outputs[n] = try md(n).markdown }
    let drift = names.filter { outputs[$0] != (try? String(contentsOf: golden.appending(path: "\($0).md"), encoding: .utf8)) }
    check(drift.isEmpty, "all nine test documents convert exactly as their golden copies in Spikes/DocxToMarkdown/out/duo (drifted: \(drift))")
    check(names.allSatisfy { (try? md($0).markdown) == outputs[$0] }, "the same document always converts to the same Markdown")
    let html = names.filter { outputs[$0]!.range(of: #"<[A-Za-z/!]"#, options: .regularExpression) != nil }
    check(html.isEmpty, "no raw HTML in any of them (Google Docs drops it; F-114) (\(html))")
    let handbook = outputs["02-fake-headings"]!.split(separator: "\n").filter { $0.hasPrefix("#") }
    check(handbook == ["# Volunteer Handbook", "## Getting started", "### Your first shift", "### What to bring", "## Safety", "### Tools"],
          "headings set only by font size and bold become #, ## and ###, biggest first, never skipping a level (\(handbook))")
    check(outputs["02-fake-headings"]!.contains("\n**Never use the mower without a lead present, even if you have used one before.**\n")
          && outputs["02-fake-headings"]!.contains("\n*“Every hour helps.”*"),
          "a bold sentence ending in a full stop and a large italic pull quote stay text")
    check(outputs["01-clean"]!.hasPrefix("# Quarterly Garden Report\n") && outputs["01-clean"]!.contains("\n## Summary\n")
          && outputs["01-clean"]!.contains("- Squash\n  - Runner beans\n") && outputs["01-clean"]!.contains("| Crop | Kilos | Beds |\n| --- | --- | --- |"),
          "a Title is the one #, headings shift under it, List Bullet 2 nests by indent, a table is GFM")
    let lists = outputs["03-fake-lists"]!
    check(lists.contains("- Tent\n- Sleeping bag\n- Torch\n- Spare socks\n- Map") && lists.contains("1. Car park\n2. Ridge path\n3. Summit\n4. Back down")
          && lists.contains("\n1.1 Planning\n") && lists.contains("\n2026 was the first year"),
          "typed bullets and numbers become lists; 1.1 and a year starting a sentence stay text")
    check(outputs["04-layout-table"]!.contains("\nWhen: Saturday\n\nWhere: Example Park\n") && outputs["04-layout-table"]!.contains("| Merged header |  | Other |"),
          "a one-row layout table is unwrapped; a merged cell is split")
    let accepted = try md("05-tracked-changes") { $0.trackedChanges = .accept }.markdown
    check(accepted.contains("agreed to paint the shed and repair the fence.") && !accepted.contains("removed"),
          "tracked changes can still be accepted, as DL-123 did")
    check(try md("05-tracked-changes") { $0.trackedChanges = .reject }.markdown.contains("repair the fence before winter."), "or rejected, when asked (Q-62)")
    check(outputs["05-tracked-changes"]!.contains("{++") && outputs["05-tracked-changes"]!.contains("{--") && outputs["05-tracked-changes"]!.contains("{>>@"),
          "by default tracked changes are kept as signed suggestions (DL-236 12A)")
    check(try md("06-comments") { $0.comments = .endnotes }.markdown.hasSuffix("[^c1]: Comment. Reviewer A: Is fifty enough?\n\n[^c2]: Comment. Reviewer B: Check the tool library first.\n"),
          "comments can still become endnotes, as DL-123 did")
    check(outputs["06-comments"]!.contains("{>>@reviewer-a ") && outputs["06-comments"]!.contains("#c1: Is fifty enough?<<}") && !outputs["06-comments"]!.contains("[^c1]"),
          "by default comments are kept as signed threads after the text they cover (DL-236 12A)")
    // The Word review fixtures (DL-233): everything the review holds comes over, in DL-236's form.
    let fixtures = repoRoot().appending(path: "docs/design/docx-viewer-handoff/fixture/markup")
    func review(_ name: String) throws -> String {
        try Docx.convert(fixtures.appending(path: name), options: Docx.Options(imagesFolder: "x")).markdown
    }
    let word = try review("Word markup.docx")
    let sigRE = #"\{>>@[a-z0-9-]+ \d{4}-\d\d-\d\d #[cs]\d+(\.\d+)?( closed|:[^<]*)?<<\}"#
    check(word.contains("Dana inserted {++these words++}{>>@dana-writer 2026-09-05 #s1: <<} and Morgan deleted {=={--some old words--}{>>@morgan-editor 2026-09-06 #s2: <<}==}"),
          "an insertion and a deletion are marks signed with the author (lower case, spaces to -) and date")
    check(word.contains("replaced {~~three~>four~~}{>>@morgan-editor 2026-09-06 #s5: <<} words"), "a deletion beside an insertion by one author is a substitution")
    check(word.contains("{==forty==}{>>@dana-writer 2026-09-01 #c2: Is “forty” right? The spreadsheet says forty-two.<<}{>>@morgan-editor 2026-09-02 #c2.1: Checked: forty-two. I'll fix it.<<}{>>@riley-reviewer 2026-09-03 #c2.2: Thanks both.<<}"),
          "a comment is a highlight with its thread after it, replies #c2.1 and #c2.2")
    check(word.contains("#c1.2 closed<<}") && !word.contains("#c2.3 closed") && word.components(separatedBy: " closed<<}").count == 2, "a resolved thread ends with a closing line (Q-262), an open one doesn't")
    check(word.contains("{==This paragraph is commented along with the next one.==}\n\n{==It carries the end of the comment.==}{>>@riley-reviewer 2026-09-05 #c5:"),
          "a comment over two paragraphs is one highlight per paragraph, its thread after the last")
    check(word.contains("{++This whole paragraph was inserted by Dana.++}{>>@dana-writer 2026-09-09 #s6: <<}\n\n{--This whole paragraph was deleted by Morgan.--}{>>@morgan-editor 2026-09-09 #s7: <<}"),
          "a whole inserted or deleted paragraph is one mark")
    check(word.contains("A point comment sits here{>>@riley-reviewer 2026-09-07 #c6:") && !word.contains("{====}"), "a comment on no text has no highlight")
    check(word.contains("| {++North++}{>>") && !word.contains("[^c"), "marks sit in table cells; no endnotes")
    let marks = word.components(separatedBy: "\n").filter { $0.contains("{>>") }
    check(marks.allSatisfy { l in l.components(separatedBy: "{>>").count == (try! NSRegularExpression(pattern: sigRE)).numberOfMatches(in: l, range: NSRange(l.startIndex..., in: l)) + 1 }, "every comment is signed @name date #id")
    // The shared parser (Review) reads the converter's output: threads, replies, closing lines, suggestions.
    let parsedWord = Review.parse(word)
    check(parsedWord.threads.count == 6 && parsedWord.threads.allSatisfy { !$0.id.hasPrefix("u") } && parsedWord.thread("c2")?.replies.count == 2 && parsedWord.thread("c1")?.closed == true && parsedWord.thread("c2")?.closed == false,
          "Review reads the converted threads: replies, and the closed one (\(parsedWord.threads.map(\.id)))")
    check(parsedWord.thread("c5")?.pieces.count == 2 && parsedWord.thread("c5")?.anchor == "This paragraph is commented along with the next one.\n\nIt carries the end of the comment.",
          "a comment over two paragraphs is one thread with a highlight in each, not an unsigned thread for the first (Q-283)")
    check(parsedWord.suggestion("s1")?.kind == .insertion && parsedWord.suggestion("s5")?.kind == .substitution && parsedWord.suggestion("s5")?.old == "three" && parsedWord.suggestion("s5")?.author == "morgan-editor",
          "…and the suggestions, with author and substitution sides")
    // A suggestion inside a commented range: Review's scanner is flat, so the highlight swallows it.
    check(parsedWord.suggestion("s2")?.kind == .deletion && parsedWord.suggestion("s2")?.old == "some old words" && parsedWord.thread("c3")?.anchor?.contains("{--") == false && parsedWord.thread("c3")?.pieces.count == 1,
          "a deletion inside a {==…==} highlight is a suggestion of its own, and the highlight stays its thread's anchor (Q-283)")
    let google = try review("Google suggestions.docx")
    check(google.contains("{++late ++}{>>@dana-writer 2026-09-05 #s1: <<}April") && google.contains("{~~can~>should~~}{>>@morgan-editor 2026-09-06 #s3: <<}") && google.contains("#c2.2 closed<<}"),
          "Google's suggestions and comments come over the same way")
    let markupSummary = try Docx.convert(fixtures.appending(path: "Word markup.docx"), options: Docx.Options(imagesFolder: "x")).report.summary(Docx.Options(imagesFolder: "x"))
    check(markupSummary.done == ["14 tracked changes kept as suggestions", "8 comments kept as comment threads"], "the summary says changes and comments are kept (\(markupSummary.done))")
    check(Docx.signature("Claude", "2026-10-28T09:00:00Z") == "@claude 2026-10-28" && Docx.signature("Claude Code", nil) == "@claude" && Docx.signature("Dana  Writer", "x") == "@dana-writer",
          "a Word author called Claude is @claude (Q-266); other names are lower case with - for spaces")
    let pics = try md("07-images")
    check(pics.images.map(\.name) == ["image-1.png", "image-2.png"] && pics.markdown.contains("![Green rectangle standing for bed one](07-images-images/image-1.png)"),
          "pictures are saved as image-1.png… with their alt text and relative links")
    check(outputs["08-footnotes-fields"]!.contains("air[^1] and water") && outputs["08-footnotes-fields"]!.contains("[compost guide](https://example.com/compost)")
          && outputs["08-footnotes-fields"]!.contains("First line\n\nAfter two soft breaks"),
          "footnotes, a HYPERLINK field, and soft breaks used as spacing")
    check(outputs["09-mixed"]!.contains("## Membership\n") && outputs["09-mixed"]!.contains("### Fees\n") && outputs["09-mixed"]!.contains("H₂O"),
          "an outline-level paragraph and a style based on Heading 2 are headings; subscript digits are Unicode")
    let summary = try md("02-fake-headings").report.summary(Docx.Options(imagesFolder: "x"))
    check(summary.done == ["6 headings inferred from font size and bold text"] && summary.gaps.isEmpty, "the summary says what was inferred (\(summary))")
    func failure(_ url: URL) -> Docx.Failure? {
        do { _ = try Docx.convert(url, options: Docx.Options(imagesFolder: "x")); return nil } catch { return error as? Docx.Failure }
    }
    let bad = binDir.appending(path: "bad.docx"), old = binDir.appending(path: "old.docx"), locked = binDir.appending(path: "locked.docx")
    try Data("not a zip at all".utf8).write(to: bad)
    let ole = Data([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1]) + Data(count: 504)
    try ole.write(to: old)
    try (ole + Data("EncryptedPackage".utf16.flatMap { [UInt8($0 & 0xFF), UInt8($0 >> 8)] })).write(to: locked)
    check(failure(bad) == .damaged && failure(old) == .oldFormat && failure(locked) == .passwordProtected,
          "a damaged file, an old .doc and a password-protected one are told apart")
    check(failure(decks.appending(path: "basics.pptx")) == .notWord, "a zip that isn't a Word document is refused")
    check(failure(wordDocs.appending(path: "10-scan.docx")) == .noText(images: 2), "pictures with no text are refused as a likely scan")
    check((try? md("10-scan") { $0.allowEmpty = true })?.images.count == 2, "unless converted anyway")

    // The app's side: the copy beside the .docx, its tab and notice, a taken name, and Undo.
    do {
        let proj = FileManager.default.temporaryDirectory.appending(path: "duo-docx-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: proj, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: proj) }
        for n in ["Report", "Plot"] { try FileManager.default.copyItem(at: wordDocs.appending(path: n == "Report" ? "01-clean.docx" : "07-images.docx"), to: proj.appending(path: "\(n).docx")) }
        var fx = try repoFixture()
        fx.projects.append(try JSONDecoder().decode(Fixture.Project.self, from: JSONSerialization.data(withJSONObject: ["name": "garden", "topic": "Platform", "path": proj.path, "goal": "g"])))
        let m = AppModel(fixture: fx)
        m.terminalsMode = .live
        m.liveFolders["garden"] = proj
        m.altitude = .project("garden")
        var undos: [(String, @MainActor (AppModel) -> Void)] = []
        m.undoRecorder = { name, u in undos.append((name, u)) }
        func convert(_ tab: String, as name: String? = nil, replace: Bool = false) -> Result<DocxConversion, Error>? {
            var out: Result<DocxConversion, Error>?
            let docx = proj.appending(path: tab)
            let target = proj.appending(path: name ?? ((tab as NSString).deletingPathExtension + ".md"))
            m.startConversion(tab, docx: docx, md: target, replace: replace, allowEmpty: false, show: true) { out = $0 }
            let until = Date().addingTimeInterval(20)
            while out == nil, Date() < until { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
            return out
        }
        m.openDocument("Plot.docx")
        guard case .success(let c)? = convert("Plot.docx") else { check(false, "Plot.docx converted"); throw CancellationError() }
        check(FileManager.default.fileExists(atPath: proj.appending(path: "Plot.md").path) && FileManager.default.fileExists(atPath: proj.appending(path: "Plot-images/image-1.png").path),
              "the copy goes beside the .docx as Plot.md, its pictures in Plot-images")
        check(m.openDocuments == ["Plot.md"] && m.rightTab == "Plot.md" && m.conversions["Plot.md"] != nil,
              "the copy takes the .docx's tab, with its notice (D)")
        check(c.done.contains("2 images in Plot-images"), "the notice lists what was done (\(c.done))")
        check(AppModel.freeMarkdownName(proj.appending(path: "Plot.md")).lastPathComponent == "Plot 2.md", "a taken name suggests Plot 2.md (B)")
        guard case .success(let c2)? = convert("Plot.docx", as: "Plot 2.md") else { check(false, "converted as Plot 2.md"); throw CancellationError() }
        check(try c2.images?.lastPathComponent == "Plot 2-images" && (String(contentsOf: c2.markdown, encoding: .utf8)).contains("](Plot%202-images/image-1.png)"),
              "a copy under another name has its own images folder, linked with the space escaped")
        check(undos.map(\.0) == ["Convert to Markdown", "Convert to Markdown"], "each conversion is one undo step")
        undos.removeLast().1(m)
        check(!FileManager.default.fileExists(atPath: c2.markdown.path) && !FileManager.default.fileExists(atPath: c2.images!.path),
              "Undo puts the copy and its images in the Trash")
        try Data("# Mine now\n".utf8).write(to: c.markdown)
        m.undoRecorder = { _, _ in }
        let infos = SheetCenter.shared.queue.count
        undos.removeLast().1(m)
        check(FileManager.default.fileExists(atPath: c.markdown.path), "a copy edited since is left (Duo says why)")
        while SheetCenter.shared.queue.count > infos { SheetCenter.shared.cancelCurrent() }
        guard case .success? = convert("Plot.docx", replace: true) else { check(false, "replaced"); throw CancellationError() }
        check(try String(contentsOf: c.markdown, encoding: .utf8).hasPrefix("# Plot Map"), "Replace writes over the name, the old copy in the Trash")
        check(m.conversionFailures.isEmpty, "no failure recorded")
        try FileManager.default.copyItem(at: wordDocs.appending(path: "10-scan.docx"), to: proj.appending(path: "Scan.docx"))
        guard case .failure? = convert("Scan.docx") else { check(false, "a scan is refused"); throw CancellationError() }
        check(m.conversionFailures["Scan.docx"] == .noText(images: 2) && !FileManager.default.fileExists(atPath: proj.appending(path: "Scan.md").path),
              "a refused one records why for the bar (F) and writes nothing")
    } catch is CancellationError {}

    print("files in and out of the project (C-20, DL-105, DL-106, DL-107)")
    let treeDir = FileManager.default.temporaryDirectory.appending(path: "duo-tree-\(UUID().uuidString)")
    let tfm = FileManager.default
    for d in ["docs/deep", ".git", ".claude/worktrees/x", ".claude/skills", "node_modules/pkg", ".duo"] { try tfm.createDirectory(at: treeDir.appending(path: d), withIntermediateDirectories: true) }
    for f in ["PROJECT.md", "docs/a.md", "docs/deep/b.md", ".env", ".gitignore", ".DS_Store", ".claude/settings.json"] { try Data("x".utf8).write(to: treeDir.appending(path: f)) }
    check(AppModel.contained("docs/a.md", in: treeDir) != nil && AppModel.contained("../outside.md", in: treeDir) == nil
          && AppModel.contained("docs/../../x", in: treeDir) == nil && AppModel.contained("/etc/hosts", in: treeDir) == nil,
          "a tree path can't leave the project (C-20)")
    let closed = LiveSnapshot.treeFiles(treeDir)
    check(closed == ["PROJECT.md", "docs/"], "the tree lists the top level only, folders closed, no dotfiles")
    check(LiveSnapshot.treeFiles(treeDir, expanded: ["docs"]) == ["PROJECT.md", "docs/", "docs/a.md", "docs/deep/"], "an open folder lists what's inside it, one level")
    let hidden = LiveSnapshot.treeFiles(treeDir, showHidden: true, expanded: [".claude"])
    check(hidden.contains(".env") && hidden.contains(".gitignore") && hidden.contains(".claude/") && hidden.contains(".claude/skills/")
          && !hidden.contains(".git/") && !hidden.contains(".DS_Store") && !hidden.contains(".duo/") && !hidden.contains(".claude/worktrees/") && !hidden.contains("node_modules/"),
          "Show Hidden Files adds dotfiles; .git, .DS_Store, .duo, worktrees and node_modules never show (DL-105)")
    check(LiveSnapshot.topLevelFiles(treeDir).contains("docs/deep/b.md"), "duo2 files still lists three levels, whatever the tree has open")
    let outsideFile = FileManager.default.temporaryDirectory.appending(path: "duo-outside-\(UUID().uuidString).md")
    try Data("# outside".utf8).write(to: outsideFile)
    var tabsFixture = f
    tabsFixture.projects.append(decoded(["name": "treeproj", "topic": "Platform", "path": treeDir.path, "goal": "g"]))
    let tabsModel = AppModel(fixture: tabsFixture)
    tabsModel.terminalsMode = .live
    tabsModel.liveFolders["treeproj"] = treeDir
    tabsModel.open(project: "treeproj")
    let outTab = tabsModel.openFile(at: outsideFile)
    check(outTab == AppModel.outsideFilePrefix + outsideFile.standardizedFileURL.path && tabsModel.liveFile(outTab ?? "") != nil
          && tabsModel.openFile(at: treeDir.appending(path: "docs/a.md")) == "docs/a.md" && tabsModel.openFile(at: treeDir.appending(path: "docs")) == nil,
          "Open File…: outside files as file: tabs, the project's own as themselves, folders refused (DL-106)")
    check(tabsModel.expandedFolders["treeproj"]?.contains("docs") == true, "opening a document opens its folders in the tree")
    tabsModel.rightTab = outTab
    tabsModel.open(project: "checkout-redesign")
    tabsModel.zoomOut()
    tabsModel.open(project: "treeproj")
    check(tabsModel.rightTab == outTab && tabsModel.openDocuments.contains(outTab ?? ""), "coming back to a project shows the tab it was on, an outside file too (DL-107)")
    // Going up from the project's folder (DL-106, Q-162): read-only, and back.
    check(tabsModel.browsingFolder == nil && tabsModel.browseUp() && tabsModel.browsingFolder?.standardizedFileURL.path == treeDir.standardizedFileURL.deletingLastPathComponent().path,
          "the tree goes up one folder from the project's")
    let upDir = FileManager.default.temporaryDirectory.appending(path: "duo-up-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: upDir.appending(path: "inner"), withIntermediateDirectories: true)
    try Data("x".utf8).write(to: upDir.appending(path: "inner/x.md"))
    check(tabsModel.browse(to: upDir) && tabsModel.browseListing() == ["inner/"], "a browsed folder lists its entries, folders closed")
    tabsModel.toggleBrowseFolder("inner")
    check(tabsModel.browseListing() == ["inner/", "inner/x.md"], "a folder opened above the root lists what's in it")
    tabsModel.browseBack()
    check(tabsModel.browsingFolder == nil && tabsModel.browse(to: treeDir) && tabsModel.browsingFolder == nil && tabsModel.browse(to: outsideFile.deletingLastPathComponent()) && tabsModel.browsingFolder != nil && !tabsModel.browse(to: outsideFile),
          "back returns to the project's folder; browse(to:) takes folders only, the project's own meaning back")
    tabsModel.browseBack()
    tabsModel.open(project: "checkout-redesign", session: "Teardown research")
    let wasConsole = tabsModel.consoleTab
    tabsModel.open(project: "treeproj")
    tabsModel.open(project: "checkout-redesign")
    check(wasConsole != nil && tabsModel.consoleTab == wasConsole, "coming back shows the console tab it was on, not the most urgent (DL-107)")
    let tabsSaved = tabsModel.currentRestoreState()
    check(tabsSaved.projects.first { $0.folder == treeDir.path }?.rightTab == outTab, "the restore file keeps each project's tabs, not only the one on screen")
    // DL-156: a tab restored at launch is parked: listed and kept, not resumed until shown.
    if var idle = tabsFixture.sessions.first(where: { $0.state == .idle && $0.project != tabsFixture.home?.name }) {
        // Live sessions have ids (restore keeps them by id): give this one an id.
        if let i = tabsModel.fixture.sessions.firstIndex(where: { $0.tabKey == idle.tabKey }) {
            tabsModel.fixture.sessions[i].sessionId = "5e55f00d-0000-4000-8000-0000000000aa"; idle = tabsModel.fixture.sessions[i]
        }
        let key = idle.tabKey
        tabsModel.parkedTabs.insert(key)
        check(tabsModel.tabSessions(inProject: idle.project).contains { $0.tabKey == key } && tabsModel.terminals.existing(key) == nil,
              "a parked tab is listed with no process running")
        tabsModel.liveFolders[idle.project] = tabsModel.liveFolders[idle.project] ?? treeDir
        let saved = tabsModel.currentRestoreState().projects.flatMap(\.sessions)
        check(idle.sessionId.map(saved.contains) == true || idle.project == tabsFixture.home?.name, "and the restore file keeps it, still parked, for the next launch")
        tabsModel.closeSession(key)
        check(!tabsModel.parkedTabs.contains(key) && !tabsModel.tabSessions(inProject: idle.project).contains { $0.tabKey == key && $0.state == .idle },
              "closing a parked tab forgets it")
    } else { check(false, "the fixture has an idle session with an id to park") }
    try? tfm.removeItem(at: treeDir)
    try? tfm.removeItem(at: outsideFile)

    print("drag and drop of files (DL-117)")
    do {
        // Paths into a terminal: Terminal.app's form.
        check(FileDrop.terminalText([URL(fileURLWithPath: "/tmp/a b.md")]) == "/tmp/a\\ b.md ", "a space is backslashed, with a trailing space")
        check(FileDrop.shellEscaped("/x/it's \"q\" (1) & $HOME;`x`*?[]!#{}|<>=~^") == "/x/it\\'s\\ \\\"q\\\"\\ \\(1\\)\\ \\&\\ \\$HOME\\;\\`x\\`\\*\\?\\[\\]\\!\\#\\{\\}\\|\\<\\>\\=\\~\\^",
              "quotes, brackets and every shell character are backslashed")
        check(FileDrop.shellEscaped("/Users/me/Café 日本 🙂/notes-v1.2_final+x@y:z%,.md") == "/Users/me/Café\\ 日本\\ 🙂/notes-v1.2_final+x@y:z%,.md", "letters beyond ASCII stay as they are; plain punctuation isn't escaped")
        check(FileDrop.terminalText([URL(fileURLWithPath: "/a/one.md"), URL(fileURLWithPath: "/a/two words"), URL(fileURLWithPath: "/a/dir/")]) == "/a/one.md /a/two\\ words /a/dir ",
              "several items: separated by spaces, one trailing space")
        let nl = FileDrop.terminalText([URL(fileURLWithPath: "/a/line\nbreak\r.md"), URL(fileURLWithPath: "/a/tab\there")])
        check(nl == "$'/a/line\\nbreak\\r.md' $'/a/tab\\there' " && !nl.contains("\n") && !nl.contains("\r"), "a control character in a name is written $'…', so nothing typed is a Return")
        check(!FileDrop.terminalText([URL(fileURLWithPath: "/a/x\ny")]).unicodeScalars.contains { $0.value < 0x20 }, "no control character is ever typed")

        // Moves into a folder: scratch folders, a scratch Trash.
        let root = FileManager.default.temporaryDirectory.appending(path: "duo-drop-\(UUID().uuidString)")
        let proj = root.appending(path: "proj"), finder = root.appending(path: "finder"), bin = root.appending(path: "trash")
        let fm = FileManager.default
        for d in ["proj/docs/sub", "proj/notes", "finder/folder/inner", "trash"] { try fm.createDirectory(at: root.appending(path: d), withIntermediateDirectories: true) }
        for (f, t) in [("finder/a.md", "dropped a"), ("finder/folder/inner/x.md", "x"), ("proj/docs/a.md", "the one there"), ("proj/notes/n.md", "n"), ("finder/b c.md", "b")] {
            try Data(t.utf8).write(to: root.appending(path: f))
        }
        let saved = FileDrop.trash
        FileDrop.trash = { u in let to = bin.appending(path: UUID().uuidString + "-" + u.lastPathComponent); try fm.moveItem(at: u, to: to); return to }
        defer { FileDrop.trash = saved }
        func text(_ u: URL) -> String? { try? String(contentsOf: u, encoding: .utf8) }

        let docs = proj.appending(path: "docs")
        let p1 = FileDrop.plan([finder.appending(path: "b c.md"), finder.appending(path: "folder")], into: docs)
        check(p1.refused.isEmpty && p1.plans.count == 2 && p1.plans.allSatisfy { $0.mode == .move && !$0.clashes }, "Finder items on the same volume plan as moves")
        let d1 = try p1.plans.map { try FileDrop.perform($0, clash: nil) }
        check(fm.fileExists(atPath: docs.appending(path: "b c.md").path) && fm.fileExists(atPath: docs.appending(path: "folder/inner/x.md").path)
              && !fm.fileExists(atPath: finder.appending(path: "b c.md").path) && !fm.fileExists(atPath: finder.appending(path: "folder").path), "a drop moves files and folders on disk")
        check(FileDrop.undo(d1).isEmpty && fm.fileExists(atPath: finder.appending(path: "b c.md").path) && fm.fileExists(atPath: finder.appending(path: "folder/inner/x.md").path)
              && !fm.fileExists(atPath: docs.appending(path: "b c.md").path), "undo puts them back where they were")

        // A taken name.
        let clash = FileDrop.plan([finder.appending(path: "a.md")], into: docs).plans
        check(clash.count == 1 && clash[0].clashes, "a taken name is a clash")
        check((try? FileDrop.perform(clash[0], clash: nil)) == nil && text(docs.appending(path: "a.md")) == "the one there" && fm.fileExists(atPath: finder.appending(path: "a.md").path),
              "a clash without an answer moves nothing and never overwrites")
        let kept = try FileDrop.perform(clash[0], clash: .keepBoth)
        check(kept.dest.lastPathComponent == "a 2.md" && text(docs.appending(path: "a.md")) == "the one there" && text(kept.dest) == "dropped a", "Keep Both names the dropped one “a 2.md”, like Finder")
        FileDrop.undo([kept])
        let rep = try FileDrop.perform(clash[0], clash: .replace)
        check(text(docs.appending(path: "a.md")) == "dropped a" && rep.replaced.map { text($0) == "the one there" } == true, "Replace puts the one there in the Trash, not away for good")
        check(FileDrop.undo([rep]).isEmpty && text(docs.appending(path: "a.md")) == "the one there" && text(finder.appending(path: "a.md")) == "dropped a",
              "undoing a Replace brings both back")

        // Into itself.
        check(FileDrop.refusal(docs, into: docs) != nil && FileDrop.refusal(docs, into: docs.appending(path: "sub")) != nil && FileDrop.refusal(docs, into: proj.appending(path: "notes")) == nil,
              "a folder can't go into itself or its own children")
        let selfPlan = FileDrop.plan([docs, proj.appending(path: "notes")], into: docs.appending(path: "sub"))
        check(selfPlan.refused.count == 1 && selfPlan.plans.map(\.source.lastPathComponent) == ["notes"], "the rest of a drop still goes when one item would go into itself")
        check(FileDrop.plan([docs.appending(path: "a.md")], into: docs).plans.isEmpty, "an item dropped on its own folder stays put")
        try fm.createDirectory(at: docs.appending(path: "sub/docs"), withIntermediateDirectories: true)
        check(FileDrop.plan([docs.appending(path: "sub/docs")], into: proj).refused.count == 1, "nothing replaces the folder that holds it")

        // Across volumes: a scratch disk image (the boot disk's volumes all report as one, as Finder sees them).
        func hdiutil(_ args: [String]) -> Bool {
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil"); p.arguments = args
            p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return false }
            p.waitUntilExit(); return p.terminationStatus == 0
        }
        let mnt = root.appending(path: "mnt"), img = root.appending(path: "vol.dmg")
        if hdiutil(["create", "-size", "2m", "-fs", "HFS+", "-volname", "DuoDrop", "-layout", "NONE", img.path]),
           hdiutil(["attach", img.path, "-nobrowse", "-noverify", "-mountpoint", mnt.path]) {
            let far = mnt.appending(path: "far.md")
            try Data("far".utf8).write(to: far)
            check(FileDrop.sameVolume(finder, docs) && !FileDrop.sameVolume(far, docs), "volumes are told apart")
            let cross = FileDrop.plan([far], into: docs).plans
            check(cross.first?.mode == .copy && FileDrop.plan([docs.appending(path: "a.md")], into: mnt).plans.first?.mode == .copy, "from another volume a drop copies, either way (Q-51)")
            if let c = cross.first {
                let done = try FileDrop.perform(c, clash: nil)
                check(text(done.dest) == "far" && text(far) == "far", "the copy lands and the original stays")
                check(FileDrop.undo([done]).isEmpty && !fm.fileExists(atPath: done.dest.path) && fm.fileExists(atPath: far.path), "undoing a copy puts the copy in the Trash")
            }
            _ = hdiutil(["detach", mnt.path, "-force"])
        } else {
            check(false, "a scratch disk image for the cross-volume checks")
        }

        // The model: a drop on a folder of the tree; open tabs follow an item moved inside the project.
        var dropFixture = f
        dropFixture.projects.append(decoded(["name": "dropproj", "topic": "Platform", "path": proj.path, "goal": "g"]))
        let m = AppModel(fixture: dropFixture)
        m.terminalsMode = .live
        m.liveFolders["dropproj"] = proj
        m.open(project: "dropproj")
        m.openDocument("notes/n.md")
        check(m.dropFolder("notes/n.md")?.lastPathComponent == "notes" && m.dropFolder(nil)?.path == proj.path, "a file row drops into its folder; the empty area into the root")
        check(m.dropFiles([proj.appending(path: "notes/n.md")], onto: "docs") && fm.fileExists(atPath: docs.appending(path: "n.md").path), "dragging within the tree moves to the folder")
        check(m.openDocuments.contains("docs/n.md") && !m.openDocuments.contains("notes/n.md"), "an open tab follows the moved file")
        check(!m.dropFiles([docs], onto: "docs/sub") && fm.fileExists(atPath: docs.path), "the model refuses a folder into itself")
        try? fm.removeItem(at: root)
    }

    print("New Session in Task, end to end with a stand-in claude (DL-112; no model, no turn)")
    do {
        // Everything in a scratch folder: Duo's support folder (whose state names the stand-in as
        // Settings' chosen claude), Claude's config folder (its beacon) and the project.
        let root = URL(fileURLWithPath: "/tmp/duo-draft-\(UUID().uuidString.prefix(8))")
        let support = root.appending(path: "s"), config = root.appending(path: "c"), proj = root.appending(path: "p")
        let log = root.appending(path: "claude.log"), fake = root.appending(path: "claude")
        for d in [support, config, proj.appending(path: "tasks")] { try tfm.createDirectory(at: d, withIntermediateDirectories: true) }
        try Data("# p\n".utf8).write(to: proj.appending(path: "PROJECT.md"))
        try Data(TaskNotes.newNote(title: "Exec review prep", links: []).utf8).write(to: proj.appending(path: "tasks/exec-review-prep.md"))
        // The stand-in: logs its arguments and every byte it is sent, writes an idle beacon, and
        // shows what it's typed. It never answers anything.
        let script = """
        #!/usr/bin/python3
        import os, sys, json, tty
        log = open("\(log.path)", "a")
        a = sys.argv[1:]
        log.write("ARGS " + json.dumps(a) + "\\n"); log.flush()
        d = os.path.join(os.environ["CLAUDE_CONFIG_DIR"], "sessions"); os.makedirs(d, exist_ok=True)
        json.dump({"pid": os.getpid(), "sessionId": a[a.index("--session-id") + 1], "cwd": os.getcwd(), "status": "idle"}, open(os.path.join(d, "%d.json" % os.getpid()), "w"))
        tty.setraw(0)
        os.write(1, b"> ")
        while True:
            b = os.read(0, 4096)
            if not b: break
            log.write("IN " + b.hex() + "\\n"); log.flush()
            os.write(1, b.replace(b"\\x1b[200~", b"").replace(b"\\x1b[201~", b""))
        """
        try Data(script.utf8).write(to: fake)
        try tfm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)
        let saved = ["DUO_SUPPORT_DIR", "CLAUDE_CONFIG_DIR", "DUO_MODEL"].map { k in (k, ProcessInfo.processInfo.environment[k]) }
        setenv("DUO_SUPPORT_DIR", support.path, 1)
        setenv("CLAUDE_CONFIG_DIR", config.path, 1)
        setenv("DUO_MODEL", "claude-sonnet-5-5", 1)   // a test's model is for its own drivers, never Duo's (DL-153)
        defer {
            for (k, v) in saved { if let v { setenv(k, v, 1) } else { unsetenv(k) } }
            ClaudeLocator.forget()
            try? tfm.removeItem(at: root)
        }
        DuoState.update { $0.claudePath = fake.path }
        ClaudeLocator.forget()
        check(ClaudeLocator.resolve() == fake.path && DuoPaths.state.path.hasPrefix(root.path), "the stand-in claude, from the scratch support folder")

        var fx = f
        fx.projects.append(decoded(["name": "drafty", "topic": "Platform", "path": proj.path, "goal": "g"]))
        let m = AppModel(fixture: fx)
        m.terminalsMode = .live
        m.liveFolders["drafty"] = proj
        m.open(project: "drafty")
        guard case .success(let id) = m.newSession(inTask: "tasks/exec-review-prep.md", project: "drafty") else {
            check(false, "New Session in Task started a session"); return
        }
        let deadline = Date().addingTimeInterval(15)
        while m.lastDrafted == nil && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))   // the stand-in logs what it got
        let lines = ((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
        // Duo asks `claude --version` once before the first session (chat mode's hooks, F-111); skip that launch.
        let args = lines.first { $0.hasPrefix("ARGS ") && !$0.contains("--version") }.flatMap { try? JSONSerialization.jsonObject(with: Data($0.dropFirst(5).utf8)) as? [String] } ?? []
        var got = [UInt8]()
        for l in lines where l.hasPrefix("IN ") {
            let hex = Array(l.dropFirst(3))
            got += stride(from: 0, to: hex.count - 1, by: 2).compactMap { UInt8(String(hex[$0...$0 + 1]), radix: 16) }
        }
        let typed = String(decoding: got, as: UTF8.self)
        check(args.contains(id) && !args.contains { $0.contains("exec-review-prep") }, "the session starts with no first message (nothing is sent as its prompt)")
        // Resumes and forks too: no app source names the flag.
        let appSources = ["Duo", "DuoKit", "DuoControl"].flatMap { dir in
            (tfm.enumerator(atPath: repoRoot().appending(path: "Sources/\(dir)").path)?.allObjects as? [String] ?? [])
                .filter { $0.hasSuffix(".swift") }.map { repoRoot().appending(path: "Sources/\(dir)/\($0)") }
        }
        let naming = appSources.filter { ((try? String(contentsOf: $0, encoding: .utf8)) ?? "").contains("\"--model\"") }.map(\.lastPathComponent)
        check(!args.contains("--model") && !appSources.isEmpty && naming.isEmpty,
              "Duo never passes --model: not in claude's arguments, even in a test instance with DUO_MODEL set, and no app source names the flag. The user's own choice reaches Claude only as ANTHROPIC_MODEL from Settings (DL-339 supersedes DL-153 for that; got \(args.filter { $0.hasPrefix("--") }), sources \(naming))")
        // DL-339 (Q-516): the Settings model goes into ANTHROPIC_MODEL for every session Duo starts (new, resume, fork all go through
        // ChildEnvironment); unset it adds nothing, and a scripted run keeps the model its driver set.
        let baseEnv = ["PATH": "/usr/bin", "ANTHROPIC_MODEL": "claude-haiku-5-5"]
        func modelVar(_ e: [String]) -> String? { e.first { $0.hasPrefix("ANTHROPIC_MODEL=") }.map { String($0.dropFirst(16)) } }
        check(modelVar(ChildEnvironment.make(sessionID: "s", base: baseEnv, model: "opus", isolated: false)) == "opus", "a chosen model reaches a session as ANTHROPIC_MODEL")
        check(modelVar(ChildEnvironment.make(sessionID: "s", base: baseEnv, model: nil, isolated: false)) == "claude-haiku-5-5", "no choice leaves the environment as it was")
        check(modelVar(ChildEnvironment.make(sessionID: "s", base: ["PATH": "/usr/bin"], model: nil, isolated: false)) == nil, "no choice and none inherited sets nothing: Claude's default")
        check(modelVar(ChildEnvironment.make(sessionID: "s", base: baseEnv, model: "opus", isolated: true)) == "claude-haiku-5-5", "a scripted, isolated run keeps its Haiku whatever the setting")
        check(modelVar(ChildEnvironment.make(sessionID: nil, base: baseEnv, model: "opus", isolated: false)) == "claude-haiku-5-5", "a plain shell is left alone")
        check(ModelSetting.aliases == ["opus", "sonnet", "haiku"], "the aliases are opus, sonnet, haiku")
        check(m.lastDrafted?.key == id && m.lastDrafted?.text == "@tasks/exec-review-prep.md ", "once Claude's prompt is up, Duo drafts @tasks/exec-review-prep.md into it")
        check(typed == "\u{1b}[200~@tasks/exec-review-prep.md \u{1b}[201~", "the terminal received exactly the bracketed draft (\(typed.debugDescription))")
        check(!got.contains(13) && !got.contains(10), "no Return was sent: the draft waits for the user")
        check(TaskNotes.load(project: proj).first?.sessionIds == [id], "the note's sessions: links the new session")
        check(m.consoleTab == id, "the console shows it")
        m.terminals.existing(id)?.terminate()
    }

    print("The task menu: rename, archive, delete, move, link, with sessions kept or included, and undo (DL-115, C-24)")
    do {
        // Pure parts first.
        let note = TaskNotes.newNote(title: "Exec review prep", links: [])
        let renamed = TaskNotes.renaming(to: #"Board "deck" prep"#, in: note)
        check(TaskNotes.parse(renamed, path: "t.md").title == #"Board "deck" prep"# && renamed.contains(#"title: "Board \"deck\" prep""#)
              && renamed.contains("\n# Board \"deck\" prep\n") && !renamed.contains("Exec"), "Rename writes title: and the heading")
        let apart = "---\ntitle: \"A\"\n---\n\n# Something else\n"
        check(TaskNotes.renaming(to: "B", in: apart).contains("# Something else"), "a heading that says something else is left alone (F-87)")
        let taken: Set<String> = ["tasks/board-prep.md", "tasks/board-prep-2.md"]
        check(TaskNotes.pathForTitle("Board prep", current: "tasks/exec.md", exists: taken.contains) == "tasks/board-prep-3.md", "a taken slug gets -2, -3…")
        check(TaskNotes.pathForTitle("Board prep", current: "tasks/board-prep-2.md", exists: taken.contains) == "tasks/board-prep-2.md", "a note already at its name stays")
        check(TaskNotes.parse("---\narchived: true\nid: abc\n---\n", path: "t.md").archived && TaskNotes.parse("---\nid: abc\n---\n", path: "t.md").id == "abc",
              "archived: and id: read back")

        let root = URL(fileURLWithPath: "/tmp/duo-tm-\(UUID().uuidString.prefix(8))")
        let support = root.appending(path: "s"), config = root.appending(path: "c"), proj = root.appending(path: "p"), other = root.appending(path: "q")
        for d in [support, config.appending(path: "projects"), proj.appending(path: "tasks"), other] { try tfm.createDirectory(at: d, withIntermediateDirectories: true) }
        try Data("# p\n".utf8).write(to: proj.appending(path: "PROJECT.md"))
        try Data("# q\n".utf8).write(to: other.appending(path: "PROJECT.md"))
        let saved = ["DUO_SUPPORT_DIR", "CLAUDE_CONFIG_DIR"].map { k in (k, ProcessInfo.processInfo.environment[k]) }
        setenv("DUO_SUPPORT_DIR", support.path, 1)
        setenv("CLAUDE_CONFIG_DIR", config.path, 1)
        defer {
            for (k, v) in saved { if let v { setenv(k, v, 1) } else { unsetenv(k) } }
            try? tfm.removeItem(at: root)
        }
        let quiet = "aaaaaaaa-0000-4000-8000-000000000001", busy = "aaaaaaaa-0000-4000-8000-000000000002"
        // The quiet session has a transcript on disk, filed the way Claude files it, so it can be deleted.
        let bucket = config.appending(path: "projects/" + ClaudeStorage.encode(proj.path))
        try tfm.createDirectory(at: bucket, withIntermediateDirectories: true)
        try Data("{\"type\":\"user\",\"cwd\":\"\(proj.path)\",\"sessionId\":\"\(quiet)\"}\n".utf8).write(to: bucket.appending(path: "\(quiet).jsonl"))
        let links = [TaskNotes.link(title: "Quiet one", id: quiet), TaskNotes.link(title: "Busy one", id: busy)]
        func write(_ name: String) throws -> String {
            try Data(TaskNotes.newNote(title: name, links: links).utf8).write(to: proj.appending(path: "tasks/\(TaskNotes.slug(name)).md"))
            return "tasks/\(TaskNotes.slug(name)).md"
        }
        var fx = f
        fx.projects.append(decoded(["name": "tasky", "topic": "Platform", "path": proj.path, "goal": "g"]))
        fx.projects.append(decoded(["name": "elsewhere", "topic": "Platform", "path": other.path, "goal": "g"]))
        fx.sessions += [decoded(["name": "Quiet one", "project": "tasky", "state": "idle", "sessionId": quiet]),
                        decoded(["name": "Busy one", "project": "tasky", "state": "working", "sessionId": busy])]
        let m = AppModel(fixture: fx)
        m.terminalsMode = .live
        m.liveFolders["tasky"] = proj
        m.liveFolders["elsewhere"] = other
        m.liveElsewhere = [busy]   // running in another app
        var undos: [(String, @MainActor (AppModel) -> Void)] = []
        m.undoRecorder = { name, u in undos.append((name, u)) }
        func undoLast() { if let u = undos.popLast() { u.1(m) } }
        func archivedIds() -> Set<String> { Set(DuoState.load().archivedSessions) }
        // C-81: the menu and duo2 paths wait for an open note's save; with no editor showing it they go on at once.
        var waited = 0
        m.afterNoteSaved(project: "tasky", path: "tasks/nothing.md") { waited += 1 }
        check(waited == 1 && m.editorIfLoaded == nil, "a task action goes straight on when no editor shows the note (and builds no editor)")

        // Rename: title, heading, file; one undo puts both back.
        var path = try write("Exec review prep")
        guard case .success(let newPath) = m.renameTask(project: "tasky", path: path, to: "Board prep") else { check(false, "Rename worked"); return }
        let afterRename = m.loadTask("tasky", newPath)
        check(newPath == "tasks/board-prep.md" && afterRename?.title == "Board prep" && !tfm.fileExists(atPath: proj.appending(path: path).path),
              "Rename retitles the note and moves it to tasks/board-prep.md")
        undoLast()
        check(m.loadTask("tasky", path)?.title == "Exec review prep" && !tfm.fileExists(atPath: proj.appending(path: newPath).path), "undo puts the name and the file back")

        // A name changed in the note (as the editor or an agent would) moves the file on the next refresh.
        m.fixture.tasks = [.init(project: "tasky", path: path, title: "Exec review prep", status: "open", sessionIds: [quiet, busy])]
        m.followTaskTitles()   // first look: remembers
        let text = try String(contentsOf: proj.appending(path: path), encoding: .utf8)
        try Data(TaskNotes.renaming(to: "Exec review final", in: text).utf8).write(to: proj.appending(path: path))
        m.fixture.tasks = [.init(project: "tasky", path: path, title: "Exec review final", status: "open", sessionIds: [quiet, busy])]
        m.followTaskTitles()
        check(tfm.fileExists(atPath: proj.appending(path: "tasks/exec-review-final.md").path) && !tfm.fileExists(atPath: proj.appending(path: path).path),
              "retitling the note moves it to its new slug once settled (C-24)")
        path = "tasks/exec-review-final.md"
        m.fixture.tasks = nil

        // A done task looks done while it's listed, folds when it's completed and unfolds when reopened (DL-187).
        let doneGroup: Fixture.Group = decoded(["name": "Exec review", "project": "tasky", "sessions": ["Quiet one"], "threads": [["Quiet one"]], "task": path])
        func taskShown(_ status: String) -> Fixture.TaskSummary { .init(project: "tasky", path: path, title: "Exec review", status: status, sessionIds: [quiet]) }
        m.fixture.groups = [doneGroup]
        m.fixture.tasks = [taskShown("open")]
        m.expandedGroups = [doneGroup.name]
        m.taskStatusSeen = nil
        m.followTaskStatus()   // first look: remembers
        check(!m.isDone(taskShown("open")) && m.isDone(taskShown("done")), "an open task doesn't look done; a done one does (checked, struck, grey)")
        check(m.expandedGroups.contains(doneGroup.name), "an open task's sessions stay as they were")
        m.setShownTask("tasky", path) { $0.status = "done" }
        check(m.isDone(m.summary(ofTask: path, in: "tasky")!) && !m.expandedGroups.contains(doneGroup.name), "completing a task folds its sessions")
        m.expandedGroups.insert(doneGroup.name)
        m.followTaskStatus()
        check(m.expandedGroups.contains(doneGroup.name), "a fold the user opens on a done task stays open")
        m.setShownTask("tasky", path) { $0.status = "open" }
        check(!m.isDone(m.summary(ofTask: path, in: "tasky")!) && m.expandedGroups.contains(doneGroup.name), "reopening a task restores the normal look and unfolds it")
        m.fixture.groups = []
        m.fixture.tasks = nil

        // Archive, sessions kept.
        guard case .success = m.archiveTask(project: "tasky", path: path, sessions: false) else { check(false, "Archive worked"); return }
        check(m.loadTask("tasky", path)?.archived == true && archivedIds().isEmpty, "Archive Task Only marks the note archived and leaves its sessions")
        undoLast()
        check(m.loadTask("tasky", path)?.archived == false, "undo unarchives it")

        // Archive with sessions: the quiet one goes, the running one stays; one undo for all.
        let undoCount = undos.count
        guard case .success(let skipped) = m.archiveTask(project: "tasky", path: path, sessions: true) else { check(false, "Archive with sessions worked"); return }
        check(m.loadTask("tasky", path)?.archived == true && archivedIds() == [quiet] && skipped == ["Busy one"],
              "Archive Task and Its Sessions archives the quiet session and never the running one")
        check(undos.count == undoCount + 1, "it's one undo step")
        undoLast()
        check(m.loadTask("tasky", path)?.archived == false && archivedIds().isEmpty, "one undo brings the task and its session back")

        // Unarchive brings back the sessions archived with it.
        _ = m.archiveTask(project: "tasky", path: path, sessions: true)
        // Archiving shows at once (Q-78): the session is already in the Archived list.
        m.fixture.archivedSessions = (m.fixture.sessions + (m.fixture.archivedSessions ?? [])).filter { $0.sessionId == quiet }
        m.fixture.sessions.removeAll { $0.sessionId == quiet }
        check(m.unarchiveTask(project: "tasky", path: path) == nil && m.loadTask("tasky", path)?.archived == false && archivedIds().isEmpty,
              "Unarchive Task brings back the task and the sessions archived with it")
        m.fixture.archivedSessions = nil

        // Copy Link: an id is written once; the link opens the task wherever it is.
        let link = m.taskLink(project: "tasky", path: path)
        let id = m.loadTask("tasky", path)?.id
        check(id != nil && link == "[Exec review final](duo2://task/\(id!))" && m.taskLink(project: "tasky", path: path) == link, "Copy Link writes id: once and links duo2://task/<id>")

        // Move, sessions kept, then with sessions; undo puts the note back.
        guard case .success(let moved) = m.moveTask(project: "tasky", path: path, to: "elsewhere", sessions: false) else { check(false, "Move worked"); return }
        check(moved == "elsewhere/tasks/exec-review-final.md" && tfm.fileExists(atPath: other.appending(path: path).path)
              && SessionIndex.load(project: other).sessions.isEmpty, "Move Task Only moves the note, not its sessions")
        check(m.findTask(id!, project: nil) == nil && TaskNotes.load(project: other).first?.id == id, "its id (and so its link) moves with it")
        undoLast()
        check(tfm.fileExists(atPath: proj.appending(path: path).path) && !tfm.fileExists(atPath: other.appending(path: path).path), "undo moves it back")
        _ = m.moveTask(project: "tasky", path: path, to: "elsewhere", sessions: true)
        check(Set(SessionIndex.load(project: other).sessions.map(\.sessionId)) == [quiet, busy], "Move Task and Its Sessions files its sessions in the other project")
        undoLast()
        check(tfm.fileExists(atPath: proj.appending(path: path).path) && SessionIndex.load(project: other).sessions.isEmpty, "one undo moves the note and its sessions back")

        // Delete, sessions kept: the note goes to the Trash; undo brings it back.
        guard case .success = m.deleteTask(project: "tasky", path: path, sessions: false) else { check(false, "Delete worked"); return }
        check(!tfm.fileExists(atPath: proj.appending(path: path).path) && tfm.fileExists(atPath: bucket.appending(path: "\(quiet).jsonl").path),
              "Delete Task Only trashes the note and keeps its sessions")
        undoLast()
        check(tfm.fileExists(atPath: proj.appending(path: path).path), "undo brings the note back from the Trash")

        // Delete with sessions: the quiet one's transcript goes; the running one is never deleted.
        guard case .success(let said) = m.deleteTask(project: "tasky", path: path, sessions: true) else { check(false, "Delete with sessions worked"); return }
        check(!tfm.fileExists(atPath: proj.appending(path: path).path) && !tfm.fileExists(atPath: bucket.appending(path: "\(quiet).jsonl").path)
              && said.contains("Deleted 1 session: Quiet one") && said.contains("Kept Busy one"),
              "Delete Task and Its Sessions deletes the quiet session and keeps the running one (\(said))")
        undoLast()
        check(tfm.fileExists(atPath: proj.appending(path: path).path), "undo still brings the note back (deleted sessions stay deleted)")

        // The questions, answered by default in a scripted run: Archive's default takes the sessions,
        // Delete's keeps them (board C).
        setenv("DUO_AUTOCONFIRM", "1", 1)
        defer { unsetenv("DUO_AUTOCONFIRM") }
        var answer = ""
        m.askArchiveTask(project: "tasky", path: path) { answer = $0 }
        check(answer.hasPrefix("Archived Exec review final") && m.loadTask("tasky", path)?.archived == true, "Archive's default answer archives the task (\(answer))")
        undoLast()
        m.askDeleteTask(project: "tasky", path: path) { answer = $0 }
        check(answer == "Moved Exec review final to the Trash." , "Delete's default is Delete Task Only (\(answer))")
    }
}

do { try MainActor.assumeIsolated { try run(); if ProcessInfo.processInfo.environment["DUO_CHECKS"] == nil { try remoteControlChecks(); try projectInterviewChecks(); try parkChecks(); try directorChecks(); try directorDutyChecks(); try installerLockChecks(); try directorInstallChecks(); try launchShellChecks(); try launchHangChecks(); try terminalKeyChecks(); try terminalSlotChecks(); try returnChordChecks(); try promptKeyChecks(); try voiceChecks(); try ambiguousNameChecks(); try revealTreeChecks(); try controlPlaneChecks(); try isolationChecks(); try windowRestoreChecks(); try chatChecks() } } } catch { print("✘ setup: \(error)"); failures += 1 }
print("\(passes) passed, \(failures) failed" + (FSEventsCanary.skipped > 0 ? ", \(FSEventsCanary.skipped) skipped (FSEvents not delivering, F-670)" : ""))
exit(Int32(failures))


/// Runs async work from the synchronous checks.
func blocking<T: Sendable>(_ work: @escaping @Sendable () async throws -> T) throws -> T {
    let sem = DispatchSemaphore(value: 0)
    nonisolated(unsafe) var result: Result<T, Error>!
    Task.detached { do { result = .success(try await work()) } catch { result = .failure(error) }; sem.signal() }
    sem.wait()
    return try result.get()
}

/// .gitignore rules from text, applied to one path (checks only).
func GitIgnore_ignored(_ rel: String, rules text: String) -> Bool {
    let dir = FileManager.default.temporaryDirectory.appending(path: "gi-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try? text.write(to: dir.appending(path: ".gitignore"), atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: dir) }
    // Lay the path out on disk and ask FileSource whether it would be indexed.
    let file = dir.appending(path: rel)
    try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? "x".write(to: file, atomically: true, encoding: .utf8)
    return !FileSource.files(in: dir).contains { $0.relative == rel }
}

extension URL {
    /// Creates the parent folder and returns self (checks only).
    func creatingParent() -> URL {
        try? FileManager.default.createDirectory(at: deletingLastPathComponent(), withIntermediateDirectories: true)
        return self
    }
}

/// A snapshot context that ignores this Mac's real Claude history.
func noHistory(_ root: URL) -> LiveSnapshot.Context {
    var c = LiveSnapshot.Context(root: root)
    c.includeHistory = false
    return c
}


func repoRoot() -> URL {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
}

/// Labels and clicks in the app's views that aren't tied to an action (DL-71). Buttons, menus and
/// menu items are matched by label against the registry's `ui` and `Parity.uiOnly`; clicks and
/// drags (`.onActivate {`, `.onDrag`, `.onDrop`) must say `// action: <verb>` on the same line.
func parityGaps() -> [String] {
    let known = Set(DuoAction.all.flatMap(\.ui)).union(Parity.uiOnly.keys)
    var gaps: [String] = []
    for c in DuoCommand.allCases where !known.contains(c.title) { gaps.append("menu \(c.title)") }
    let dir = repoRoot().appending(path: "Sources/DuoKit")
    let files = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
    for file in files where !file.path.contains("/Debug/") {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
        for (n, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let l = String(line)
            if l.trimmingCharacters(in: .whitespaces).hasPrefix("//") { continue }
            for m in l.matches(of: /(?:Button|Menu|ActionMenuItem)\("((?:[^"\\]|\\.)+)"/) {
                let label = String(m.1).replacing(/\\\([^)]*\)/, with: "").replacing(/\s+/, with: " ")
                    .trimmingCharacters(in: CharacterSet(charactersIn: " :"))
                if !known.contains(label) { gaps.append("\(file.lastPathComponent):\(n + 1) \"\(label)\"") }
            }
            if l.contains(".onActivate {") || l.contains(".onDrag {") || l.contains(".onDrag(") || l.contains(".onDrop(") {
                // A click that only changes the view (a fold, a clamp) says why it has no verb.
                if l.contains("// not an action:") { continue }
                if let m = l.firstMatch(of: /\/\/ action: ([a-z -]+)/), DuoAction.resolve(String(m.1).trimmingCharacters(in: .whitespaces).split(separator: " ").map(String.init)) != nil { continue }
                gaps.append("\(file.lastPathComponent):\(n + 1) click or drag without `// action: <verb>`")
            }
        }
    }
    return gaps
}
