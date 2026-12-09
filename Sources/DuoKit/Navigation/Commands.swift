import AppKit
import DuoControl
import SwiftUI

/// Every Duo chord in one table (LR-60). Menus are generated from it, so a chord is changed in
/// exactly one place. The map is locked (DL-34); changing a chord needs a decision-log entry. All carry ⌘ so they can't collide with keys typed into Claude Code's TUI
/// (handoff §6.3), except ⌃Tab and ⌃⇧Tab (Show Next / Previous Tab, DL-165): the macOS tab chord, which
/// a key monitor also catches in terminals and web views (`installPaneKeys`), and none is on LR-60's avoid list (⌘\, ⌘⌥L, ⌘⌥;, ⌘⌥').
public enum DuoCommand: String, CaseIterable, Sendable {
    case search             // ⇧⌘A: search everything, names first (DL-46, DL-80: Jump merged in; ⌘K is free)
    case allProjects        // ⌘↑, "up a level", as in Finder
    case goHome             // ⇧⌘H (handoff proposal)
    case togglePeek         // ⇧⌘P
    case jumpToPeekSelection // ⌘↩ (handoff proposal), while the peek is open
    case toggleSidebar      // ⌃⌘S, the macOS standard
    case toggleRightPane    // ⌥⌘0, as Xcode's inspector
    case nextPane           // no chord: ⌥⌘→ freed (DL-289)
    case previousPane       // no chord: ⌥⌘← freed (DL-289)
    case nextTab            // ⌃Tab: the next tab of the active pane (DL-165), the one non-⌘ chord
    case previousTab        // ⌃⇧Tab
    case newMarkdown        // ⌘N: a new Markdown file in the project, named inline (DL-61, DL-62)
    case newFolder          // ⇧⌘N
    case newDeck            // File › New › New Deck…: the New Deck sheet (P3-4; action: deck new; no shortcut, DL-297)
    case save               // ⌘S saves the open document now (it also autosaves)
    case bold               // ⌘B, only while the editor has focus (stack rec #9)
    case italic             // ⌘I, likewise
    case strikethrough      // ⇧⌘X, as Google Docs (DL-189)
    case closeSession       // ⌘W closes the focused tab (document or session), never the window (LR-60, LR-13)
    case closeWindow        // ⇧⌘W, as in browsers once ⌘W closes tabs
    case revertChange       // Edit › Revert Claude's Change (ENH-4); no chord
    case revertAllChanges   // Edit › Revert All of Claude's Changes (ENH-4); no chord
    case addComment         // Edit › Add Comment: a comment on the selection, composed in the margin (DL-237); ⌥⌘M (Q-245)
    case suggestEdits       // Edit › Suggest Edits: the Markdown document's switch (DL-237); ⇧⌘E proposed (Q-264)
    case newClaudeSession   // ⌘T: a new Claude session in this console (surfaces-handoff DB-4; Q-26)
    case newShell           // ⇧⌘T: a plain shell in this console (DL-8, DB-4; Q-26)
    case sendSelection      // ⌘D: Send Selection to Claude, legacy's chord (Q-22, DL-79); search's Send to Claude too
    case chooseHome         // File › Choose Home Folder… (DL-84); no chord
    case newBrowserTab      // ⌥⌘T: a browser tab in the right pane (ENH-8), beside ⌘T and ⇧⌘T
    case focusAddress       // ⌘L: the browser tab's address field, as in Safari and Chrome (ENH-8)
    case openFile           // ⌘O: any file on the Mac as a tab in this project (DL-106)
    // DL-108 (the menu bar, walk decisions m2–m4)
    case newTask            // File › New Task: a task note in this project, named first (DL-93)
    case newProject         // File › New Project…: the New project sheet (DL-100)
    case newProjectFromGitHub // File › New Project from GitHub… (DL-149; a stand-in entry point until DL-147's Start from, Q-139)
    case code               // Format › Code
    case link               // ⌘K: Format › Link…, free since DL-80
    case heading1, heading2, heading3  // Format › Heading ▸
    case task               // Format › Task: a `- [ ]` line
    case body, quote, bullet, numbered, codeBlock   // Format › the paragraph styles the formatting bar's Style ⌄ offers (DL-266)
    case newSlide           // ⌃⌘N: Format › New Slide, in a deck: a new chip under the caret's slide, the template picker open (DL-295)
    case toggleFormatBar    // View › Hide / Show Formatting Bar (DL-266)
    case addProperties      // Format › Add Properties (frontmatter-handoff's frontmatter-none)
    // Format › Table ▸ (DL-113, tables-handoff): Markdown commands; no chords (DL-34)
    case tableInsert, tableRowAbove, tableRowBelow, tableColumnBefore, tableColumnAfter
    case tableDeleteRow, tableDeleteColumn, tableAlignLeft, tableAlignCenter, tableAlignRight
    case duo2Reference      // Help: docs/cli/duo2.md on GitHub
    case whatsNew           // Help: this version's release notes
    case reportIssue        // Help: a new GitHub issue with the version and macOS filled in
    case explainTasks       // Help: Explain Tasks, the Explainer at its trigger (DL-172)
    case explainModes       // Help: Explain › Chat and Terminal, the Explainer on the mode pill (DL-339)
    case explainProjects    // Help: Explain › Projects (DL-348, X1)
    case explainHome        // Help: Explain › Home (DL-348, X1)
    case explainDirector    // Help: Explain › Director (DL-348, X1)
    case gettingStarted     // Help: Getting Started, the card at All projects (DL-348, X1)
    case duoGuide           // Help: the user guide on GitHub (DL-339, ENH-345)
    case watchIntroFilm     // Help: the intro film (DL-339)
    case watchDirectorFilm  // Help: the director film (DL-339)
    // Browser tabs (DL-124): print and page zoom, as in Safari
    case printPage          // ⌘P: File › Print…, the browser tab on screen
    case zoomIn             // ⌘+ (⌘= too): View › Zoom In, while a browser tab or the PDF viewer has the keyboard
    case zoomOut            // ⌘-
    case actualSize         // ⌘0
    // All projects' middle (DL-142): no chords until Q-100 is decided
    case showBoard, showList
    case previewInSplitView // ⌥⌘P: View › Show Preview in Split View / Close Split View for the showing file (DL-277, amends DL-34)
    case toggleSource       // ⌥⌘U: View › Source: the Markdown or HTML document on screen as its highlighted source, and back (DL-346, amends DL-34)
    case previousSplitSide, nextSplitSide   // ⇧⌘[ and ⇧⌘]: View › Previous / Next Side of Split View (DL-277)
    case editPage           // ⌥⌘E (a [P], Q-614): Edit › Edit Page: typing on the HTML page itself, and back (DL-354)
    case discardPageEdits   // Edit › Discard Page Edits (DL-354); no chord
    case voiceInput         // ⇧⌘D: Edit › Start / Stop Voice Input (DL-261, amends DL-34): tap toggles, held past 0.3 s is hold-to-talk

