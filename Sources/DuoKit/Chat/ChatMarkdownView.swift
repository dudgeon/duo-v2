import AppKit
import SwiftUI

/// Claude's Markdown, drawn (chat-mode-handoff `text`): headings, paragraphs, plain bullets (Geoff
/// rejected pills), numbered lists, code with a copy icon, lightly ruled tables, quotes.
struct ChatMarkdownView: View {
    let blocks: [ChatBlock]
    let streaming: Bool
    var faded = false
    /// The plan card's smaller scale: 13/20 text, 15/22 headings.
    var compact = false
    /// Names this text for the chat's one selection (F-768): a reply's text segment, your message. Without it, each
    /// block is SwiftUI's `Text`, selectable alone.
    var group: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { i, b in
                // An interrupted reply's last paragraph is drawn faded; headings keep their weight.
                ChatBlockView(block: b, caret: streaming && i == blocks.count - 1, faded: faded && i == blocks.count - 1, compact: compact,
                              leaf: ChatSpan.on ? group.map { ChatLeafPlace(group: $0, path: [i]) } : nil)
            }
            if streaming, blocks.isEmpty { ChatCaret() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Where a block sits for the chat's selection, and how its text is copied with others (F-768).
struct ChatLeafPlace {
    var group: String
    var path: [Int]
    var info = ChatLeafInfo()
    /// A nested block's indent when copied (a list inside a list).
    var indent = ""

    func child(_ more: [Int], info: ChatLeafInfo, indent: String? = nil) -> ChatLeafPlace {
        ChatLeafPlace(group: group, path: path + more, info: info, indent: indent ?? self.indent)
    }

    var key: ChatLeafKey { ChatLeafKey(group: group, path: path) }

    /// The same place, copied as code.
    func code(_ language: String?) -> ChatLeafInfo { var i = info; i.kind = .code(language: language); return i }

    /// A table cell's place: the table's path, then its row and column.
    func cell(row: Int, column: Int, header: Bool) -> ChatLeafPlace {
        child([row, column], info: ChatLeafInfo(kind: .cell(row: row, column: column, header: header), container: info.container ?? path))
    }

    /// A list item's block: its marker before the item's first block when copied; nested lists indent.
    func item(ordered: Bool, number: Int, task: Bool?, item: Int, block: Int) -> ChatLeafPlace {
        let marker = ordered ? "\(number)." : task.map { $0 ? "- [x]" : "- [ ]" } ?? "-"
        let follow = indent + String(repeating: " ", count: (ordered ? marker.count : 1) + 1)
        return child([item, block], info: ChatLeafInfo(prefix: block == 0 ? indent + marker + " " : follow, follow: follow, container: info.container ?? path),
                     indent: follow)
    }

    /// A quoted block.
    func quoted(_ k: Int) -> ChatLeafPlace {
        child([k], info: ChatLeafInfo(prefix: indent + "> ", follow: indent + "> ", container: info.container ?? path))
    }
}

/// The streaming caret: 2 × 15, in `text`.
struct ChatCaret: View {
    var body: some View { DuoColor.text.frame(width: 2, height: 15) }
}

struct ChatBlockView: View {
    let block: ChatBlock
    var caret = false
    var faded = false
    var compact = false
    var leaf: ChatLeafPlace? = nil

    var body: some View {
        switch block {
        case .heading(let level, let text):
            inline(text, style: compact ? .chatPlanHeading : level <= 1 ? .chatHeading1 : level == 2 ? .chatHeading : .chatHeading3, faded: false)
                .accessibilityAddTraits(.isHeader)
        case .paragraph(let text):
            inline(text, style: compact ? .body : .chatBody, faded: faded)
        case .list(let ordered, let start, let items):
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.offset) { i, rawItem in
                    let (task, item) = ordered ? (nil, rawItem) : ChatMarkdown.task(rawItem)
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Group {
                            // A task item (`- [ ]`, `- [x]`): the review card's checkbox, in the bullet's place (Q-194 stand-in).
                            if let done = task {
                                Text("\u{200B}").duoText(compact ? .body : .chatBody)
                                    .overlay(ChatChoiceMark(multi: true, on: done))
                                    .accessibilityLabel(done ? "Done" : "Not done")
                            } else {
                                Text(ordered ? "\(start + i)." : "•").duoText(compact ? .body : .chatBody).foregroundStyle(DuoColor.text)
                            }
                        }
                            .frame(width: 22, alignment: ordered ? .trailing : .center)
                            .padding(.trailing, ordered ? 6 : 2)
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(item.enumerated()), id: \.offset) { j, b in
                                ChatBlockView(block: b, caret: caret && i == items.count - 1 && j == item.count - 1, compact: compact,
                                              leaf: leaf?.item(ordered: ordered, number: start + i, task: task, item: i, block: j))
                            }
                        }
                    }
                }
            }
        case .code(let language, let text):
            HStack(alignment: .top, spacing: 10) {
                Group {
                    if let leaf {
                        ChatLeafText(text: ChatLeafStyle.plain(text, style: .mono, color: DuoNSColor.text), plain: text, key: leaf.key,
                                     info: leaf.code(language), measureKey: "code\u{1}" + text)
                            .baseline(.mono)
                    } else {
                        Text(text).duoText(.mono).foregroundStyle(DuoColor.text)
                            .textSelection(.enabled)
                    }
                }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ChatCopyButton(text: text)
            }
            .padding(EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 8))
            .background(RoundedRectangle(cornerRadius: DuoMetric.radiusChatCodeBlock).fill(DuoColor.chatGround))
        case .table(let header, let rows):
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 0) {
                GridRow {
                    ForEach(Array(header.enumerated()), id: \.offset) { c, h in
                        cell(h, row: 0, column: c, header: true).padding(.vertical, 5)
                    }
                }
                DuoColor.selected.frame(height: DuoMetric.borderHairline).gridCellColumns(max(1, header.count))
                ForEach(Array(rows.enumerated()), id: \.offset) { r, row in
                    GridRow {
                        ForEach(0..<header.count, id: \.self) { c in
                            cell(c < row.count ? row[c] : "", row: r + 1, column: c, header: false).padding(.vertical, 5)
                        }
                    }
                    DuoColor.selected.frame(height: DuoMetric.borderHairline).gridCellColumns(max(1, header.count))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .quote(let inner):
            HStack(alignment: .top, spacing: 10) {
                DuoColor.rule.frame(width: 2)
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(inner.enumerated()), id: \.offset) { k, b in ChatBlockView(block: b, leaf: leaf?.quoted(k)).foregroundStyle(DuoColor.text2) }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        case .rule:
            DuoColor.rule.frame(height: DuoMetric.borderHairline)
        }
    }

    /// A paragraph or heading: a block of the chat's one selection, or SwiftUI's `Text` without a place.
    @ViewBuilder func inline(_ text: String, style: DuoTextStyle, faded: Bool) -> some View {
        if let leaf {
            let a = ChatLeafStyle.inline(text, style: style, color: faded ? DuoNSColor.text2 : DuoNSColor.text, caret: caret)
            ChatLeafText(text: a, plain: a.string.replacingOccurrences(of: "\u{FFFC}", with: ""), key: leaf.key, info: leaf.info,
                         measureKey: "\(style)\u{1}\(caret)\u{1}" + text)
                .baseline(style)
        } else {
            ChatInlineText(text: text, style: style, caret: caret, color: faded ? DuoColor.text2 : DuoColor.text)
        }
    }

    /// A table cell: the header in `chip` and `text2`, the rest in `body`.
    @ViewBuilder func cell(_ text: String, row: Int, column: Int, header: Bool) -> some View {
        let style: DuoTextStyle = header ? .chip : .body
        if let leaf {
            let place = leaf.cell(row: row, column: column, header: header)
            let a = ChatLeafStyle.cell(text, style: style, color: header ? DuoNSColor.text2 : DuoNSColor.text)
            ChatLeafText(text: a, plain: a.string, key: place.key, info: place.info, measureKey: "cell\u{1}\(style)\u{1}" + text)
                .baseline(style)
        } else {
            Text(ChatMarkdown.inline(text)).duoText(style).foregroundStyle(header ? DuoColor.text2 : DuoColor.text)
        }
    }
}

