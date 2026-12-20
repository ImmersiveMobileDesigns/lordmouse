import net from "node:net";

// Checks worker.js in a local copy of the relay, from the side of a Mac, its phones and a stranger with a photo of the code.
//   npx wrangler dev --port 8787 --compatibility-date 2026-11-01        (in this folder, in another window)
//   node test.mjs [ws://127.0.0.1:8787/relay/]
// What's sent here isn't sealed: the relay can't tell. It never runs against lordmouse.com.

const BASE = process.argv[2] || "ws://127.0.0.1:8787/relay/";
if (!["127.0.0.1", "localhost"].includes(new URL(BASE).hostname)) { console.error("Only for a relay on this computer."); process.exit(2); }
if (!await fetch(BASE.replace("ws", "http") + "health").then(r => r.ok, () => false)) { console.error("No relay at " + BASE + ". Start one first, as in README.md."); process.exit(2); }

const b64 = b => Buffer.from(b).toString("base64url");
const secret = () => b64(crypto.getRandomValues(new Uint8Array(32)));
const hash = async s => b64(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s)));
const wait = ms => new Promise(r => setTimeout(r, ms));

/** Opens a connection. `null` means the relay said no. */
const join = (role, room, pass, headers) => new Promise(ok => {
  const ws = new WebSocket(`${BASE}${room}?role=${role}${pass ? "&pass=" + pass : ""}`, headers && { headers });
  ws.got = []; ws.closed = null;
  ws.onmessage = e => ws.got.push(String(e.data));
  ws.onclose = e => { ws.closed = e.code; ok(null); };
  ws.onerror = () => ok(null);
  ws.onopen = () => ok(ws);
});
/** A connection that stops answering, like one a Mac leaves behind when it changes networks. */
const dead = (role, room, pass) => new Promise((ok, no) => {
  const { port, pathname } = new URL(BASE), s = net.connect(+port, "127.0.0.1", () => s.write(`GET ${pathname}${room}?role=${role}&pass=${pass} HTTP/1.1\r\nHost: x\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Key: ${Buffer.from(crypto.getRandomValues(new Uint8Array(16))).toString("base64")}\r\n\r\n`));
  s.once("data", d => String(d).includes(" 101 ") ? ok(s) : no(new Error("refused: " + String(d).split("\r")[0])));
});
/** Whether something becomes true within a second. */
const soon = async f => { for (let i = 0; i < 40; i++) { if (f()) return true; await wait(25); } return false; };
const talk = async (from, to) => { const m = "sealed-" + secret(); from.send(m); return soon(() => to.got.includes(m)); };
const phones = async (mac, ...passes) => { mac.send(JSON.stringify({ phones: await Promise.all(passes.map(hash)) })); await wait(150); };
const many = async (n, room, pass) => { const all = []; for (let i = 0; i < n; i++) all.push(await join("phone", room, pass?.(i))); return all.filter(Boolean); };

/** A Mac with a code of today's kind and one paired phone. A stranger with the code knows `room`, and nothing else that helps. */
async function home() {
  const macPass = secret(), phonePass = secret(), room = await hash(macPass);
  const mac = await join("mac", room, macPass);
  await soon(() => mac.got.length);
  await phones(mac, phonePass);
  return { room, macPass, phonePass, mac };
}
const oldRoom = () => b64(crypto.getRandomValues(new Uint8Array(18)));      // what the first LordMouse 0.1.0 (build 8) makes