    public var title: String {
        switch self {
        case .search: "Search Everything…"
        case .allProjects: "All Projects"
        case .goHome: "Home"
        case .togglePeek: "Needs You Elsewhere"
        case .jumpToPeekSelection: "Jump into Selected Project"
        case .toggleSidebar: "Toggle Sidebar"
        case .toggleRightPane: "Toggle Right Pane"
        case .nextPane: "Next Pane"
        case .previousPane: "Previous Pane"
        case .nextTab: "Show Next Tab"
        case .previousTab: "Show Previous Tab"
        case .newMarkdown: "New Markdown File"
        case .newFolder: "New Folder"
        case .newDeck: "New Deck…"
        case .save: "Save"
        case .bold: "Bold"
        case .italic: "Italic"
        case .strikethrough: "Strikethrough"
        case .closeSession: "Close Tab"
        case .closeWindow: "Close Window"
        case .sendSelection: "Send Selection to Claude"
        case .newClaudeSession: "New Claude Session"
        case .revertChange: "Revert Claude's Change"
        case .revertAllChanges: "Revert All of Claude's Changes"
        case .suggestEdits: "Suggest Edits"
        case .addComment: "Add Comment"
        case .newShell: "New Shell"
        case .chooseHome: "Choose Home Folder…"
        case .newBrowserTab: "New Browser Tab"
        case .focusAddress: "Open Location…"
        case .openFile: "Open File…"
        case .newTask: "New Task"
        case .newProject: "New Project…"
        case .newProjectFromGitHub: "New Project from GitHub…"
        case .code: "Code"
        case .link: "Link…"
        case .heading1: "Heading 1"
        case .heading2: "Heading 2"
        case .heading3: "Heading 3"
        case .task: "Task"
        case .body: "Body"
        case .quote: "Quote"
        case .bullet: "Bulleted List"
        case .numbered: "Numbered List"
        case .codeBlock: "Code Block"
        case .toggleFormatBar: "Formatting Bar"
        case .newSlide: "New Slide"
        case .addProperties: "Add Properties"
        case .tableInsert: "Insert Table"
        case .tableRowAbove: "Add Row Above"
        case .tableRowBelow: "Add Row Below"
        case .tableColumnBefore: "Add Column Before"
        case .tableColumnAfter: "Add Column After"
        case .tableDeleteRow: "Delete Row"
        case .tableDeleteColumn: "Delete Column"
        case .tableAlignLeft: "Left"
        case .tableAlignCenter: "Center"
        case .tableAlignRight: "Right"
        case .duo2Reference: "duo2 Reference"
        case .whatsNew: "What’s New in This Version"
        case .reportIssue: "Report an Issue…"
        case .explainTasks: "Tasks"
        case .explainModes: "Chat and Terminal"
        case .explainProjects: "Projects"
        case .explainHome: "Home"
        case .explainDirector: "Director"
        case .gettingStarted: "Getting Started"
        case .duoGuide: "Duo Guide"
        case .watchIntroFilm: "Watch the Intro Film"
        case .watchDirectorFilm: "Watch the Director Film"
        case .printPage: "Print…"
        case .zoomIn: "Zoom In"
        case .zoomOut: "Zoom Out"
        case .actualSize: "Actual Size"
        case .showBoard: "Show Board"
        case .showList: "Show List"
        case .voiceInput: "Voice Input"
        case .previewInSplitView: "Show Preview in Split View"
        case .toggleSource: "Source"
        case .editPage: "Edit Page"
        case .discardPageEdits: "Discard Page Edits"
        case .previousSplitSide: "Previous Side of Split View"
        case .nextSplitSide: "Next Side of Split View"
        }
    }