/// A paragraph or heading: inline Markdown with inline code and file links in mono, links underlined.
struct ChatInlineText: View {
    let text: String
    let style: DuoTextStyle
    var caret = false
    var color = DuoColor.text

    var body: some View {
        let t = Text(Self.styled(text, style: style))
        Group {
            if caret { Text("\(t)\(Text(Image(systemName: "poweron")).font(.system(size: DuoTextStyle.body.spec.size, weight: .regular)).foregroundStyle(DuoColor.text))") } else { t }
        }
        .duoText(style)
        .foregroundStyle(color)
        .textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
    }

    static func styled(_ text: String, style: DuoTextStyle) -> AttributedString {
        memo.value("\(style)\u{1}" + text) { styledUncached(text, style: style) }
    }

    static let memo = ChatMemo<AttributedString>(limit: 8000)

    static func styledUncached(_ text: String, style: DuoTextStyle) -> AttributedString {
        var a = ChatMarkdown.inline(text)
        let mono = Font(NSFont.monospacedSystemFont(ofSize: DuoTextStyle.chatInlineCode.spec.size, weight: .regular))
        for run in a.runs {
            let r = run.range
            if run.inlinePresentationIntent?.contains(.code) == true {
                a[r].font = mono
                if run.link == nil { a[r].backgroundColor = DuoColor.chatGround }
            }
            if run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true {
                a[r].font = .system(size: style.spec.size, weight: .semibold)
            }
            if run.inlinePresentationIntent?.contains(.emphasized) == true {
                a[r].font = .system(size: style.spec.size, weight: style.spec.weight).italic()
            }
            if let link = run.link {
                a[r].foregroundColor = DuoColor.text
                a[r].underlineStyle = Text.LineStyle(pattern: .solid, color: DuoColor.controlEdge)
                if link.scheme == "duo-file", run.inlinePresentationIntent?.contains(.code) != true { a[r].font = mono }
            }
        }
        return a
    }
}

