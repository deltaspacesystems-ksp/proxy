// Passes Claude's tool calls to the iPhone that runs Proxy. The phone opens the connection, so nothing can reach it directly.
// Nothing that passes through is stored or logged. Runs behind nginx, which adds HTTPS (see README.md).
import { createHash, randomUUID } from "node:crypto";
import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { createServer } from "node:http";
import { join } from "node:path";
import { WebSocket, WebSocketServer } from "ws";
import { instructions, tools } from "./tools.js";

const port = Number(process.env.PORT ?? 8787);
const ownerFile = join(process.env.STATE_DIRECTORY ?? import.meta.dirname, "owner");
let owner = existsSync(ownerFile) ? readFileSync(ownerFile, "utf8") : null;

/** The first phone that connects owns the relay, so its token never has to be typed anywhere else than in Claude. */
function allowed(request, isPhone) {
  const token = request.headers.authorization?.match(/^Bearer (\S{43,200})$/)?.[1];
  if (!token) return false;
  const hash = createHash("sha256").update(token).digest("hex");
  if (!owner && isPhone) {
    writeFileSync(ownerFile, hash, { mode: 0o600 });
    owner = hash;
  }
  return owner === hash;
}

// MARK: Phone

let phone = null;
const calls = new Map();
const failure = (text) => ({ content: [{ type: "text", text }], isError: true });

function connect(socket) {
  phone?.close(4000, "Replaced");
  phone = socket;
  socket.on("message", (data) => {
    const text = data.toString();
    if (text === "ping") return socket.send("pong");
    try {
      const { id, result } = JSON.parse(text);
      calls.get(id)?.done(result);
    } catch { socket.close(1003, "Expected JSON"); }
  });
  socket.on("error", () => socket.terminate());
  socket.on("close", () => {
    if (phone === socket) phone = null;
    for (const call of calls.values()) if (call.socket === socket) call.done(failure("The phone lost its connection. Call look to see if it is back."));
  });
  socket.send("hello");
}

function call(name, input, session) {
  if (phone?.readyState !== WebSocket.OPEN) {
    return failure("Proxy is not connected. Tell the user to open Proxy on the iPhone and start it. Do not try again before they did.");
  }
  const id = randomUUID(), socket = phone;
  return new Promise((resolve) => {
    const done = (result) => { clearTimeout(limit); calls.delete(id); resolve(result); };
    const limit = setTimeout(() => done(failure("The phone did not answer in time. Call look to see its screen.")), 170_000);
    calls.set(id, { socket, done });
    socket.send(JSON.stringify({ id, name, input, session }));
  });
}

// MARK: Claude (MCP over Streamable HTTP)

const versions = ["2025-11-25", "2025-06-18", "2025-03-26"];

async function body(request) {
  let text = "";
  for await (const chunk of request.setEncoding("utf8")) if ((text += chunk).length > 1_000_000) return null;
  try { return JSON.parse(text); } catch { return null; }
}

function json(response, status, value, headers) {
  response.writeHead(status, { "content-type": "application/json", ...headers }).end(JSON.stringify(value));
}

async function answer(request, response) {
  const message = await body(request);
  if (typeof message?.method !== "string") {
    return json(response, 400, { jsonrpc: "2.0", id: null, error: { code: -32600, message: "Expected one JSON-RPC request" } });
  }
  const { id, method, params } = message;
  if (id === undefined) return response.writeHead(202).end();
  const reply = (value, headers) => json(response, 200, { jsonrpc: "2.0", id, ...value }, headers);
  switch (method) {
    case "initialize":
      return reply({
        result: {
          protocolVersion: versions.includes(params?.protocolVersion) ? params.protocolVersion : versions[0],
          capabilities: { tools: {} },
          serverInfo: { name: "proxy", title: "Proxy", version: "1.0.0" },
          instructions,
        },
      }, { "mcp-session-id": randomUUID() }); // tells the phone apart which conversation calls
    case "ping": return reply({ result: {} });
    case "tools/list": return reply({ result: { tools } });
    case "tools/call": {
      if (!tools.some((tool) => tool.name === params?.name)) return reply({ error: { code: -32602, message: "Unknown tool" } });
      // Waiting for the user takes minutes, and a silent connection would be closed on the way.
      response.writeHead(200, { "content-type": "text/event-stream", "cache-control": "no-store", "x-accel-buffering": "no" });
      const beat = setInterval(() => response.write(": waiting\n\n"), 10_000);
      const result = await call(params.name, params.arguments ?? {}, request.headers["mcp-session-id"] ?? "");
      clearInterval(beat);
      return response.end(`event: message\ndata: ${JSON.stringify({ jsonrpc: "2.0", id, result })}\n\n`);
    }
    default: return reply({ error: { code: -32601, message: "Method not found" } });
  }
}

const server = createServer((request, response) => {
  if (request.url === "/") return response.end("Proxy");
  if (request.url !== "/mcp") return response.writeHead(404).end();
  if (!allowed(request, false)) return response.writeHead(401).end("Unauthorized");
  if (request.method !== "POST") return response.writeHead(405, { allow: "POST" }).end();
  answer(request, response).catch(() => response.destroy());
});
const sockets = new WebSocketServer({ noServer: true, maxPayload: 16 * 1024 * 1024 });
server.on("upgrade", (request, socket, head) => {
  if (request.url === "/phone" && allowed(request, true)) return sockets.handleUpgrade(request, socket, head, connect);
  socket.end("HTTP/1.1 401 Unauthorized\r\nConnection: close\r\nContent-Length: 0\r\n\r\n");
});
server.listen(port, "127.0.0.1", () => console.log(`Proxy relay on 127.0.0.1:${port}`));
