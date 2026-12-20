// LordMouse Remote. Talks to LordMouse on your computer through the relay at lordmouse.com.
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
let pass = "";               // shows the relay that this phone is paired, so nobody else can take its place
let ws = null, retry = 1, sentAt = 0, newest = 0, pinger = null, ready = false;
let question = null;

// ---------- keeping the pairing on this phone only ----------

async function readFragment() {
  const link = location.hash;
  if (link.length < 10) return;
  // Remove the code from the address bar and history straight away.
  history.replaceState(null, "", location.pathname + location.search);
  await take(link);
}

// Keeps the pairing in a link, scanned or pasted. False if it isn't a whole one. The link itself is never sent.
async function take(link) {
  try {
    const q = new URLSearchParams(link.trim().split("#")[1] || "");
    const p = { r: q.get("r"), k: q.get("k"), m: q.get("m"), n: q.get("n") || "your computer" };
    if (!/^[\w-]{22,64}$/.test(p.r) || unb64(p.k).length !== 32 || unb64(p.m).length !== 65) return false;
    await crypto.subtle.importKey("raw", unb64(p.m), { name: "ECDH", namedCurve: "P-256" }, false, []);     // fails if it isn't a key
    const old = JSON.parse(localStorage.getItem("lm.pairing") || "null");
    if (old && old.r !== p.r) localStorage.removeItem("lm.me");     // a new Mac or a new code: start fresh
    localStorage.setItem("lm.pairing", JSON.stringify(p));
    return true;
  } catch { return false; }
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
  const hk = await crypto.subtle.importKey("raw", shared, "HKDF", false, ["deriveKey", "deriveBits"]);
  myKey = await crypto.subtle.deriveKey(
    { name: "HKDF", hash: "SHA-256", salt: te.encode(pairing.r), info: te.encode("lordmouse/1 device " + me.id) },
    hk, { name: "AES-GCM", length: 256 }, false, ["encrypt", "decrypt"]);
  pass = b64(await crypto.subtle.deriveBits(
    { name: "HKDF", hash: "SHA-256", salt: te.encode(pairing.r), info: te.encode("lordmouse/1 relay " + me.id) }, hk, 256));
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
  ws = new WebSocket(RELAY + pairing.r + "?role=phone&pass=" + pass);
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
      $("pairnote").textContent = "Your computer said no. To try again, scan the code or paste the link again.";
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
    b.onclick = () => { quiet(); $("request").value = c; $("request").focus(); };
    chips.append(b);
  }
}

// ---------- speaking ----------

// The browser turns speech into words, and may use a company such as Google or Apple for it. The words only
// go in the box: nothing reaches the Mac until Go.
const Speech = window.SpeechRecognition || window.webkitSpeechRecognition;
const TIP = Speech ? "Tap the mic to speak. Your browser may send the sound to a company such as Google or Apple to turn it into words." : $("tip").textContent;
const TOOLONG = "That’s too long. Send it in shorter parts.";
const NOTHING = "Nothing was heard. Try again, or use your keyboard’s mic.";
const PROBLEMS = {
  "not-allowed": "The microphone is blocked. Allow it for this page in your browser’s settings, or use your keyboard’s mic.",
  "service-not-allowed": "Speaking doesn’t work here. Use your keyboard’s mic instead. On an iPhone, Dictation has to be on in Settings, General, Keyboard.",
  "language-not-supported": "Your browser can’t understand this phone’s language. Use your keyboard’s mic instead.",
  "audio-capture": "The microphone didn’t work. Use your keyboard’s mic instead.",
  "network": "Speaking needs the internet. Try again, or use your keyboard’s mic.",
};
const LISTENING = "Listening… Tap the mic when you’re done.";
let hearing = null;

