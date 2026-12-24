import { DurableObject } from "cloudflare:workers";
import { instructions, tools } from "./tools.js";

// Passes Claude's tool calls to the iPhone that runs Proxy. The phone opens the connection, so nothing can reach it directly.
// Nothing that passes through is stored or logged.
export default {
  fetch(request, env) {
    const { pathname } = new URL(request.url);
    if (pathname === "/phone" || pathname === "/mcp") return env.PHONE.getByName("phone").fetch(request);
    return new Response("Proxy", { status: pathname === "/" ? 200 : 404 });
  },
};

const versions = ["2025-11-25", "2025-06-18", "2025-03-26"];
const failure = (text) => ({ content: [{ type: "text", text }], isError: true });
const offline = "Proxy is not connected. Tell the user to open Proxy on the iPhone and start it. Do not try again before they did.";

export class Phone extends DurableObject {
  calls = new Map();

  constructor(ctx, env) {
    super(ctx, env);
    // Keeps the connection open without waking this object.
    ctx.setWebSocketAutoResponse(new WebSocketRequestResponsePair("ping", "pong"));
  }

  async fetch(request) {
    const phone = new URL(request.url).pathname === "/phone";
    if (!(await this.allowed(request, phone))) return new Response("Unauthorized", { status: 401 });
    if (phone) return this.connect(request);
    if (request.method !== "POST") return new Response(null, { status: 405, headers: { allow: "POST" } });
    const message = await request.json().catch(() => null);
    if (typeof message?.method !== "string") {
      return Response.json({ jsonrpc: "2.0", id: null, error: { code: -32600, message: "Expected one JSON-RPC request" } }, { status: 400 });
    }
    return this.answer(message, request.headers.get("mcp-session-id") ?? "");
  }

  // The first phone that connects owns the relay, so its token never has to be typed anywhere else than in Claude.
  async allowed(request, phone) {
    const token = request.headers.get("authorization")?.match(/^Bearer (\S{43,})$/)?.[1];
    if (!token) return false;
    const hash = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(token))).toHex();
    const owner = this.ctx.storage.kv.get("owner");
    if (!owner && phone) this.ctx.storage.kv.put("owner", hash);
    return owner ? owner === hash : phone;
  }

  // MARK: Phone

  connect(request) {
    if (request.headers.get("upgrade") !== "websocket") return new Response("Expected a WebSocket", { status: 426 });
    for (const old of this.ctx.getWebSockets()) old.close(4000, "Replaced");
    const { 0: client, 1: server } = new WebSocketPair();
    this.ctx.acceptWebSocket(server);
    server.send("hello");
    return new Response(null, { status: 101, webSocket: client });
  }

  webSocketMessage(_, text) {
    const { id, result } = JSON.parse(text);
    this.calls.get(id)?.done(result);
  }

  webSocketClose(phone) {
    for (const call of this.calls.values()) if (call.phone === phone) call.done(failure("The phone lost its connection. Call look to see if it is back."));
  }

  webSocketError(phone) { this.webSocketClose(phone); }

  call(name, input, session) {
    const phone = this.ctx.getWebSockets().find((socket) => socket.readyState === WebSocket.OPEN);
    if (!phone) return failure(offline);
    const id = crypto.randomUUID();
    return new Promise((resolve) => {
      const done = (result) => { clearTimeout(limit); this.calls.delete(id); resolve(result); };
      const limit = setTimeout(() => done(failure("The phone did not answer in time. Call look to see its screen.")), 170_000);
      this.calls.set(id, { phone, done });
      phone.send(JSON.stringify({ id, name, input, session }));
    });
  }

  // MARK: Claude (MCP over Streamable HTTP)

  answer({ id, method, params }, session) {
    if (id === undefined) return new Response(null, { status: 202 });
    const reply = (body, headers) => Response.json({ jsonrpc: "2.0", id, ...body }, { headers });
    switch (method) {
      case "initialize":
        return reply({
          result: {
            protocolVersion: versions.includes(params?.protocolVersion) ? params.protocolVersion : versions[0],
            capabilities: { tools: {} },
            serverInfo: { name: "proxy", title: "Proxy", version: "1.0.0" },
            instructions,
          },
        }, { "mcp-session-id": crypto.randomUUID() }); // tells the phone apart which conversation calls
      case "ping": return reply({ result: {} });
      case "tools/list": return reply({ result: { tools } });
      case "tools/call":
        if (!tools.some((tool) => tool.name === params?.name)) return reply({ error: { code: -32602, message: "Unknown tool" } });
        return this.stream(id, this.call(params.name, params.arguments ?? {}, session));
      default: return reply({ error: { code: -32601, message: "Method not found" } });
    }
  }

  // Waiting for the user takes minutes, and a silent connection would be closed on the way.
  stream(id, result) {
    const { readable, writable } = new TransformStream();
    const writer = writable.getWriter(), encoder = new TextEncoder();
    const send = (text) => writer.write(encoder.encode(text)).catch(() => {});
    const beat = setInterval(() => send(": waiting\n\n"), 10_000);
    Promise.resolve(result).then(async (result) => {
      clearInterval(beat);
      await send(`event: message\ndata: ${JSON.stringify({ jsonrpc: "2.0", id, result })}\n\n`);
      await writer.close().catch(() => {});
    });
    return new Response(readable, { headers: { "content-type": "text/event-stream", "cache-control": "no-store" } });
  }
}
