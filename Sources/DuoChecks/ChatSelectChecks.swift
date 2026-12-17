import DuoKit
import Foundation

// F-768: one selection across a chat's blocks and turns, copied as clean text. The drag itself is proved in the app by
// scripts/check-chat-select.sh; these check what a selection's parts are copied as.

@MainActor func chatSelectChecks() {
    print("chat mode: a selection across blocks and turns is copied as clean text (F-768)")
    typealias P = ChatSelectionCopy.Part
    func text(_ g: String, _ t: String, start: Bool = true) -> P { P(group: g, info: ChatLeafInfo(), text: t, fromStart: start) }
    func item(_ g: String, _ t: String, marker: String, indent: String = "", list: [Int] = [2], start: Bool = true) -> P {
        P(group: g, info: ChatLeafInfo(prefix: indent + marker + " ", follow: indent + String(repeating: " ", count: marker.count + 1), container: list), text: t, fromStart: start)
    }
    func cell(_ g: String, _ t: String, _ r: Int, _ c: Int) -> P {
        P(group: g, info: ChatLeafInfo(kind: .cell(row: r, column: c, header: r == 0), container: [1]), text: t, fromStart: true)
    }

    check(ChatSelectionCopy.text([text("a", "who confirms", start: false)]) == "who confirms", "inside one block: the text as it is")
    check(ChatSelectionCopy.text([P(group: "a", info: ChatLeafInfo(kind: .code(language: "swift")), text: "let x = 1", fromStart: false)]) == "let x = 1",
          "inside one code block: no fence")
    check(ChatSelectionCopy.text([text("you", "the end of your message", start: false), text("reply", "Claude's first paragraph")])
            == "the end of your message\n\nClaude's first paragraph", "across turns: a blank line between")
    check(ChatSelectionCopy.text([text("a", "Steps:"), item("a", "Keep self-serve.", marker: "1."), item("a", "Route large orders.", marker: "2.")])
            == "Steps:\n\n1. Keep self-serve.\n2. Route large orders.", "a list: its items a line apart, with their numbers")
    check(ChatSelectionCopy.text([item("a", "serve.", marker: "-", start: false), item("a", "Next", marker: "-")]) == "serve.\n- Next",
          "an item copied from its middle gets no marker")
    check(ChatSelectionCopy.text([item("a", "Outer", marker: "-"), item("a", "Inner", marker: "-", indent: "  ")]) == "- Outer\n  - Inner",
          "a nested item is indented")
    check(ChatSelectionCopy.text([item("a", "First line\nsecond line", marker: "1."), item("a", "Two", marker: "2.")])
            == "1. First line\n   second line\n2. Two", "an item's later lines line up under its text")
    check(ChatSelectionCopy.text([cell("a", "Flow", 0, 0), cell("a", "Confirms", 0, 1), cell("a", "Self-serve", 1, 0), cell("a", "Buyer|card", 1, 1)])
            == "| Flow | Confirms |\n| --- | --- |\n| Self-serve | Buyer\\|card |", "a table: Markdown rows, the header ruled, pipes escaped")
    check(ChatSelectionCopy.text([text("a", "See:"), P(group: "a", info: ChatLeafInfo(kind: .code(language: "bash")), text: "swift build\n", fromStart: true), text("a", "Then")])
            == "See:\n\n```bash\nswift build\n```\n\nThen", "code among other blocks is fenced, with its language")
    check(ChatSelectionCopy.text([P(group: "a", info: ChatLeafInfo(prefix: "> ", follow: "> ", container: [3]), text: "quoted\nlines", fromStart: true), text("a", "after")])
            == "> quoted\n> lines\n\nafter", "a quote keeps its marks on every line")
    check(ChatSelectionCopy.text([text("a", "x"), text("b", ""), text("c", "y")]) == "x\n\ny", "empty parts are skipped")
}