function listen() {
  const box = $("request"), before = box.value.trim(), rec = new Speech();
  hearing = rec;
  rec.lang = navigator.language || "en-US";
  rec.interimResults = true;
  rec.onresult = e => {
    if (hearing !== rec) return;
    const said = Array.from(e.results, r => r[0].transcript.trim()).filter(Boolean).join(" ");
    if (!said) return;
    rec.heard = true;
    $("tip").textContent = LISTENING;
    box.value = [before, said].filter(Boolean).join(" ");
    box.scrollTop = box.scrollHeight;
  };
  const over = note => { if (hearing === rec) quiet(note || (rec.heard ? "" : NOTHING)); };
  rec.onerror = e => over(PROBLEMS[e.error]);     // Safari may never send "end" after an error
  rec.onend = () => over();
  mic(true, LISTENING);
  // Safari on some iPhones listens but never hears anything, and doesn't say so.
  setTimeout(() => { if (hearing === rec && !rec.heard) $("tip").textContent = "Nothing heard yet. You can use your keyboard’s mic instead."; }, 8000);
  try { rec.start(); } catch { over(); }
}
// The last words may still arrive, but don't wait for ever.
function finish() {
  const rec = hearing;
  rec.ending = true;
  rec.stop();
  setTimeout(() => { if (hearing === rec) quiet(rec.heard ? "" : NOTHING); }, 3000);
}
// Stop at once and drop anything still on its way, so late words can't come back into the box.
function quiet(note) {
  const rec = hearing;
  if (!rec) return;
  hearing = null;
  mic(false, note || TIP);
  try { rec.abort(); } catch { }
}
function mic(on, note) {
  $("mic").classList.toggle("on", on);
  $("mic").setAttribute("aria-pressed", on);
  $("tip").textContent = note;
}

if (Speech) {
  $("mic").hidden = false;
  $("tip").textContent = TIP;
  // A second tap waits for the last words; a third doesn't.
  $("mic").onclick = () => {
    if (!hearing) listen();
    else if (hearing.ending) quiet();
    else finish();
  };
  $("request").addEventListener("input", () => quiet());
  document.addEventListener("visibilitychange", () => { if (document.hidden) quiet(); });
}

// ---------- screen ----------

function show(which) {
  for (const id of ["pair", "wait", "remote", "offline"]) $(id).hidden = id !== which;
  if (which === "offline" && ready) $("remote").hidden = false;
  if ($("remote").hidden) quiet();
}
function dot(state) {
  const d = $("dot");
  d.className = "dot" + (state ? " " + state : "");
  d.setAttribute("aria-label", state === "on" ? "Connected" : state === "busy" ? "Working" : "Offline");
}

$("paste").addEventListener("submit", async e => {
  e.preventDefault();
  // It then begins as after a scan.
  if (await take($("link").value)) { $("link").value = ""; location.reload(); }
  else $("pairnote").textContent = "That isn’t a whole LordMouse pairing link. Click Copy Link on your computer again.";
});
$("ask").addEventListener("submit", async e => {
  e.preventDefault();
  quiet();
  const r = $("request").value.trim();
  if (!r) return;
  // LordMouse takes no more than this. The words stay in the box, so nothing is lost or cut off.
  if ([...r].length > 2000) { $("tip").textContent = TOOLONG; return; }
  if ($("tip").textContent === TOOLONG) $("tip").textContent = TIP;
  if (await send({ t: "do", request: r })) { $("request").value = ""; $("go").disabled = true; }
});
$("request").addEventListener("keydown", e => {
  if (e.key === "Enter" && !e.shiftKey) { e.preventDefault(); $("ask").requestSubmit(); }
});
$("request").addEventListener("input", () => { if ($("tip").textContent === TOOLONG) $("tip").textContent = TIP; });
$("stop").onclick = () => send({ t: "stop" });
$("yes").onclick = () => { if (question) send({ t: "answer", q: question.id, yes: true }); $("question").hidden = true; };
$("no").onclick = () => { if (question) send({ t: "answer", q: question.id, yes: false }); $("question").hidden = true; };
$("forget").onclick = () => {
  if (!confirm("Unpair this phone? You'll need to scan the code on your computer again.")) return;
  localStorage.removeItem("lm.pairing"); localStorage.removeItem("lm.me");
  location.reload();
};
document.addEventListener("visibilitychange", () => { if (!document.hidden && ready) send({ t: "status" }); });
// While the page is open, keep the Mac sending updates (it stops after 15 quiet minutes).
setInterval(() => { if (!document.hidden && ready) send({ t: "status" }); }, 4 * 60000);

(async function start() {
  await readFragment();
  pairing = JSON.parse(localStorage.getItem("lm.pairing") || "null");
  if (!crypto.subtle) {
    show("pair");
    $("paste").hidden = $("linknote").hidden = true;
    $("pairnote").textContent = "This browser can't keep the connection private. Open this page in Safari or Chrome.";
    return;
  }
  if (!pairing) { show("pair"); return; }
  $("where").textContent = pairing.n;
  me = await identity();
  await keys();
  show("offline");
  connect();
})();
