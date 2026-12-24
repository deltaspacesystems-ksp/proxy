// Runs the relay locally with a made-up phone. usage: npm test
import assert from "node:assert/strict";
import { spawn, execSync } from "node:child_process";
import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { instructions } from "./tools.js";

const port = 8799, base = `http://127.0.0.1:${port}`;
const token = "t".repeat(64), stranger = "s".repeat(64);
const state = mkdtempSync(join(tmpdir(), "relay-"));
const server = spawn(`npx wrangler dev --port ${port} --persist-to "${state}"`, { shell: true, env: { ...process.env, WRANGLER_SEND_METRICS: "false", CI: "1" } });
let log = "";
for (const stream of [server.stdout, server.stderr]) stream.on("data", (text) => { log += text; });
const stop = () => { try { process.platform === "win32" ? execSync(`taskkill /pid ${server.pid} /t /f`, { stdio: "ignore" }) : server.kill(); } catch {} };

const mcp = (method, params, { bearer = token, id = 1, session } = {}) => fetch(`${base}/mcp`, {
  method: "POST",
  headers: { authorization: `Bearer ${bearer}`, "content-type": "application/json", accept: "application/json, text/event-stream", ...(session && { "mcp-session-id": session }) },
  body: JSON.stringify({ jsonrpc: "2.0", id, method, params }),
});
const event = async (response) => JSON.parse((await response.text()).match(/^data: (.*)$/m)[1]).result;
const call = async (name, input, session) => event(await mcp("tools/call", { name, arguments: input }, { session }));

function phone(bearer, onCall = () => {}) {
  const socket = new WebSocket(`ws://127.0.0.1:${port}/phone`, { headers: { authorization: `Bearer ${bearer}` } });
  return new Promise((resolve, reject) => {
    socket.onerror = () => reject(new Error("refused"));
    socket.onmessage = ({ data }) => {
      if (data === "hello") return resolve(socket);
      if (data === "pong") return socket.onpong?.();
      onCall(JSON.parse(data), (id, result) => socket.send(JSON.stringify({ id, result })), socket);
    };
  });
}

try {
  for (let tries = 0; ; tries++) {
    if (await fetch(base).then((r) => r.ok, () => false)) break;
    assert(tries < 120, `wrangler did not start:\n${log}`);
    await new Promise((done) => setTimeout(done, 500));
  }
  assert.equal((await mcp("initialize")).status, 401, "nobody gets in before the phone claimed the relay");
  await assert.rejects(phone("short"), "a guessable token is refused");

  const image = { content: [{ type: "image", mimeType: "image/jpeg", data: "A".repeat(400_000) }], isError: false };
  let seen;
  let line = await phone(token, (request, answer, socket) => {
    seen = request;
    if (request.name === "finish") socket.close(); else answer(request.id, image);
  });
  assert.equal((await mcp("initialize", {}, { bearer: stranger })).status, 401, "another token cannot control the phone");
  await assert.rejects(phone(stranger), "another phone cannot take over");
  assert.equal((await fetch(`${base}/mcp`, { headers: { authorization: `Bearer ${token}` } })).status, 405);

  const hello = await mcp("initialize", { protocolVersion: "2025-06-18" });
  const session = hello.headers.get("mcp-session-id");
  assert.equal((await hello.json()).result.protocolVersion, "2025-06-18");
  assert(session, "every conversation has a name");
  assert(instructions.length < 4096, `Claude Code cuts instructions at 4096 characters, these have ${instructions.length}`);
  const { result } = await (await mcp("tools/list")).json();
  assert.deepEqual(result.tools.map((tool) => tool.name), ["look", "act", "ask_user", "remember", "finish"]);

  assert.deepEqual(await call("look", { region: [0, 0, 9, 9] }, session), image, "a screenshot passes through unchanged");
  assert.deepEqual([seen.name, seen.input, seen.session], ["look", { region: [0, 0, 9, 9] }, session]);
  assert.equal((await (await mcp("tools/call", { name: "nothing" })).json()).error.code, -32602);
  await new Promise((done) => { line.onpong = done; line.send("ping"); });

  assert.match((await call("finish", { answer: "ok" })).content[0].text, /lost its connection/, "a call does not hang when the phone goes away");
  assert.match((await call("look", {})).content[0].text, /not connected/);
  const old = await phone(token);
  line = await phone(token, (request, answer) => answer(request.id, image));
  assert.equal((await call("look", {})).isError, false, "the newest connection of the phone wins");
  old.close(); line.close();
  console.log("Relay OK");
} finally { stop(); }