/// Which code block was just copied (F-756): the button reads a check and "Copied" for 1.5 s (DL-220), then rests.
/// One shared model keyed by the block's text, because a block has no identity of its own and a view has no `@State`.
@MainActor @Observable final class CodeCopyFlash {
    static let shared = CodeCopyFlash()
    private(set) var copied: String?
    private var stamp = Date.distantPast
    var seconds = 1.5

    func isCopied(_ text: String) -> Bool { copied == text }

    /// Copy `text` and show Copied on its button.
    func copy(_ text: String) {
        FileActions.copy(text)
        copied = text
        let mine = Date()
        stamp = mine
        let wait = seconds
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            if let self, self.stamp == mine { self.copied = nil }
        }
    }
}

/// The copy button on a code block. At rest the icon; just clicked, DL-220's check and "Copied" (board `code-copied`: padding 0 8,
/// the 12 icon, 4, the word in `text` 12/16, radius 6, 1 `controlEdge` on `pane`). Chat's block has no board of its own, so the
/// icon-only resting button is a stand-in and the word widens it (Q-605).
struct ChatCopyButton: View {
    let text: String
    var body: some View {
        let copied = CodeCopyFlash.shared.isCopied(text)
        let radius = copied ? DuoMetric.radiusControl : DuoMetric.radiusChatStepBody
        HStack(spacing: 4) {
            Group {
                if copied { CheckMark().stroke(DuoColor.text, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)) }
                else { CopyMark().stroke(DuoColor.text2, style: StrokeStyle(lineWidth: 1.2, lineCap: .round)) }
            }.frame(width: 12, height: 12)
            if copied { Text("Copied").duoText(.chatMeta).foregroundStyle(DuoColor.text).fixedSize() }
        }
        .padding(.horizontal, copied ? 8 : 0)
        .frame(minWidth: 26, minHeight: copied ? 22 : 24)  // the board's button is 22 high
        .background(RoundedRectangle(cornerRadius: radius).fill(DuoColor.pane))
        .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(copied ? DuoColor.controlEdge : DuoColor.rule, lineWidth: DuoMetric.borderHairline))
        .contentShape(Rectangle())
        .onActivate { CodeCopyFlash.shared.copy(text) }  // not an action: copies text already on screen
        .help("Copy")
        .accessibilityLabel(copied ? "Copied" : "Copy")
    }
}

/// Two overlapping rounded squares, 12 × 12 (handoff `text`).
struct CopyMark: Shape {
    func path(in r: CGRect) -> Path {
        let s = r.width / 12
        var p = Path(roundedRect: CGRect(x: 3.5 * s, y: 3.5 * s, width: 7 * s, height: 7 * s), cornerRadius: 1.5 * s)
        p.move(to: .init(x: 8.5 * s, y: 3.5 * s)); p.addLine(to: .init(x: 8.5 * s, y: 2 * s))
        p.addQuadCurve(to: .init(x: 7 * s, y: 0.5 * s), control: .init(x: 8.5 * s, y: 0.5 * s))
        p.addLine(to: .init(x: 2 * s, y: 0.5 * s))
        p.addQuadCurve(to: .init(x: 0.5 * s, y: 2 * s), control: .init(x: 0.5 * s, y: 0.5 * s))
        p.addLine(to: .init(x: 0.5 * s, y: 7 * s))
        p.addQuadCurve(to: .init(x: 2 * s, y: 8.5 * s), control: .init(x: 0.5 * s, y: 8.5 * s))
        p.addLine(to: .init(x: 3.5 * s, y: 8.5 * s))
        return p
    }
}