    public var shortcut: KeyboardShortcut? {
        switch self {
        case .search: KeyboardShortcut("a", modifiers: [.command, .shift])  // Chrome's tab search (DL-46)
        case .allProjects: KeyboardShortcut(.upArrow, modifiers: .command)
        case .goHome: KeyboardShortcut("h", modifiers: [.command, .shift])
        case .togglePeek: KeyboardShortcut("p", modifiers: [.command, .shift])
        case .jumpToPeekSelection: KeyboardShortcut(.return, modifiers: .command)
        case .toggleSidebar: KeyboardShortcut("s", modifiers: [.command, .control])
        case .toggleRightPane: KeyboardShortcut("0", modifiers: [.command, .option])
        case .previewInSplitView: KeyboardShortcut("p", modifiers: [.command, .option])
        case .toggleSource: KeyboardShortcut("u", modifiers: [.command, .option])  // DL-346: Safari's and Chrome's View Source key; clear of 1Password 7, Rectangle and Raycast defaults (F-721)
        case .previousSplitSide: KeyboardShortcut("[", modifiers: [.command, .shift])
        case .nextSplitSide: KeyboardShortcut("]", modifiers: [.command, .shift])
        case .nextTab: KeyboardShortcut(.tab, modifiers: .control)
        case .previousTab: KeyboardShortcut(.tab, modifiers: [.control, .shift])
        case .newMarkdown: KeyboardShortcut("n", modifiers: .command)
        case .newFolder: KeyboardShortcut("n", modifiers: [.command, .shift])
        case .save: KeyboardShortcut("s", modifiers: .command)
        case .bold: KeyboardShortcut("b", modifiers: .command)
        case .italic: KeyboardShortcut("i", modifiers: .command)
        case .strikethrough: KeyboardShortcut("x", modifiers: [.command, .shift])
        case .closeSession: KeyboardShortcut("w", modifiers: .command)
        case .closeWindow: KeyboardShortcut("w", modifiers: [.command, .shift])
        case .suggestEdits: KeyboardShortcut("e", modifiers: [.command, .shift])
        case .addComment: KeyboardShortcut("m", modifiers: [.command, .option])
        case .editPage: KeyboardShortcut("e", modifiers: [.command, .option])   // DL-354; ⌥⌘E is a [P] (Q-614)
        case .sendSelection: KeyboardShortcut("d", modifiers: .command)
        case .voiceInput: KeyboardShortcut("d", modifiers: [.command, .shift])
        case .link: KeyboardShortcut("k", modifiers: .command)  // DL-108
        case .newSlide: KeyboardShortcut("n", modifiers: [.command, .control])  // DL-295: adds to DL-34's map; only in a deck
        case .revertChange, .revertAllChanges, .chooseHome, .newTask, .newDeck, .newProject, .newProjectFromGitHub, .code, .heading1, .heading2, .heading3,
             .task, .body, .quote, .bullet, .numbered, .codeBlock, .toggleFormatBar, .addProperties, .duo2Reference, .whatsNew, .reportIssue, .explainTasks, .explainModes, .explainProjects, .explainHome, .explainDirector, .gettingStarted, .duoGuide, .watchIntroFilm, .watchDirectorFilm, .tableInsert, .tableRowAbove, .tableRowBelow,
             .tableColumnBefore, .tableColumnAfter, .tableDeleteRow, .tableDeleteColumn, .tableAlignLeft, .tableAlignCenter,
             .tableAlignRight, .showBoard, .showList, .discardPageEdits: nil  // Show Board / Show List: Q-100
        case .nextPane, .previousPane: nil  // ⌥⌘→ / ⌥⌘← freed (DL-289)
        case .newBrowserTab: KeyboardShortcut("t", modifiers: [.command, .option])
        case .focusAddress: KeyboardShortcut("l", modifiers: .command)
        case .openFile: KeyboardShortcut("o", modifiers: .command)
        case .newClaudeSession: KeyboardShortcut("t", modifiers: .command)
        case .newShell: KeyboardShortcut("t", modifiers: [.command, .shift])
        case .printPage: KeyboardShortcut("p", modifiers: .command)
        case .zoomIn: KeyboardShortcut("+", modifiers: .command)
        case .zoomOut: KeyboardShortcut("-", modifiers: .command)
        case .actualSize: KeyboardShortcut("0", modifiers: .command)
        }
    }

