// lordmouse-relay: passes sealed messages between a Mac running LordMouse and the person's phones.
// Everything is encrypted end to end with keys that only the Mac and each phone have, agreed from what's
// in the QR code's #fragment, which browsers never send (see README.md). This Worker can't read any of it,
// keeps nothing, and logs nothing about what passes through.

const SITE = "https://lordmouse.com";          // the only website allowed to connect as a phone
const MAX = 64 * 1024;                          // biggest message, in characters
const PHONES = 5;                               // phones per Mac at once

export default {
  async fetch(req, env) {
    const url = new URL(req.url);
    if (url.pathname === "/relay/health") return new Response('{"ok":true}', { headers: { "content-type": "application/json", "cache-control": "no-store" } });
    const m = url.pathname.match(/^\/relay\/([A-Za-z0-9_-]{22,64})$/);
    if (!m) return new Response("Not found", { status: 404 });
    if ((req.headers.get("upgrade") || "").toLowerCase() !== "websocket") return new Response("This address only takes WebSocket connections.", { status: 426 });
    const role = url.searchParams.get("role");
    if (role !== "mac" && role !== "phone") return new Response("Say role=mac or role=phone.", { status: 400 });
    // Browsers always send Origin, so no other website can use the relay. The iPhone app sends none.
    const origin = req.headers.get("origin");
    if (role === "phone" && origin !== null && origin !== SITE) return new Response("Not allowed.", { status: 403 });
    return env.ROOMS.get(env.ROOMS.idFromName(m[1])).fetch(req);
  },
};

/** One room per pairing code. Holds only open connections, never messages. */
export class Room {
  constructor(state) {
    this.state = state;
    // Keep-alives are answered without waking the room.
    this.state.setWebSocketAutoResponse(new WebSocketRequestResponsePair("ping", "pong"));
  }

  async fetch(req) {
    const role = new URL(req.url).searchParams.get("role");
    if (role === "mac") for (const old of this.state.getWebSockets("mac")) old.close(4000, "A newer connection from the Mac took over.");
    if (role === "phone" && this.state.getWebSockets("phone").length >= PHONES) return new Response("Too many phones at once.", { status: 429 });
    const [client, server] = Object.values(new WebSocketPair());
    this.state.acceptWebSocket(server, [role]);
    if (role === "phone") server.send(JSON.stringify({ relay: this.state.getWebSockets("mac").length ? "mac-online" : "mac-offline" }));
    else {
      server.send(JSON.stringify({ relay: "ready" }));
      for (const p of this.state.getWebSockets("phone")) try { p.send(JSON.stringify({ relay: "mac-online" })); } catch {}
    }
    return new Response(null, { status: 101, webSocket: client });
  }

  async webSocketMessage(ws, msg) {
    if (typeof msg !== "string" || msg.length > MAX) { ws.close(1009, "Messages must be text, at most 64 KB."); return; }
    const role = this.state.getTags(ws)[0];
    const to = this.state.getWebSockets(role === "mac" ? "phone" : "mac");
    if (role === "phone" && to.length === 0) { ws.send(JSON.stringify({ relay: "mac-offline" })); return; }
    for (const s of to) try { s.send(msg); } catch {}
  }

  async webSocketClose(ws, code, reason) {
    const role = this.state.getTags(ws)[0];
    try { ws.close(code === 1005 || code === 1006 ? 1000 : code, reason); } catch {}
    if (role === "mac") for (const p of this.state.getWebSockets("phone")) try { p.send(JSON.stringify({ relay: "mac-offline" })); } catch {}
  }

  async webSocketError(ws) { try { ws.close(1011, "Error"); } catch {} }
}
