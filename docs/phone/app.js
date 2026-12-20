// LordMouse Remote. Talks to LordMouse on your Mac through the relay at lordmouse.com.
// Everything is sealed here before it leaves the phone; see relay/README.md.
// The sealing steps match Sources/LordMouseCore/Relay.swift exactly.
"use strict";

const $ = id => document.getElementById(id);
const te = new TextEncoder(), td = new TextDecoder();
const b64 = buf => btoa(String.fromCharCode(...new Uint8Array(buf))).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
const unb64 = s => { s = s.replace(/-/g, "+").replace(/_/g, "/"); while (s.length % 4) s += "="; return Uint8Array.from(atob(s), c => c.charCodeAt(0)); };
const local = ["localhost", "127.0.0.1"].includes(location.hostname);
const RELAY = (local && new URLSearchParams(location.search).get("relay")) || "wss://lordmouse.com/relay/";

let pairing = null;          // {room, k, m, n} from the QR code
let me = null;               // {id, name, jwk, pub}
let roomKey = null, myKey = null;
let ws = null, retry = 1, sentAt = 0, newest = 0, pinger = null, ready = false;
let question = null;

// ---------- keeping the pairing on this phone only ----------

function readFragment() {
  if (!location.hash || location.hash.length < 10) return;
  const q = new URLSearchParams(location.hash.slice(1));
  const p = { r: q.get("r"), k: q.get("k"), m: q.get("m"), n: q.get("n") || "your Mac" };
  // Remove the code from the address bar and history straight away.
  history.replaceState(null, "", location.pathname + location.search);
  if (!p.r || !p.k || !p.m || unb64(p.k).length !== 32 || unb64(p.m).length !== 65) return;
  const old = JSON.parse(localStorage.getItem("lm.pairing") || "null");
  if (old && old.r !== p.r) localStorage.removeItem("lm.me");     // a new Mac or a new code: start fresh
  localStorage.setItem("lm.pairing", JSON.stringify(p));
}

function guessName() {
  const ua = navigator.userAgent;
  if (/iPad/.test(ua) || (/Macintosh/.test(ua) && navigator.maxTouchPoints > 1)) return "iPad";
  if (/iPhone/.test(ua)) return "iPhone";
  if (/Android/.test(ua)) return /Mobile/.test(ua) ? "Android phone" : "Android tablet";
  return "Phone";
}

async function identity() {
  const saved = JSON.parse(localStorage.getItem("lm.me") || "null");
  if (saved) return saved;
  const pair = await crypto.subtle.generateKey({ name: "ECDH", namedCurve: "P-256" }, true, ["deriveBits"]);
  const m = {
    id: b64(crypto.getRandomValues(new Uint8Array(16))),
    name: guessName(),
    jwk: await crypto.subtle.exportKey("jwk", pair.privateKey),
    pub: b64(await crypto.subtle.exportKey("raw", pair.publicKey)),
  };
  localStorage.setItem("lm.me", JSON.stringify(m));
  return m;
}

async function keys() {
  roomKey = await crypto.subtle.importKey("raw", unb64(pairing.k), "AES-GCM", false, ["encrypt", "decrypt"]);
  const priv = await crypto.subtle.importKey("jwk", me.jwk, { name: "ECDH", namedCurve: "P-256" }, false, ["deriveBits"]);
  const mac = await crypto.subtle.importKey("raw", unb64(pairing.m), { name: "ECDH", namedCurve: "P-256" }, false, []);
  const shared = await crypto.subtle.deriveBits({ name: "ECDH", public: mac }, priv, 256);
  const hk = await crypto.subtle.importKey("raw", shared, "HKDF", false, ["deriveKey"]);
  myKey = await crypto.subtle.deriveKey(
    { name: "HKDF", hash: "SHA-256", salt: te.encode(pairing.r), info: te.encode("lordmouse/1 device " + me.id) },
    hk, { name: "AES-GCM", length: 256 }, false, ["encrypt", "decrypt"]);
}

// ---------- sealing ----------

const aad = (dir, id) => te.encode(`lordmouse/1|${pairing.r}|${dir}|${id}`);

async function seal(obj, key, extra) {
  const n = crypto.getRandomValues(new Uint8Array(12));
  const c = await crypto.subtle.encrypt({ name: "AES-GCM", iv: n, additionalData: extra }, key, te.encode(JSON.stringify(obj)));
  return { v: 1, n: b64(n), c: b64(c) };
}
async function open(o, key, extra) {
  try {
    const plain = await crypto.subtle.decrypt({ name: "AES-GCM", iv: unb64(o.n), additionalData: extra }, key, unb64(o.c));
    return JSON.parse(td.decode(plain));
  } catch { return null; }
}
const stamp = () => (sentAt = Math.max(Date.now(), sentAt + 1));

async function hello() {
  if (!ws || ws.readyState !== 1) return;
  const box = await seal({ device: me.id, name: me.name, pub: me.pub, ts: stamp() }, roomKey, aad("hello", ""));
  box.h = 1;
  ws.send(JSON.stringify(box));
}
async function send(obj) {
  if (!ws || ws.readyState !== 1) { show("offline"); return false; }
  const box = await seal({ ...obj, device: me.id, ts: stamp() }, myKey, aad("p2m", me.id));
  box.d = me.id;
  ws.send(JSON.stringify(box));
  return true;
}

