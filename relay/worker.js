// lordmouse-relay: passes sealed messages between a Mac running LordMouse and the person's phones.
// Everything is encrypted end to end with keys that only the Mac and each phone have, agreed from what's
// in the QR code's #fragment, which browsers never send (see README.md). This Worker can't read any of it,
// keeps nothing, and logs nothing about what passes through.
//
// Someone with a photo of the QR code knows the room, so the Mac and its paired phones prove themselves with a pass that
// isn't in the code. This Worker only compares hashes: a room is named after the hash of its Mac's pass, and the Mac says
// which hashes belong to its paired phones.

const SITE = "https://lordmouse.com";          // the only website allowed to connect as a phone
const MAX = 64 * 1024;                          // biggest message, in characters
const PHONES = 5;                               // paired phones per Mac at once, and as many others, such as a new one asking to pair
const PROVEN = 43;                              // length of a room name that is a hash; the first LordMouse 0.1.0 (build 8) made random ones of 24

const hash = async s => btoa(String.fromCharCode(...new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s)))))
  .replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
const passOf = url => url.searchParams.get("pass") || "";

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
    if (role === "mac" && m[1].length === PROVEN && await hash(passOf(url)) !== m[1]) return new Response("Not this room's Mac.", { status: 403 });
    return env.ROOMS.get(env.ROOMS.idFromName(m[1])).fetch(req);
  },
};

/** One room per pairing code. Holds only open connections, never messages. A phone's connection carries the hash of its pass,
    and the Mac's carries the hashes of its paired phones. Both are gone when the connection closes. */
export class Room {
  constructor(state) {
    this.state = state;
    // Keep-alives are answered without waking the room.
    this.state.setWebSocketAutoResponse(new WebSocketRequestResponsePair("ping", "pong"));
  }

  async fetch(req) {
    const url = new URL(req.url), role = url.searchParams.get("role"), mine = role === "phone" ? await hash(passOf(url)) : null;
    if (role === "mac") for (const old of this.state.getWebSockets("mac")) { old.serializeAttachment(null); old.close(4000, "A newer connection from the Mac took over."); }
    else {
      // Paired phones and everyone else each have their own places, so strangers can't take a paired phone's.
      const list = this.state.getWebSockets("mac").flatMap(w => w.deserializeAttachment() ?? []), paired = h => list.includes(h);
      const same = this.state.getWebSockets("phone").filter(w => paired(w.deserializeAttachment()) === paired(mine));
      if (same.length >= PHONES) return new Response("Too many phones at once.", { status: 429 });
    }
    const [client, server] = Object.values(new WebSocketPair());
    this.state.acceptWebSocket(server, [role]);
    server.serializeAttachment(mine);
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
    if (role === "mac" && msg.startsWith('{"phones":')) {        // for this Worker, not for the phones
      let list; try { list = JSON.parse(msg).phones; } catch {}
      if (Array.isArray(list)) ws.serializeAttachment(list.filter(h => typeof h === "string" && h.length === PROVEN).slice(-50));
      return;
    }
    const to = this.state.getWebSockets(role === "mac" ? "phone" : "mac");
    if (role === "phone" && to.length === 0) { ws.send(JSON.stringify({ relay: "mac-offline" })); return; }
    for (const s of to) try { s.send(msg); } catch {}
  }

  async webSocketClose(ws, code, reason) {
    const role = this.state.getTags(ws)[0];
    try { ws.close(code === 1005 || code === 1006 ? 1000 : code, reason); } catch {}
    const another = this.state.getWebSockets("mac").some(w => w !== ws && w.readyState === 1);      // it took over from this one
    if (role === "mac" && !another) for (const p of this.state.getWebSockets("phone")) try { p.send(JSON.stringify({ relay: "mac-offline" })); } catch {}
  }

  async webSocketError(ws) { try { ws.close(1011, "Error"); } catch {} }
}
