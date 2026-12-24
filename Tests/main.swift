// Self-check for the logic that decides what is tapped and which speech is a command. build.sh runs it.
import Foundation

let screen = CGSize(width: 672, height: 1456)

func action(_ name: String, _ json: String = "{}") throws -> ComputerAction {
    let input = try JSONSerialization.jsonObject(with: Data(json.utf8)) as! [String: Any]
    return try ComputerAction(name: name, input: input, size: screen)
}

func check(_ condition: Bool, _ what: String) {
    guard condition else { fatalError("FAILED: \(what)") }
}

func rejects(_ name: String, _ json: String = "{}") {
    do { _ = try action(name, json); fatalError("FAILED: accepted \(name) \(json)") } catch is ComputerAction.Invalid {} catch { fatalError("\(error)") }
}

check(try action("left_click", #"{"coordinate":[336,728]}"#) == .tap(CGPoint(x: 0.5, y: 0.5), count: 1), "tap in the middle")
check(try action("double_click", #"{"coordinate":[0,0]}"#) == .tap(.zero, count: 2), "double tap in the corner")
check(try action("zoom", #"{"region":[0,0,336,728]}"#) == .zoom(CGRect(x: 0, y: 0, width: 0.5, height: 0.5)), "zoom")
rejects("left_click", #"{"coordinate":[672,10]}"#)
rejects("left_click", #"{"coordinate":[-1,10]}"#)
rejects("left_click", #"{"coordinate":[10,10],"text":"shift"}"#)
rejects("left_click")
rejects("zoom", #"{"region":[300,0,100,728]}"#)
rejects("mouse_move", #"{"coordinate":[1,1]}"#)

// Scrolling down moves the finger up, and never touches the edges.
for (direction, amount, y) in [("down", 3, 728), ("down", 50, 1455), ("up", 50, 0)] {
    guard case let .swipe(from, to) = try action("scroll", #"{"scroll_direction":"\#(direction)","scroll_amount":\#(amount),"coordinate":[336,\#(y)]}"#)
    else { fatalError("FAILED: scroll is not a swipe") }
    check(direction == "down" ? from.y > to.y : from.y < to.y, "scroll \(direction) direction")
    check([from.y, to.y].allSatisfy { (0.099...0.901).contains($0) }, "scroll \(direction) stays off the edges")
}
rejects("scroll", #"{"scroll_direction":"down","scroll_amount":0}"#)

check(try action("type", #"{"text":"Aż"}"#) == .type("Aż"), "Polish letters")
check(ComputerAction.keystroke("ż") == ComputerAction.Keystroke(base: "z", option: true), "small Polish letter")
check(ComputerAction.keystroke("Ź") == ComputerAction.Keystroke(base: "X", option: true), "capital Polish letter")
rejects("type", #"{"text":"ok 👍"}"#)
rejects("type", #"{"text":""}"#)

check(try action("key", #"{"text":"Home"}"#) == .home, "Home")
check(try action("key", #"{"text":"Return"}"#) == .key("return", modifiers: [], count: 1), "Return")
check(try action("key", #"{"text":"cmd+a","repeat":2}"#) == .key("a", modifiers: ["command"], count: 2), "shortcut")
rejects("key", #"{"text":"F13"}"#)
rejects("key", #"{"text":"+"}"#)
check(try action("wait", #"{"duration":300}"#) == .wait(30), "wait is capped")

check(commandAfterName("Proxy, włącz budzik na siódmą") == "Włącz budzik na siódmą", "command after the name")
check(commandAfterName("no i wtedy proksi otwórz mapy.") == "Otwórz mapy", "name as it sounds, speech before it dropped")
check(commandAfterName("Proxy") == "", "only the name")
check(commandAfterName("włącz budzik") == nil, "no name")
check(commandAfterName("aproksymacja funkcji") == nil, "name inside another word")
print("Self-check OK")
