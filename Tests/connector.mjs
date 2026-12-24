// Talks to build/server the way Claude does. build.sh runs it.
import assert from "node:assert/strict";

const base = "http://127.0.0.1:48787", token = "t".repeat(64);
const mcp = (method, params, { bearer = token, id = 1, session, silent } = {}) => fetch(`${base}/mcp`, {
  method: "POST",
  headers: { authorization: `Bearer ${bearer}`, "content-type": "application/json", accept: "application/json, text/event-stream", ...(session && { "mcp-session-id": session }) },
  body: JSON.stringify({ jsonrpc: "2.0", ...(!silent && { id }), method, params }),
});
const event = async (response) => JSON.parse((await response.text()).match(/^data: (.*)$/m)[1]);
const call = async (name, input, session) => (await event(await mcp("tools/call", { name, arguments: input }, { session }))).result;

for (let tries = 0; !(await fetch(base).then(async (r) => (await r.text()) === "Proxy", () => false)); tries++) {
  assert(tries < 100, "the server did not start");
  await new Promise((done) => setTimeout(done, 200));
}
assert.equal((await fetch(`${base}/secret`)).status, 404);
assert.equal((await fetch(`${base}/mcp`, { method: "POST", body: "{}" })).status, 401);
for (const bearer of ["", "t", "s".repeat(64), token + "t"]) assert.equal((await mcp("tools/list", {}, { bearer })).status, 401, "a wrong token gets nothing");
assert.equal((await fetch(`${base}/mcp`, { headers: { authorization: `Bearer ${token}` } })).status, 405);
assert.equal((await fetch(`${base}/mcp`, { method: "POST", headers: { authorization: `Bearer ${token}` }, body: "no" })).status, 400);

const hello = await mcp("initialize", { protocolVersion: "2025-06-18" }, { id: "first" });
const session = hello.headers.get("mcp-session-id"), greeting = await hello.json();
assert.equal(greeting.id, "first");
assert.equal(greeting.result.protocolVersion, "2025-06-18");
assert(greeting.result.instructions.length < 4096, "Claude Code cuts instructions at 4096 characters");
assert(session, "every conversation has a name");
assert.equal((await mcp("notifications/initialized", {}, { silent: true })).status, 202, "a notification gets no answer");
const { result } = await (await mcp("tools/list")).json();
assert.deepEqual(result.tools.map((tool) => tool.name), ["look", "act", "ask_user", "remember", "finish"]);
assert(result.tools.every((tool) => tool._meta["anthropic/alwaysLoad"] && tool.inputSchema.type === "object"));

const look = await call("look", {});
assert.equal(look.content[0].data.length, 400_000, "a screenshot arrives whole");
assert.equal(look.isError, false);
const two = await Promise.all(["raz", "ż"].map((note) => call("act", { note }, session)));
assert.deepEqual(two.map((r) => r.content[0].text), ["raz", "ż"].map((note) => `1 at once, ${session}, ${note}`), "one call at a time");
assert.equal((await (await mcp("tools/call", { name: "nothing" })).json()).error.code, -32602);
assert.equal((await (await mcp("nothing")).json()).error.code, -32601);

const slow = await (await mcp("tools/call", { name: "ask_user", arguments: {} })).text();
assert(slow.startsWith(": waiting\n\n") && slow.includes('"isError":true'), "a long wait keeps the connection alive");
console.log("Connector OK");