// ---------- connection ----------

function connect() {
  ws = new WebSocket(RELAY + pairing.r + "?role=phone");
  ws.onopen = () => { retry = 1; clearInterval(pinger); pinger = setInterval(() => ws.readyState === 1 && ws.send("ping"), 25000); };
  ws.onmessage = async e => {
    if (e.data === "pong") return;
    let o; try { o = JSON.parse(e.data); } catch { return; }
    if (o.relay) {
      if (o.relay === "mac-online") { dot("on"); hello(); }
      else { dot(""); ready = false; show("offline"); }
      return;
    }
    if (o.d !== me.id) return;                     // for another phone
    const m = await open(o, myKey, aad("m2p", me.id));
    if (!m || typeof m.ts !== "number" || m.ts <= newest || Math.abs(Date.now() - m.ts) > 5 * 60000) return;
    newest = m.ts;
    got(m);
  };
  ws.onclose = () => {
    clearInterval(pinger); dot(""); ready = false;
    setTimeout(connect, retry * 1000); retry = Math.min(retry * 2, 30);
  };
}

// ---------- what the Mac says ----------

function got(m) {
  switch (m.t) {
    case "wait":
      $("check").textContent = m.check;
      show("wait"); break;
    case "welcome":
      ready = true; dot("on"); show("remote"); send({ t: "status" }); break;
    case "denied":
      localStorage.removeItem("lm.me");
      ready = false; show("pair");
      $("pairnote").textContent = "Your Mac said no. To try again, scan the code again.";
      break;
    case "state": render(m); break;
    case "note":
      $("status").hidden = false; $("app").textContent = ""; $("lines").replaceChildren();
      $("now").textContent = m.text; $("go").disabled = false;
      break;
  }
}

function render(s) {
  if (!ready) { ready = true; show("remote"); }
  dot(s.phase === "idle" || s.phase === "finished" ? "on" : "busy");
  const busy = s.phase === "working" || s.phase === "asking" || s.phase === "listening";
  $("go").disabled = busy;
  $("stop").hidden = !busy;
  const has = busy || (s.lines && s.lines.length);
  $("status").hidden = !has;
  $("app").textContent = s.app ? "In " + s.app : "";
  $("now").textContent = s.now || "";
  const ul = $("lines"); ul.replaceChildren();
  for (const l of (s.lines || []).slice(-8)) {
    const li = document.createElement("li");
    li.textContent = (l.ok ? "" : "⚠️ ") + l.text;
    ul.append(li);
  }
  question = s.question || null;
  $("question").hidden = !question;
  if (question) {
    $("qtext").textContent = question.text;
    $("qdetail").hidden = !question.detail;
    $("qdetail").textContent = question.detail || "";
    if (navigator.vibrate) navigator.vibrate(80);
  }
  const chips = $("chips"); chips.replaceChildren();
  for (const c of (s.chips || []).slice(0, 6)) {
    const b = document.createElement("button");
    b.type = "button"; b.textContent = c;
    b.onclick = () => { $("request").value = c; $("request").focus(); };
    chips.append(b);
  }
}

// ---------- screen ----------

function show(which) {
  for (const id of ["pair", "wait", "remote", "offline"]) $(id).hidden = id !== which;
  if (which === "offline" && ready) $("remote").hidden = false;
}
function dot(state) {
  const d = $("dot");
  d.className = "dot" + (state ? " " + state : "");
  d.setAttribute("aria-label", state === "on" ? "Connected" : state === "busy" ? "Working" : "Offline");
}

$("ask").addEventListener("submit", async e => {
  e.preventDefault();
  const r = $("request").value.trim();
  if (!r) return;
  if (await send({ t: "do", request: r })) { $("request").value = ""; $("go").disabled = true; }
});
$("request").addEventListener("keydown", e => {
  if (e.key === "Enter" && !e.shiftKey) { e.preventDefault(); $("ask").requestSubmit(); }
});
$("stop").onclick = () => send({ t: "stop" });
$("yes").onclick = () => { if (question) send({ t: "answer", q: question.id, yes: true }); $("question").hidden = true; };
$("no").onclick = () => { if (question) send({ t: "answer", q: question.id, yes: false }); $("question").hidden = true; };
$("forget").onclick = () => {
  if (!confirm("Unpair this phone? You'll need to scan the code on your Mac again.")) return;
  localStorage.removeItem("lm.pairing"); localStorage.removeItem("lm.me");
  location.reload();
};
document.addEventListener("visibilitychange", () => { if (!document.hidden && ready) send({ t: "status" }); });
// While the page is open, keep the Mac sending updates (it stops after 15 quiet minutes).
setInterval(() => { if (!document.hidden && ready) send({ t: "status" }); }, 4 * 60000);

(async function start() {
  readFragment();
  pairing = JSON.parse(localStorage.getItem("lm.pairing") || "null");
  if (!pairing || !crypto.subtle) { show("pair"); if (!crypto.subtle) $("pairnote").textContent = "This browser can't keep the connection private. Open this page in Safari or Chrome."; return; }
  $("where").textContent = pairing.n;
  me = await identity();
  await keys();
  show("offline");
  connect();
})();