    /// The PDF the zoom commands act on: the one showing, unless a browser tab or the editor has the keyboard.
    @MainActor func pdfZoomTarget(_ model: AppModel) -> PdfViewer? {
        guard model.webFocus != .html, model.webFocus != .editor, let v = model.visiblePdf, v.state == .ready else { return nil }
        return v
    }

    /// The PDF that Add Comment (⌘⌥M) acts on: the one showing, with text selected and the editor not holding the keyboard.
    @MainActor func pdfCommentTarget(_ model: AppModel) -> PdfViewer? {
        guard model.terminalsMode == .live, model.webFocus != .editor, model.webFocus != .html,
              let v = model.visiblePdf, v.state == .ready, v.selectionQuads() != nil else { return nil }
        return v
    }

    @MainActor
    public func isEnabled(in model: AppModel) -> Bool {
        switch self {
        case .search: true
        case .toggleRightPane: true
        case .nextPane, .previousPane: model.visiblePanes().count > 1
        case .nextTab, .previousTab: model.tabCount(in: model.activePane) > 1
        case .allProjects: !model.altitude.isAllProjects
        case .togglePeek: !model.altitude.isAllProjects && !model.needsYouElsewhere.isEmpty
        case .jumpToPeekSelection: model.peekOpen
        case .toggleSidebar: !model.altitude.isAllProjects   // All projects has no sidebar (DL-336)
        case .goHome, .closeWindow: true
        case .closeSession: model.keyboardInRightPane ? model.closableRightTab != nil : model.visibleTerminal != nil
        case .previewInSplitView: model.canTogglePreviewInSplitView
        case .toggleSource: model.canToggleSource
        case .editPage: model.canEditPage
        case .discardPageEdits: model.shownPageEdit.map { model.pageHasChanges($0) } ?? false
        case .previousSplitSide, .nextSplitSide: model.showingSplit != nil
        case .newDeck: DeckFeature.enabled && model.terminalsMode == .live && model.projectFolder != nil
        case .newMarkdown, .newFolder: model.terminalsMode == .live && model.projectFolder != nil
        case .save: model.terminalsMode == .live && model.editorOpened && model.editorIfLoaded?.url != nil
        case .bold, .italic, .strikethrough, .code, .link, .heading1, .heading2, .heading3, .task, .body, .quote, .bullet, .numbered, .codeBlock, .addProperties, .tableInsert: model.webFocus == .editor
        case .toggleFormatBar: true
        case .newSlide: DeckFeature.enabled && model.webFocus == .editor && (model.editorIfLoaded?.isDeck ?? false)
        case .tableRowAbove, .tableRowBelow, .tableColumnBefore, .tableColumnAfter, .tableDeleteRow, .tableDeleteColumn,
             .tableAlignLeft, .tableAlignCenter, .tableAlignRight: model.webFocus == .editor && (model.editorIfLoaded?.inTable ?? false)
        case .newTask: model.terminalsMode == .live && model.currentProject.map { !$0.isFolderOnly } == true
        case .newProject, .newProjectFromGitHub: model.terminalsMode == .live && model.liveRoot != nil
        case .duo2Reference, .whatsNew, .reportIssue, .duoGuide, .watchIntroFilm, .watchDirectorFilm: true
        case .gettingStarted, .explainModes, .explainTasks, .explainProjects, .explainHome, .explainDirector: true   // X1: each opens on its control, else at the window's top centre
        case .sendSelection: model.canSendSelection
        case .newClaudeSession, .newShell: model.terminalsMode == .live
        case .chooseHome: model.terminalsMode == .live
        case .newBrowserTab: model.terminalsMode == .live
        case .focusAddress: model.visibleWebTab != nil
        case .openFile: model.terminalsMode == .live && model.projectFolder != nil
        case .revertChange: model.webFocus == .editor && (model.editorIfLoaded?.atClaudeChange ?? false)
        case .revertAllChanges: (model.editorIfLoaded?.claudeChanges ?? 0) > 0
        case .suggestEdits: model.terminalsMode == .live && model.showingMarkdownDocument
        case .addComment: pdfCommentTarget(model) != nil || (model.terminalsMode == .live && model.showingMarkdownDocument) || model.pageFile != nil
        case .printPage: model.visibleWebTab.map { $0.blocked == nil } ?? false
        case .zoomIn, .zoomOut, .actualSize:
            (model.webFocus == .html && model.visibleWebTab.map { $0.blocked == nil } == true) || pdfZoomTarget(model) != nil
        case .showBoard: !(model.altitude.isAllProjects && model.homeView == .board)
        case .showList: !(model.altitude.isAllProjects && model.homeView == .list)
        case .voiceInput: model.voiceFocusTarget != nil && !model.voiceBlockedByNoMic
        }
    }

