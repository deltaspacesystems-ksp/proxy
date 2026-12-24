// Self-check for the logic that decides what is tapped and which speech is a command. build.sh runs it.
import Foundation

let screen = CGSize(width: 672, height: 1456)

func action(_ json: String) throws -> ComputerAction {
    try ComputerAction(JSONSerialization.jsonObject(with: Data(json.utf8)) as! [String: Any], size: screen)
}

func check(_ condition: Bool, _ what: String) {
    guard condition else { fatalError("FAILED: \(what)") }
}

func rejects(_ json: String) {
    do { _ = try action(json); fatalError("FAILED: accepted \(json)") } catch is ComputerAction.Invalid {} catch { fatalError("\(error)") }
}

check(try action(#"{"action":"tap","at":[336,728]}"#) == .tap(CGPoint(x: 0.5, y: 0.5), count: 1), "tap in the middle")
check(try action(#"{"action":"double_tap","at":[0,0]}"#) == .tap(.zero, count: 2), "double tap in the corner")
check(try action(#"{"action":"home"}"#) == .home, "home")
rejects(#"{"action":"tap","at":[672,10]}"#)
rejects(#"{"action":"tap","at":[-1,10]}"#)
rejects(#"{"action":"tap"}"#)
rejects(#"{"action":"swipe","from":[5,5],"to":[5,5]}"#)
rejects(#"{"action":"mouse_move","at":[1,1]}"#)
rejects("{}")

check(try ComputerAction.region([0.0, 0.0, 336.0, 728.0], size: screen) == CGRect(x: 0, y: 0, width: 0.5, height: 0.5), "region")
for wrong in [[300.0, 0, 100, 728], [0, 0, 673, 10], [0, 0, 10]] {
    check((try? ComputerAction.region(wrong, size: screen)) == nil, "region \(wrong)")
}

// Scrolling down moves the finger up, and never touches the edges.
for (direction, amount, y) in [("down", 3, 728), ("down", 50, 1455), ("up", 50, 0)] {
    guard case let .swipe(from, to) = try action(#"{"action":"scroll","direction":"\#(direction)","amount":\#(amount),"at":[336,\#(y)]}"#)
    else { fatalError("FAILED: scroll is not a swipe") }
    check(direction == "down" ? from.y > to.y : from.y < to.y, "scroll \(direction) direction")
    check([from.y, to.y].allSatisfy { (0.099...0.901).contains($0) }, "scroll \(direction) stays off the edges")
}
rejects(#"{"action":"scroll","direction":"down","amount":0}"#)

check(try action(#"{"action":"type","text":"Aż"}"#) == .type("Aż"), "Polish letters")
check(ComputerAction.keystroke("ż") == ComputerAction.Keystroke(base: "z", option: true), "small Polish letter")
check(ComputerAction.keystroke("Ź") == ComputerAction.Keystroke(base: "X", option: true), "capital Polish letter")
rejects(#"{"action":"type","text":"ok 👍"}"#)
rejects(#"{"action":"type","text":""}"#)

check(try action(#"{"action":"key","key":"Return"}"#) == .key("return", modifiers: [], count: 1), "Return")
check(try action(#"{"action":"key","key":"cmd+a","repeat":2}"#) == .key("a", modifiers: ["command"], count: 2), "shortcut")
rejects(#"{"action":"key","key":"F13"}"#)
rejects(#"{"action":"key","key":"+"}"#)
check(try action(#"{"action":"wait","seconds":300}"#) == .wait(30), "wait is capped")

check(commandAfterName("Proxy, włącz budzik na siódmą") == "Włącz budzik na siódmą", "command after the name")
check(commandAfterName("no i wtedy proksi otwórz mapy.") == "Otwórz mapy", "name as it sounds, speech before it dropped")
check(commandAfterName("Proxy") == "", "only the name")
check(commandAfterName("włącz budzik") == nil, "no name")
check(commandAfterName("aproksymacja funkcji") == nil, "name inside another word")
check(meansStop("dobra, stop!"), "stop")
check(!meansStop("ile jest stopni"), "stop inside another word")

let fire = "https://api.anthropic.com/v1/claude_code/routines/trig_01ABC/fire"
check(claudeTaskURL(fire + "\n")?.absoluteString == fire, "pasted task address")
for wrong in ["https://api.anthropic.com.evil.com/v1/claude_code/routines/a/fire", "https://evil.com/?" + fire, fire + "/../../x", "http" + fire.dropFirst(5)] {
    check(claudeTaskURL(wrong) == nil, "the task token must not go to \(wrong)")
}

let post = "POST /mcp?x=1 HTTP/1.1\r\nHost: a\r\nAUTHORIZATION: Bearer  t \r\nContent-Length: 4\r\n\r\n"
check(try HTTPRequest(Data(post.dropLast(3).utf8)) == nil && HTTPRequest(Data((post + "abc").utf8)) == nil, "waits for the whole request")
let request = try HTTPRequest(Data((post + "abcdef").utf8))!
check(request.method == "POST" && request.path == "/mcp" && request.headers["authorization"] == "Bearer  t" && request.body == Data("abcd".utf8), "request")
for wrong in ["\r\n\r\n", "GET / SMTP\r\n\r\n", "GET / HTTP/1.1\r\nContent-Length: -1\r\n\r\n", "GET / HTTP/1.1\r\nContent-Length: 999999999\r\n\r\n",
              "POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n", String(repeating: "a", count: 20_000)] {
    do { _ = try HTTPRequest(Data(wrong.utf8)); fatalError("FAILED: accepted \(wrong.prefix(60))") } catch is HTTPRequest.Invalid {}
}
print("Self-check OK")
