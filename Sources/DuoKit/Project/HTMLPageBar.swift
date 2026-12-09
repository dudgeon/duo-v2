import SwiftUI

/// The 24 bar over an HTML page (DL-353; html-edit-handoff/screens/option-a), on the formatting bar's pattern: at rest
/// Select Element, Comment and ✎ Edit; editing, "✎ Editing", then the count, Discard and Save, or Done when nothing
/// has changed. Under 420 the count drops its word.
struct HTMLPageBar: View {
    @Environment(AppModel.self) private var model
    let file: URL

    var body: some View {
        let _ = model.editorRevision
        let _ = model.pickerRevision
        let edit = model.pageEdit(file)
        let e = model.editorShowing(file)
        let conflict = edit != nil && (e?.conflict == true)
        let dirty = edit.map { model.pageHasChanges($0) } ?? false
        GeometryReader { g in
            HStack(spacing: FormatBarLogic.gap) {
                if edit != nil {
                    HStack(spacing: 4) {
                        Image(systemName: "pencil").font(.system(size: FormatBarLogic.symbolSize, weight: .semibold))
                        Text("Editing").duoText(.control).fontWeight(.semibold)
                    }
                    .foregroundStyle(DuoColor.text).fixedSize()
                    .padding(.leading, 4).padding(.trailing, 6)
                    DuoColor.rule.frame(width: DuoMetric.borderHairline, height: FormatBarLogic.separatorHeight).padding(.horizontal, 5)
                }
                glyph("page-select", "viewfinder", help: "Select Element", on: model.htmlViewerIfLoaded?.picking == true) {   // action: html pick
                    if model.htmlViewerIfLoaded?.picking == true { model.htmlViewerIfLoaded?.stopPicking() } else { model.htmlViewer.startPicking() }
                }
                glyph("page-comment", "text.bubble", help: "Add Comment ⌥⌘M", on: model.htmlViewerIfLoaded?.office?.composing != nil) {   // action: comment add
                    model.addPageComment()
                }
                Spacer(minLength: 4)
                if let edit {
                    if dirty || conflict {
                        let n = max(edit.changes, 1)
                        Text(g.size.width < 420 ? "\(n)" : "\(n) change\(n == 1 ? "" : "s")")
                            .duoText(.control).foregroundStyle(DuoColor.text2).fixedSize()
                            .padding(.horizontal, 6)
                            .help("\(n) unsaved change\(n == 1 ? "" : "s")")
                        textControl("page-discard", "Discard", dim: conflict) { model.discardPageEdit(edit) }   // action: html discard
                        filledControl("Save", dim: conflict) { model.savePageEdit(edit, stay: false) }   // action: doc save
                    } else {
                        filledControl("Done", dim: false) { model.finishPageEdit(edit) }   // action: html edit
                    }
                } else {
                    textControl("page-edit", "Edit", symbol: "pencil", help: "Edit Page ⌥⌘E", dim: false) { model.startPageEdit() }   // action: html edit
                }
            }
            .padding(.leading, 10).padding(.trailing, 8)
            .frame(width: g.size.width, height: DuoMetric.formatBarHeight)
        }
        .frame(height: DuoMetric.formatBarHeight)
        .background(DuoColor.pane)
        .overlay(alignment: .bottom) { DuoColor.rule.frame(height: DuoMetric.borderHairline) }
    }

    private func glyph(_ id: String, _ symbol: String, help: String, on: Bool, run: @escaping () -> Void) -> some View {
        let lit = on || model.formatBarHover == id
        return Image(systemName: symbol).font(.system(size: FormatBarLogic.symbolSize))
            // Select Element is the board's corner brackets with a pointer in them.
            .overlay { if symbol == "viewfinder" { Image(systemName: "cursorarrow").font(.system(size: FormatBarLogic.symbolSize * 0.6, weight: .bold)).offset(x: 1, y: 1) } }
            .foregroundStyle(lit ? DuoColor.text : DuoColor.text2)
            .frame(width: FormatBarLogic.glyphWidth, height: FormatBarLogic.controlHeight)
            .background(RoundedRectangle(cornerRadius: FormatBarLogic.glyphRadius).fill(lit ? DuoColor.selected : .clear))
            .contentShape(Rectangle())
            .onHover { model.formatBarHover = $0 ? id : (model.formatBarHover == id ? nil : model.formatBarHover) }
            .onActivate(run)
            .help(help)
            .accessibilityLabel(help)
    }

    private func textControl(_ id: String, _ title: String, symbol: String? = nil, help: String? = nil, dim: Bool, run: @escaping () -> Void) -> some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).font(.system(size: FormatBarLogic.symbolSize)) }
            Text(title).duoText(.control)
        }
        .foregroundStyle(dim ? DuoColor.controlEdge : DuoColor.text).fixedSize()
        .padding(.horizontal, 6)
        .frame(height: FormatBarLogic.controlHeight)
        .background(RoundedRectangle(cornerRadius: FormatBarLogic.glyphRadius).fill(model.formatBarHover == id && !dim ? DuoColor.selected : .clear))
        .contentShape(Rectangle())
        .onHover { model.formatBarHover = $0 ? id : (model.formatBarHover == id ? nil : model.formatBarHover) }
        .onActivate { if !dim { run() } }   // not an action: each caller names its verb
        .help(help ?? title)
        .accessibilityLabel(help ?? title)
    }

    private func filledControl(_ title: String, dim: Bool, run: @escaping () -> Void) -> some View {
        Text(title).duoText(.control).fontWeight(.medium).fixedSize()
            .foregroundStyle(dim ? DuoColor.controlEdge : DuoColor.pane)
            .padding(.horizontal, 9)
            .frame(height: FormatBarLogic.controlHeight)
            .background(RoundedRectangle(cornerRadius: FormatBarLogic.glyphRadius).fill(dim ? DuoColor.selected : DuoColor.text))
            .contentShape(Rectangle())
            .onActivate { if !dim { run() } }   // not an action: each caller names its verb
            .padding(.leading, 2)
            .accessibilityLabel(title)
    }
}

/// An HTML page in the right pane: the notice bar, the conflict bar while it is edited, the page bar, the page and the
/// comment margin beside it.
struct HTMLPagePane: View {
    @Environment(AppModel.self) private var model
    let file: URL
    let root: URL

    var body: some View {
        let _ = model.editorRevision
        let _ = model.pickerRevision
        VStack(spacing: 0) {
            HTMLNoticeBar(notice: model.htmlViewer.notice, action: { model.htmlViewer.noticeAction() })
            if model.pageEdit(file) != nil, model.editorShowing(file) != nil { DocumentStateBar() }
            HTMLPageBar(file: file)
            HTMLPageBody(web: HTMLViewerView(viewer: model.htmlViewer, file: file, root: root))
        }
    }
}

/// The page with its comment margin, as the Word viewer lays them (DL-337).
struct HTMLPageBody<Page: View>: View {
    @Environment(AppModel.self) private var model
    let web: Page

    var body: some View {
        let _ = model.pickerRevision
        let office = model.htmlViewerIfLoaded?.office
        GeometryReader { geo in
            HStack(spacing: 0) {
                web
                if let office, office.margin.reserve > 0 { DuoColor.ground.frame(width: office.margin.reserve) }
            }
            .overlay(alignment: .trailing) {
                if let office, office.margin.width > 0 { PdfMarginHost(margin: office.margin).frame(width: office.margin.width) }
            }
            .onChange(of: geo.size.width, initial: true) { _, w in model.htmlViewerIfLoaded?.paneWidth = w; model.htmlViewerIfLoaded?.office?.paneWidth = w }
        }
    }
}