    /// The editor's name for a Format item (`duo.exec`, `duo2 doc format`).
    public var formatName: String? {
        switch self {
        case .bold: "bold"
        case .italic: "italic"
        case .strikethrough: "strikethrough"
        case .code: "code"
        case .link: "link"
        case .heading1: "heading1"
        case .heading2: "heading2"
        case .heading3: "heading3"
        case .task: "task"
        case .body: "body"
        case .quote: "quote"
        case .bullet: "bullet"
        case .numbered: "numbered"
        case .codeBlock: "codeblock"
        case .addProperties: "properties"
        default: nil
        }
    }

    /// The editor's name for a Format › Table item, and its `duo2 doc table` word.
    public var tableName: String? {
        switch self {
        case .tableInsert: "tableInsert"
        case .tableRowAbove: "tableRowAbove"
        case .tableRowBelow: "tableRowBelow"
        case .tableColumnBefore: "tableColumnBefore"
        case .tableColumnAfter: "tableColumnAfter"
        case .tableDeleteRow: "tableDeleteRow"
        case .tableDeleteColumn: "tableDeleteColumn"
        case .tableAlignLeft: "tableAlignLeft"
        case .tableAlignCenter: "tableAlignCenter"
        case .tableAlignRight: "tableAlignRight"
        default: nil
        }
    }

