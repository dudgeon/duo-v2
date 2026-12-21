import DuoKit
import Foundation

// F-769: Claude Code 2.1.353 against chat mode's screen reader. Screens are the real TUI on the chat spike's mock API
// (scratch config): `Spikes/chat-mode/screens/tour-2.1.353` and `cli-2.1.353`. `DUO_CHECKS=cli353` runs these alone.
// 2.1.340+ lower-cases every dialog key hint, drops previews and "Chat about this", and redraws the question tabs.
@MainActor func cli353Checks() throws {
    print("Claude Code 2.1.353: the dialog tour (F-769)")
    func tour(_ n: String) -> ChatScreen { ChatScreenReader.read(spikeScreen("tour-2.1.353/\(n).txt"), cols: 100) }
    func more(_ n: String, cols: Int = 100) -> ChatScreen { ChatScreenReader.read(spikeScreen("cli-2.1.353/\(n).txt"), cols: cols) }
    let idle = tour("01-markdown")
    check(idle.kind == .idle && idle.input == "" && idle.mode == .manual, "idle, empty input, manual mode (\(idle.kind))")
    let bash = tour("02-bash-permission")
    check(bash.kind == .permission && bash.options.map(\.n) == [1, 2, 3, 4] && bash.options.last?.label == "No" && ChatScreenReader.wellFormed(bash), "a Bash permission (\(bash.kind) \(bash.options.map(\.label)))")
    let edit = tour("03-edit-permission")
    check(edit.kind == .permission && edit.options.count == 3 && edit.amend && ChatScreenReader.wellFormed(edit), "an edit permission, 'tab to amend' (\(edit.kind) \(edit.amend))")
    let plan = tour("09-plan")
    check(plan.kind == .plan && plan.options.count == 3 && ChatScreenReader.wellFormed(plan), "plan approval (\(plan.kind) \(plan.options.map(\.label)))")
    let q = tour("04-question"), multi = tour("05-multi")
    check(q.kind == .question && q.question == "Which colour should the button be?" && q.options.map(\.label) == ["Blue", "Green", "Grey"] && q.other != nil && ChatScreenReader.wellFormed(q),
          "a question: header, no ☐ strip, lower-case footer (\(q.kind) \(q.question ?? "-") \(q.options.map(\.label)))")
    check(multi.kind == .question && multi.multi && multi.tabs.map(\.label) == ["Platforms", "Timing", "Submit"] && multi.options.count == 3 && ChatScreenReader.wellFormed(multi),
          "a multi-select with tabs (\(multi.kind) \(multi.tabs.map(\.label)) \(multi.options.count))")
    let review = tour("06-review")
    check(review.kind == .questionReview && review.options.map(\.label) == ["Submit answers", "Cancel"] && review.answers?.contains("After the beta") == true
          && review.answers?.contains("Submit answers") == false && ChatScreenReader.wellFormed(review), "the review page, no title (\(review.kind) \(review.options.map(\.label)))")
    check(tour("08-plan-mode").mode == .plan && tour("10-streaming").kind == .busy, "plan mode; a streaming reply is busy")
    check(tour("11-interrupted").interrupted, "'∷ Interrupted' reads interrupted")
    for s in [tour("12-unknown-model-picker"), more("model")] {
        check(s.kind == .picker && s.picker?.kind == .model && s.picker?.rows.count == 5 && s.picker?.rows.last?.selected == true && ChatScreenReader.wellFormed(s), "/model is a picker (\(s.kind))")
    }
    let effort = more("effort")
    check(effort.kind == .picker && effort.picker?.kind == .effort && effort.picker?.level == 1 && effort.picker?.sessionOnly == true && ChatScreenReader.wellFormed(effort), "/effort is a picker (\(effort.kind))")
    let confirm = more("switch-model")
    check(confirm.kind == .picker && confirm.picker?.kind == .confirm && confirm.picker?.rows.count == 2 && ChatScreenReader.wellFormed(confirm), "'Switch model?' (\(confirm.kind))")
    let retry = tour("13-retrying")
    check(retry.kind == .busy && retry.status?.contains("retrying in") == true, "busy while retrying (\(retry.kind))")
    check(more("slash-menu").commands.first?.name == "/add-dir", "the / menu")
    let btw = more("btw")
    check(btw.kind == .side && btw.side?.canCopy == true && btw.side?.canFork == true, "/btw's panel, lower-case footer (\(btw.kind))")
    let four = more("ask-four")
    check(four.kind == .question && four.tabs.count >= 5 && four.options.count == 3 && ChatScreenReader.wellFormed(four), "four tabbed questions (\(four.rows.map { "\($0.kind):\($0.label)" }))")
    let odd = more("ask-odd")
    check(odd.kind == .question && odd.other != nil && odd.options.count == 3, "single question, odd rows (\(odd.rows.map { "\($0.kind):\($0.label)" }))")
    check(more("ask-other").other?.value == "my own", "the free-text row, typed, footer 'enter to submit' (\(more("ask-other").rows.map { "\($0.kind):\($0.label)" }))")
    // A multi-select with the cursor on its free-text row says "enter to confirm" (the live run, F-769).
    let confirmFoot = ChatScreenReader.read(spikeScreen("cli-2.1.353/ask-other.txt").replacingOccurrences(of: "enter to submit", with: "enter to confirm"), cols: 100)
    check(confirmFoot.kind == .question && confirmFoot.other != nil, "footer 'enter to confirm' still a question (\(confirmFoot.kind))")
    let other = more("other-repo")
    check(other.kind == .permission && other.options.count == 4 && other.amend, "git in another repository asks (\(other.kind))")
    let trust = more("trust")
    check(trust.kind == .trust && ChatScreenReader.wellFormed(trust), "the redrawn folder trust prompt, 'Trust this folder?' and 'No, exit' first (\(trust.kind))")
}
