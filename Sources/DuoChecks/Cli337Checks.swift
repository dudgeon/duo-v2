import DuoKit
import Foundation

// F-765: Claude Code 2.1.337 against chat mode's screen reader. The screens are the real TUI on the chat spike's mock
// API (scratch config): `Spikes/chat-mode/screens/tour-2.1.337` (the dialog tour with `--permission-mode default`) and
// `cli-2.1.337` (`scenario-337.json`, `scenario-337b.json`). `DUO_CHECKS=cli337` runs these alone.
@MainActor func cli337Checks() throws {
    print("Claude Code 2.1.337: the dialog tour (F-765)")
    func tour(_ n: String) -> ChatScreen { ChatScreenReader.read(spikeScreen("tour-2.1.337/\(n).txt"), cols: 100) }
    func more(_ n: String, cols: Int = 100) -> ChatScreen { ChatScreenReader.read(spikeScreen("cli-2.1.337/\(n).txt"), cols: cols) }
    let idle = tour("01-markdown")
    check(idle.kind == .idle && idle.input == "" && idle.mode == .manual, "idle, empty input, manual mode (\(idle.kind))")
    let bash = tour("02-bash-permission")
    check(bash.kind == .permission && bash.title == "Do you want to proceed?" && bash.kindLabel == "Bash command"
          && bash.options.map(\.n) == [1, 2, 3, 4] && bash.options.last?.label == "No" && ChatScreenReader.wellFormed(bash), "a Bash permission (\(bash.kind) \(bash.options.map(\.label)))")
    let edit = tour("03-edit-permission")
    check(edit.kind == .permission && edit.options.count == 3 && edit.options.last?.label == "No" && ChatScreenReader.wellFormed(edit), "an edit permission (\(edit.options.map(\.label)))")
    let plan = tour("09-plan")
    check(plan.kind == .plan && plan.options.count == 3 && plan.options[2].label == "Tell Claude what to change" && ChatScreenReader.wellFormed(plan),
          "plan approval, with the shorter 'Would you like to proceed?' (\(plan.kind) \(plan.options.map(\.label)))")
    check(tour("04-question").kind == .question && tour("05-multi").kind == .question, "questions")
    let review = tour("06-review")
    check(review.kind == .questionReview && review.options.map(\.label) == ["Submit answers", "Cancel"] && review.answers?.contains("After the beta") == true
          && review.answers?.contains("Submit answers") == false && ChatScreenReader.wellFormed(review), "the review page, without 'Ready to submit your answers?' (\(review.kind) \(review.options.map(\.label)))")
    check(tour("08-plan-mode").mode == .plan && tour("10-streaming").kind == .busy, "plan mode; a streaming reply is busy")
    check(tour("11-interrupted").interrupted, "'∷ Interrupted' (the new notice mark) still reads interrupted")
    print("2.1.337: /model and /effort draw a new footer (\"… · Enter to save · Esc to cancel\")")
    for s in [tour("12-unknown-model-picker"), more("model")] {
        check(s.kind == .picker && s.picker?.kind == .model && s.picker?.rows.count == 5 && s.picker?.rows.last?.name == "Haiku" && s.picker?.rows.last?.selected == true
              && ChatScreenReader.wellFormed(s), "/model is a picker (\(s.kind), \(s.picker?.rows.map(\.name) ?? []))")
    }
    let effort = more("effort")
    check(effort.kind == .picker && effort.picker?.kind == .effort && effort.picker?.levels == ["low", "medium", "high", "xhigh", "max"]
          && effort.picker?.level == 1 && effort.picker?.sessionOnly == true && ChatScreenReader.wellFormed(effort),
          "/effort is a picker at medium, with 'this session only' (\(effort.kind), \(String(describing: effort.picker?.level)))")
    let confirm = more("switch-model")
    check(confirm.kind == .picker && confirm.picker?.kind == .confirm && confirm.picker?.rows.count == 2 && ChatScreenReader.wellFormed(confirm), "'Switch model?' (\(confirm.kind))")
    print("2.1.337: the retry line says \"retrying\", lower case")
    let retry = tour("13-retrying")
    check(retry.kind == .busy && retry.status?.contains("retrying in") == true, "busy, with its status (\(retry.kind) \(retry.status ?? "-"))")
    // A pane whose footer has no room for `esc to interrupt` has only the spinner line to say it's busy (F-539).
    let cut = spikeScreen("cli-2.1.337/retrying-48.txt").replacingOccurrences(of: "· esc to interrupt", with: "· esc …")
    let narrow = ChatScreenReader.read(cut, cols: 48)
    check(narrow.kind == .busy, "48 columns, footer cut: still busy while retrying (\(narrow.kind) \(narrow.status ?? "-"))")
    check(ChatScreen.isRetry(retry.status) && ChatScreen.isRetry("✻ 529 Overloaded · Retrying in 2s") && !ChatScreen.isRetry("✻ Cooked for 2s"),
          "chat shows the retry line itself under the feed, either case")
    print("2.1.337: the other screens")
    check(more("failed").kind == .idle && more("failed").input == "", "after a failed request (∷ API Error): idle, empty input")
    check(more("slash-menu").commands.first?.name == "/add-dir", "the / menu (\(more("slash-menu").commands.map(\.name)))")
    let btw = more("btw")
    check(btw.kind == .side && btw.side?.question == "what is this folder" && btw.side?.canCopy == true && btw.side?.canFork == true
          && btw.side?.answer.hasPrefix("Results\n\nHere is bold") == true, "/btw's panel, indented by two (\(btw.kind) \(btw.side?.answer.prefix(30) ?? "-"))")
    let preview = more("ask-preview")
    check(preview.kind == .question && preview.preview && preview.options.count == 3, "a question with previews (\(preview.kind))")
    let four = more("ask-four")
    check(four.kind == .question && four.tabs.count >= 4 && ChatScreenReader.wellFormed(four), "four tabbed questions (\(four.tabs.map(\.label)))")
    check(more("ask-other").other?.value == "my own", "the free-text row, typed (\(more("ask-other").other?.value ?? "-"))")
    let other = more("other-repo")
    check(other.kind == .permission && other.options.count == 4, "git in another repository asks (\(other.kind))")
    let trust = more("trust-hooks")
    check(trust.kind == .trust && ChatScreenReader.samePath(trust.title ?? "", "/private/tmp/cs337-extra/scratch/ws") && ChatScreenReader.wellFormed(trust),
          "the longer trust prompt (hooks, permissions, .mcp.json): folder and both choices (\(trust.kind) \(trust.title ?? "-"))")
    let narrowBash = more("bash-48", cols: 48), narrowAsk = more("ask-48", cols: 48)
    check(narrowBash.kind == .permission && narrowBash.options.map(\.n) == [1, 2, 3, 4] && narrowAsk.kind == .question && narrowAsk.options.count == 3,
          "48 columns: a permission and a question (\(narrowBash.kind) \(narrowAsk.kind))")
}