    @MainActor
    public func perform(in model: AppModel) {
        switch self {
        case .allProjects: model.zoomOut()
        case .goHome: model.goHome()
        case .togglePeek: model.togglePeek()
        case .jumpToPeekSelection: model.jumpToPeekSelection()
        case .toggleSidebar: model.toggleSidebarOrPeek()
        case .previewInSplitView: model.togglePreviewInSplitView()
        case .toggleSource: model.toggleSourceMode()
        case .editPage: model.togglePageEdit()
        case .discardPageEdits: if let e = model.shownPageEdit { model.discardPageEdit(e) }
        case .previousSplitSide, .nextSplitSide: model.stepSplitSide()
        case .closeSession:
            // In a split, ⌘W closes the active side (model state), never the console's session (F-479, F-495).
            if model.splitHasKeys { model.closeActiveSplitSide() }
            else if model.keyboardInRightPane { if let doc = model.closableRightTab { model.closeDocument(doc) } }
            else { model.closeVisibleSession() }
        case .newMarkdown: model.newMarkdownFile(near: model.selectedFile)
        case .newDeck: model.showNewDeck()
        case .newFolder: model.newFolder(near: model.selectedFile)
        case .save: model.saveShown()
        case .toggleFormatBar: model.setFormatBarHidden(!model.formatBarHidden)
        case .newSlide: model.editor.newSlide()
        case .bold, .italic, .strikethrough, .code, .link, .heading1, .heading2, .heading3, .task, .body, .quote, .bullet, .numbered, .codeBlock, .addProperties, .tableInsert, .tableRowAbove,
             .tableRowBelow, .tableColumnBefore, .tableColumnAfter, .tableDeleteRow, .tableDeleteColumn, .tableAlignLeft,
             .tableAlignCenter, .tableAlignRight:
            model.editor.run("duo.exec(f); return 1", ["f": (formatName ?? tableName)!]) { _ in }
        case .newTask: if let p = model.currentProject?.name { model.newTask(in: p) }
        case .newProject: model.showNewProject()
        case .newProjectFromGitHub: model.showGitHubProject()
        case .duo2Reference: NSWorkspace.shared.open(DuoLinks.duo2Reference)
        case .whatsNew: NSWorkspace.shared.open(DuoLinks.releaseNotes)
        case .reportIssue: NSWorkspace.shared.open(DuoLinks.newIssue)
        case .explainTasks: model.explainOpen(.tasks)
        case .explainModes: model.explainOpen(.modes)
        case .explainProjects: model.explainOpen(.projects)
        case .explainHome: model.explainOpen(.home)
        case .explainDirector: model.explainOpen(.director)
        case .gettingStarted: model.showGettingStarted()
        case .duoGuide: NSWorkspace.shared.open(DuoLinks.guide)
        case .watchIntroFilm: NSWorkspace.shared.open(DuoLinks.introFilm)
        case .watchDirectorFilm: NSWorkspace.shared.open(DuoLinks.directorFilm)
        case .closeWindow:
            // A Duo window closes through the core (DL-311): a second one goes, the last only hides. Settings and
            // other windows close as AppKit closes them.
            if let w = NSApp.keyWindow, model.core.model(for: w) == nil { w.performClose(nil) }
            else { model.core.closeWindow(model) }   // action: window close
        case .sendSelection: model.sendSelection()
        case .newClaudeSession: model.newSession()
        case .revertChange: model.editor.revertAtCaret()
        case .revertAllChanges: model.editor.revertAll()
        case .suggestEdits: model.toggleSuggestEdits()
        case .addComment: if model.pageFile != nil { model.addPageComment() } else if let v = pdfCommentTarget(model) { model.composePdfComment(v) } else if model.webFocus != .editor, model.composeOfficeComment() { } else { model.editor.reviewAddComment() }
        case .newShell: model.newShell()
        case .chooseHome: model.chooseHomeFolder()
        case .newBrowserTab: model.newBrowserTab()
        case .focusAddress: model.focusAddressField()
        case .openFile: model.chooseFilesToOpen()
        case .search: model.openSearch()
        case .toggleRightPane: model.rightCollapsed.toggle()
        case .nextPane: model.nextPane()
        case .previousPane: model.previousPane()
        case .nextTab: model.cycleTab(forward: true)
        case .previousTab: model.cycleTab(forward: false)
        case .printPage: model.visibleWebTab?.printPage()
        // The PDF viewer when it has the keyboard (DL-332: `pdf zoom in|out|100`), else the browser tab.
        case .zoomIn: if let v = pdfZoomTarget(model) { v.zoomIn() } else if let t = model.visibleWebTab { t.zoom(ZoomStore.zoomIn(t.zoom)) }
        case .zoomOut: if let v = pdfZoomTarget(model) { v.zoomOut() } else if let t = model.visibleWebTab { t.zoom(ZoomStore.zoomOut(t.zoom)) }
        case .actualSize: if let v = pdfZoomTarget(model) { v.setScale(1) } else { model.visibleWebTab?.zoom(1.0) }
        case .voiceInput: model.toggleVoice()  // action: voice start
        case .showBoard, .showList:
            model.setHomeView(self == .showBoard ? .board : .list)
            if !model.altitude.isAllProjects { model.zoomOut() }
        }
    }
}

/// The Go menu and the sidebar item in View, generated from `DuoCommand`.
public struct DuoCommands: Commands {
    /// The model the app made the menus with; they act on the key window's (multi-window slice 0).
    let primary: AppModel
    /// The key window's model, else the primary's.
    var model: AppModel { primary.core.keyModel ?? primary }

    public init(model: AppModel) { self.primary = model }