const tests = {
  async "a stranger who holds every place can't keep a paired phone out"() {
    const h = await home(), strangers = await many(8, h.room);
    is(strangers.length, 5, "places for phones that aren't paired");
    const phone = await join("phone", h.room, h.phonePass);
    ok(phone, "the paired phone connects");
    ok(await soon(() => phone.got[0] === '{"relay":"mac-online"}'), "and hears that the Mac is there");
    ok(await talk(phone, h.mac) && await talk(h.mac, phone), "and they can talk");
  },
  async "a stranger can't connect as the Mac"() {
    const h = await home(), phone = await join("phone", h.room, h.phonePass);
    for (const pass of [undefined, secret(), h.room, h.phonePass]) is(await join("mac", h.room, pass), null, "a stranger as the Mac");
    await wait(200);
    is(h.mac.closed, null, "the real Mac's connection");
    ok(await talk(phone, h.mac) && await talk(h.mac, phone), "the phone still talks to the real Mac");
  },
  async "strangers who came while the Mac was away give way when it's back"() {
    const macPass = secret(), phonePass = secret(), room = await hash(macPass);
    is((await many(8, room, () => secret())).length, 5, "places while the Mac is away");
    const mac = await join("mac", room, macPass); await phones(mac, phonePass);
    const phone = await join("phone", room, phonePass);
    ok(phone && await talk(phone, mac), "the paired phone connects");
  },
  async "a new phone can ask, and has its own place once it's paired"() {
    const h = await home(), pass = secret(), fresh = await join("phone", h.room, pass);
    ok(await talk(fresh, h.mac) && await talk(h.mac, fresh), "it can ask before it's paired");
    is((await many(8, h.room)).length, 4, "places left beside it");
    await phones(h.mac, h.phonePass, pass);
    is((await many(8, h.room)).length, 1, "its place is free again once it's paired");
    ok(await join("phone", h.room, pass), "it can always come back");
    await phones(h.mac, h.phonePass);
    is(await join("phone", h.room, pass), null, "a removed phone among five strangers");
  },
  async "only the Mac says which phones are paired"() {
    const h = await home(), pass = secret(), [one] = await many(5, h.room);
    one.send(JSON.stringify({ phones: [await hash(pass)] })); await wait(150);
    is(await join("phone", h.room, pass), null, "a stranger that named itself");
    ok(await join("phone", h.room, h.phonePass), "the paired phone");
    ok(!one.got.some(m => m.includes("phones")), "phones never see the list");
  },
  async "paired phones have five places, and everyone else five others"() {
    const h = await home();
    is((await many(8, h.room, () => h.phonePass)).length, 5, "places for paired phones");
    is((await many(8, h.room)).length, 5, "places for others");
  },
  async "the Mac takes over from its own older connection"() {
    const h = await home(), phone = await join("phone", h.room, h.phonePass);
    const again = await join("mac", h.room, h.macPass);
    ok(await soon(() => h.mac.closed === 4000), "the older one closes");
    ok(await talk(phone, again), "the phone reaches the newer one");
    is(phone.got.filter(m => m.includes("mac-offline")).length, 0, "times the phone heard that the Mac is away");
  },
  async "a Mac that changes networks comes back, again and again"() {
    const macPass = secret(), phonePass = secret(), room = await hash(macPass);
    const left = [await dead("mac", room, macPass), await dead("mac", room, macPass), await dead("mac", room, macPass)];
    const mac = await join("mac", room, macPass); await phones(mac, phonePass); await many(5, room);
    const phone = await join("phone", room, phonePass);
    ok(phone && await talk(phone, mac) && await talk(mac, phone), "the paired phone and the Mac talk");
    for (const s of left) s.destroy();
    await wait(300);
    is(phone.got.filter(m => m.includes("mac-offline")).length, 0, "times the phone heard that the Mac is away");
    ok(await talk(phone, mac), "they still talk once the old connections are gone");
  },
  async "a broken list breaks nothing"() {
    const h = await home();
    for (const m of ['{"phones":', '{"phones":7}', '{"phones":null}', '{"phones":[1,null,{"a":1},"' + "x".repeat(20000) + '"]}', JSON.stringify({ phones: Array.from({ length: 900 }, secret) })]) h.mac.send(m);
    await phones(h.mac, h.phonePass); await many(5, h.room);
    const phone = await join("phone", h.room, h.phonePass);
    ok(phone && await talk(phone, h.mac) && await talk(h.mac, phone), "the paired phone still works");
    is(h.mac.closed, null, "the Mac's connection");
  },
  async "the list survives the relay's sleep"() {
    const h = await home(); await many(5, h.room);
    await wait(12000);                                  // a quiet room is dropped from memory after 10 seconds
    ok(await join("phone", h.room, h.phonePass), "the paired phone connects");
  },
  async "the first LordMouse 0.1.0 and its phones work as before"() {
    const room = oldRoom(), mac = await join("mac", room), phone = await join("phone", room);
    ok(await soon(() => JSON.parse(mac.got[0] ?? "{}").relay === "ready"), "the Mac hears it's ready");
    ok(await soon(() => phone.got[0] === '{"relay":"mac-online"}'), "the phone hears the Mac is there");
    ok(await talk(phone, mac) && await talk(mac, phone), "they can talk");
    ok(await join("phone", room, secret()), "a newer phone page works with it too");
    is((await many(8, room)).length, 3, "places left");
    const newer = await join("mac", room);
    ok(newer && await soon(() => mac.closed === 4000), "the newest Mac connection wins");
    newer.close(1000);
    ok(await soon(() => phone.got.at(-1) === '{"relay":"mac-offline"}'), "the phone hears when the Mac leaves");
  },
  async "other websites and odd requests are refused"() {
    const { room } = await home(), http = BASE.replace("ws", "http");
    is(await join("phone", room, null, { origin: "https://evil.example" }), null, "another website");
    is(await join("cat", room), null, "an unknown role");
    is((await fetch(http + "health")).status, 200, "health");
    is((await fetch(http + room + "?role=phone")).status, 426, "a normal request");
    is((await fetch(http + "short?role=phone")).status, 404, "a short room name");
  },
};

let failed = 0;
await Promise.all(Object.entries(tests).map(async ([name, run]) => {
  const wrong = await run().then(() => "", e => "\n        " + e.message);
  console.log((wrong ? "FAILED  " : "ok      ") + name + wrong);
  if (wrong) failed++;
}));
process.exit(failed ? 1 : 0);

function ok(x, what) { if (!x) throw new Error("not true: " + what); }
function is(x, want, what) { if (x !== want) throw new Error(`${what}: expected ${want}, got ${x && typeof x === "object" ? "a connection" : x}`); }