    public var body: some Commands {
        // The standard About panel, with the third-party notices as its credits (DL-176, C-82).
        CommandGroup(replacing: .appInfo) {
            Button("About Duo") { AboutCredits.show() }
        }
        // Until Sparkle (v1.1): ask GitHub for a newer release.
        CommandGroup(after: .appInfo) {
            Button("Check for Updates…") { model.checkForUpdates(userInitiated: true) }
        }
        // File (DL-108, m2): new things, then opening, then saving and closing, then Home.
        CommandGroup(replacing: .newItem) {
            // Multi-window (DL-141, DL-311, board 1 A): at All projects, in a window of its own.
            Button("New Window") { model.core.openWindow() }   // action: window new
                .keyboardShortcut("n", modifiers: [.command, .option])
            Divider()
            item(.newClaudeSession)
            item(.newShell)
            item(.newBrowserTab)
            Divider()
            item(.newMarkdown)
            if DeckFeature.enabled { item(.newDeck) }   // Duo Decks off: absent (DL-307)
            item(.newFolder)
            item(.newTask)
            item(.newProject)
            item(.newProjectFromGitHub)
            Divider()
            item(.openFile)
            item(.focusAddress)
        }
        CommandGroup(replacing: .saveItem) {
            item(.save)
            item(.closeSession)
            item(.closeWindow)
            Divider()
            item(.chooseHome)
            Divider()
            item(.printPage)
        }
        // Format (DL-108, m3), in the system's Format menu so it sits between Edit and View.
        CommandGroup(replacing: .textFormatting) {
            item(.bold)
            item(.italic)
            item(.strikethrough)
            item(.code)
            item(.link)
            Divider()
            // The paragraph styles the formatting bar's Style ⌄ offers (DL-266).
            item(.body)
            Menu("Heading") {
                item(.heading1)
                item(.heading2)
                item(.heading3)
            }
            item(.quote)
            item(.bullet)
            item(.numbered)
            item(.task)
            item(.codeBlock)
            Divider()
            if DeckFeature.enabled { item(.newSlide) }   // enabled only in a deck (DL-295); absent with Decks off (DL-307)
            // Tables (DL-113): edited as Markdown; the bar over a table has the same items.
            Menu("Table") {
                item(.tableInsert)
                Divider()
                item(.tableRowAbove)
                item(.tableRowBelow)
                item(.tableColumnBefore)
                item(.tableColumnAfter)
                Divider()
                item(.tableDeleteRow)
                item(.tableDeleteColumn)
                Divider()
                Menu("Align Column") {
                    item(.tableAlignLeft)
                    item(.tableAlignCenter)
                    item(.tableAlignRight)
                }
            }
            Divider()
            item(.addProperties)
        }
        // The standard text items (Find, Spelling and Grammar, Substitutions, Transformations,
        // Speech) for the editor; Writing Tools joins them where the system supports it.
        TextEditingCommands()
        // Send to Claude (DL-67), ⌘D (DL-79).
        CommandGroup(after: .pasteboard) {
            Divider()
            item(.sendSelection)
            Divider()
            // Voice input (DL-261): named apart from macOS's own Start Dictation…
            Button(model.voiceMenuTitle) { DuoCommand.voiceInput.perform(in: model) }  // action: voice start
                .keyboardShortcut("d", modifiers: [.command, .shift])
                .disabled(!DuoCommand.voiceInput.isEnabled(in: model))
            Divider()
            item(.revertChange)
            item(.revertAllChanges)
            Divider()
            item(.suggestEdits)
            item(.addComment)
            Toggle(DuoCommand.editPage.title, isOn: Binding(get: { model.shownPageEdit != nil }, set: { _ in model.togglePageEdit() }))  // action: html edit
                .keyboardShortcut(DuoCommand.editPage.shortcut)
                .disabled(!DuoCommand.editPage.isEnabled(in: model))
            item(.discardPageEdits)
        }
        // View (DL-108, m2): the items that aren't built (moving between
        // panes) are left out until they work; Enter Full Screen is the system's.
        CommandGroup(after: .sidebar) {
            item(.toggleSidebar)
            // The right pane's toggle (DL-339, ENH-344): it has worked since DL-129 and the menu never got it.
            Button(model.rightCollapsed ? "Show Right Pane" : "Hide Right Pane") { DuoCommand.toggleRightPane.perform(in: model) }  // action: view right
                .keyboardShortcut(DuoCommand.toggleRightPane.shortcut)
            // Split view (DL-277): the showing file's preview beside its source.
            Button(model.showingSplit != nil ? "Close Split View" : DuoCommand.previewInSplitView.title) { DuoCommand.previewInSplitView.perform(in: model) }  // action: split
                .keyboardShortcut(DuoCommand.previewInSplitView.shortcut)
                .disabled(!DuoCommand.previewInSplitView.isEnabled(in: model))
            item(.previousSplitSide)
            item(.nextSplitSide)
            Divider()
            // All projects' middle (DL-142), the same choice as the map header's Board | List.
            item(.showBoard)
            item(.showList)
            Divider()
            // A browser tab's page zoom (DL-124), as Safari's View menu has it.
            item(.zoomIn)
            item(.zoomOut)
            item(.actualSize)
            Divider()
            // Dotfiles in the project's tree (DL-105).
            Toggle("Show Hidden Files", isOn: Binding(get: { model.showHiddenFiles }, set: { model.setShowHiddenFiles($0) }))
            // The document's own mode (DL-167): its text as typed, the live preview off. Remembered per document.
            // The Markdown formatting bar over the editor (DL-266).
            Button(model.formatBarHidden ? "Show Formatting Bar" : "Hide Formatting Bar") { DuoCommand.toggleFormatBar.perform(in: model) }  // action: view format-bar
            // View › Source (⌥⌘U, DL-346): the one way in; the document shows no button or switch for it.
            Toggle(DuoCommand.toggleSource.title, isOn: Binding(get: { model.showingSourceMode }, set: { model.setSourceMode($0) }))  // action: doc mode
                .keyboardShortcut(DuoCommand.toggleSource.shortcut)
                .disabled(!DuoCommand.toggleSource.isEnabled(in: model))
            // The Board's grouping (DL-347), the same choice as its Group popup.
            Picker("Group Projects By", selection: Binding(get: { model.boardGroup }, set: { model.setBoardGroup($0) })) {  // action: view group
                Text("Activity").tag(BoardGroup.activity)
                Text("Folder").tag(BoardGroup.folder)
                Text("None").tag(BoardGroup.none)
            }
            // The folder bands' order (DL-104; the Board's Group replaced its Sort popup, DL-347).
            Picker("Sort Projects By", selection: Binding(get: { model.mapSort }, set: { model.setMapSort($0) })) {
                Text("Recent Activity").tag(MapSort.recent)
                Text("Name").tag(MapSort.name)
            }
            // The List's grouping (DL-341), the same choice as its Group popup.
            Picker("Group Sessions By", selection: Binding(get: { model.listGroup }, set: { model.setListGroup($0) })) {  // action: view list
                Text("Recent").tag(ListGroup.recent)
                Text("Project").tag(ListGroup.project)
            }
            Divider()
            // The system's item, made here: AppKit's own isn't added to a SwiftUI View menu.
            Button(model.fullScreen ? "Exit Full Screen" : "Enter Full Screen") {
                (model.window ?? NSApp.keyWindow)?.toggleFullScreen(nil)
            }
            .keyboardShortcut("f", modifiers: [.command, .control])
        }
        // What's in front of you (DL-108, m1).
        CommandMenu("Project") { ProjectMenuItems(model: model) }
        CommandMenu("Session") { SessionMenuItems(model: model) }
        CommandMenu("Chat") { ChatMenuItems(model: model) }
        CommandMenu("Go") {
            item(.search)
            Divider()
            item(.allProjects)
            item(.goHome)
            Divider()
            item(.nextPane)
            item(.previousPane)
            Divider()
            item(.togglePeek)
            item(.jumpToPeekSelection)
        }
        // Window: tab stepping through the active pane (DL-165), Previous then Next as macOS orders its own.
        CommandGroup(after: .windowArrangement) {
            Divider()
            item(.previousTab)
            item(.nextTab)
        }
        // The window's colour (DL-312, board 4b), above macOS's list of windows (board 9 C, DL-311).
        CommandGroup(before: .windowList) {
            WindowColourMenu(model: model)
            Divider()
        }
        // Help (DL-108, m4); the system adds its search field.
        CommandGroup(replacing: .help) {
            // X1 (DL-348): Getting Started first, the five explainers gathered under Explain, in the order the card teaches them.
            item(.gettingStarted)
            item(.duoGuide)
            item(.watchIntroFilm)
            item(.watchDirectorFilm)
            Divider()
            Menu("Explain") {
                item(.explainProjects)
                item(.explainModes)
                item(.explainTasks)
                item(.explainHome)
                item(.explainDirector)
            }
            Divider()
            item(.duo2Reference)
            item(.whatsNew)
            Divider()
            item(.reportIssue)
        }
    }

    private func item(_ c: DuoCommand) -> some View {
        Button(c.title) { c.perform(in: model) }
            .keyboardShortcut(c.shortcut)
            .disabled(!c.isEnabled(in: model))
    }
}
