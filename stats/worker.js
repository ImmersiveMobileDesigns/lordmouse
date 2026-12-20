// LordMouse stats: the public numbers at https://lordmouse.com/stats.
//
// A Cloudflare Worker with a D1 database (schema.sql). It
//   - takes the anonymous daily counts that LordMouse sends if its owner agreed (POST /api/ping),
//   - counts visits to the home page and clicks on Download, reported by a small beacon on the page
//     (POST /api/hit), without cookies or IP addresses,
//   - takes download totals and stars from the repo's uptime Action every 15 minutes (POST /api/github),
//     proven by GitHub's signed ID token for that workflow, and reads them itself as a fallback,
//   - checks every 10 minutes that the website and the download link work,
//   - shows it all at /stats, and as JSON at /stats.json.
// It never stores an IP address. Country comes from Cloudflare, worked out from the connection.
// The website itself never goes through this Worker, so it stays up even if the Worker doesn't.

const REPO = "ImmersiveMobileDesigns/lordmouse";
const SITE = "https://lordmouse.com/";
// Only this workflow, on main, may send GitHub's numbers. See .github/workflows/uptime.yml.
const ACTION = `${REPO}/.github/workflows/uptime.yml@refs/heads/main`;
const AUDIENCE = "lordmouse-stats";
const DMG = `https://github.com/${REPO}/releases/latest/download/LordMouse.dmg`;
const EVENTS = ["request", "spoken", "claudeCode", "cloud", "guide", "worked", "unsure", "failed", "answered", "asked", "declined", "conversation", "phone"];
const AIS = { onDevice: "Apple Intelligence", claudeCode: "Claude plan (Claude Code)", codex: "ChatGPT plan (Codex)", claude: "Claude", openAI: "OpenAI", gemini: "Gemini", xAI: "Grok", mistral: "Mistral", deepSeek: "DeepSeek",
  groq: "Groq", openRouter: "OpenRouter", vercel: "Vercel AI Gateway",
  hermes: "Hermes Agent", openClaw: "OpenClaw", openWebUI: "Open WebUI", anythingLLM: "AnythingLLM", liteLLM: "LiteLLM Proxy", custom: "Other server",
  ollama: "Ollama", lmStudio: "LM Studio", vLLM: "vLLM", llamaCpp: "llama.cpp", localAI: "LocalAI", jan: "Jan", xinference: "Xinference", tgi: "Hugging Face TGI" };
const BOT = /bot|crawl|spider|slurp|curl|wget|python|httpx|go-http|java\/|okhttp|node-fetch|undici|axios|monitor|uptime|headless|preview|facebookexternalhit|embedly|lighthouse|pingdom|scan/i;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

const day = (d = new Date()) => d.toISOString().slice(0, 10);
const daysAgo = n => day(new Date(Date.now() - n * 864e5));
/** Which system a release is for. The Mac app's tags are only a version, like v0.1.0. Any other has its name in front, like name-v0.1.0. */
const system = tag => { const m = /^([a-z]+)-v\d/i.exec(tag); return m ? m[1][0].toUpperCase() + m[1].slice(1).toLowerCase() : "Mac"; };
const json = (body, status = 200, headers = {}) => new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json; charset=utf-8", ...headers } });

export default {
  async fetch(req, env, ctx) {
    const url = new URL(req.url), p = url.pathname;
    try {
      if (p === "/api/ping") return await ping(req, env);
      if (p === "/api/hit") return await hit(req, env);
      if (p === "/api/github") return await fromAction(req, env);
      if (p === "/api/health") return json({ ok: true, at: new Date().toISOString() }, 200, { "cache-control": "no-store" });
      if (p === "/stats" || p === "/stats/" || p === "/stats.json") return await cached(req, ctx, async () => {
        const n = await numbers(env);
        return p === "/stats.json"
          ? json(n, 200, { "cache-control": "public, max-age=300", "access-control-allow-origin": "*" })
          : new Response(page(n), { headers: { "content-type": "text/html; charset=utf-8", "cache-control": "public, max-age=300" } });
      });
    } catch (e) {
      console.error(p, e && e.stack || e);
      return json({ error: "Something went wrong. Try again in a minute." }, 500);
    }
    return fetch(req);   // anything else under a route goes to the website as usual
  },

  async scheduled(event, env, ctx) {
    ctx.waitUntil(tick(env, new Date(event.scheduledTime)));
  },
};

/** A visit to the home page ("/") or a click on Download ("/download"), sent by the page's beacon:
 *  {"p": "/", "ref": document.referrer, "src": the ?ref= or ?utm_source= of the page}. Robots are left out. */
async function hit(req, env) {
  if (req.method !== "POST") return json({ error: "Send visits with POST." }, 405, { allow: "POST" });
  const ua = req.headers.get("user-agent") || "";
  const text = await req.text();
  if (!ua || BOT.test(ua) || text.length > 1024) return new Response(null, { status: 204 });
  let b;
  try { b = JSON.parse(text); } catch { return json({ error: "Not JSON." }, 400); }
  if (!b || !["/", "/download"].includes(b.p)) return json({ error: "Unknown page." }, 400);
  let source = typeof b.src === "string" ? b.src : "";
  if (!source && typeof b.ref === "string" && b.ref) { try { source = new URL(b.ref).hostname.replace(/^www\./, ""); } catch {} }
  source = source.toLowerCase().replace(/[^a-z0-9.\-_]/g, "").slice(0, 60) || "direct";
  if (source === "lordmouse.com") source = "direct";
  const country = (req.cf && req.cf.country) || "XX";
  await env.DB.prepare("INSERT INTO views (day, path, source, country, n) VALUES (?1, ?2, ?3, ?4, 1) ON CONFLICT (day, path, source, country) DO UPDATE SET n = n + 1")
    .bind(day(), b.p, source, country).run();
  return new Response(null, { status: 204 });
}

/** The app's daily counts. Only these fields, in these shapes, are kept; anything else is refused. */
function check(b) {
  if (!b || typeof b !== "object" || Array.isArray(b)) return null;
  const allowed = ["id", "v", "os", "ai", "lang", "age", "sees", "speaks", "mcp", "guide", "counts"];
  if (Object.keys(b).some(k => !allowed.includes(k))) return null;
  if (typeof b.id !== "string" || !UUID.test(b.id)) return null;
  if (typeof b.v !== "string" || !/^\d{1,3}\.\d{1,3}\.\d{1,3}$/.test(b.v)) return null;
  if (typeof b.os !== "string" || !/^\d{1,3}\.\d{1,3}$/.test(b.os)) return null;
  if (!(b.ai in AIS)) return null;
  const counts = {};
  if (b.counts !== undefined) {
    if (!b.counts || typeof b.counts !== "object" || Array.isArray(b.counts)) return null;
    for (const [k, n] of Object.entries(b.counts)) {
      if (!EVENTS.includes(k) || !Number.isInteger(n) || n < 0 || n > 100000) return null;
      if (n > 0) counts[k] = n;
    }
  }
  const flag = x => (x === true ? 1 : 0);
  return {
    id: b.id, v: b.v, os: b.os, ai: b.ai,
    lang: typeof b.lang === "string" && /^[a-z]{2}$/.test(b.lang) ? b.lang : "xx",
    age: Number.isInteger(b.age) && b.age >= 0 && b.age < 10000 ? b.age : 0,
    sees: flag(b.sees), speaks: flag(b.speaks), mcp: flag(b.mcp), guide: flag(b.guide),
    counts,
  };
}

async function ping(req, env) {
  if (req.method !== "POST") return json({ error: "Send counts with POST." }, 405, { allow: "POST" });
  const text = await req.text();
  if (text.length > 4096) return json({ error: "Too big." }, 413);
  let b;
  try { b = JSON.parse(text); } catch { return json({ error: "Not JSON." }, 400); }
  const c = check(b);
  if (!c) return json({ error: "Unexpected fields." }, 400);
  const today = day(), country = (req.cf && req.cf.country) || "XX";
  // A Mac that sends twice in one day adds to that day's counts instead of replacing them.
  const old = await env.DB.prepare("SELECT counts FROM pings WHERE day = ?1 AND id = ?2").bind(today, c.id).first();
  const counts = { ...c.counts };
  if (old) for (const [k, n] of Object.entries(JSON.parse(old.counts || "{}"))) if (EVENTS.includes(k)) counts[k] = Math.min(1e6, (counts[k] || 0) + n);
  await env.DB.prepare(
    `INSERT INTO pings (day, id, v, os, ai, lang, country, age, sees, speaks, mcp, guide, counts)
     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13)
     ON CONFLICT (day, id) DO UPDATE SET v = excluded.v, os = excluded.os, ai = excluded.ai, lang = excluded.lang, country = excluded.country,
       age = excluded.age, sees = excluded.sees, speaks = excluded.speaks, mcp = excluded.mcp, guide = excluded.guide, counts = excluded.counts`)
    .bind(today, c.id, c.v, c.os, c.ai, c.lang, country, c.age, c.sees, c.speaks, c.mcp, c.guide, JSON.stringify(counts)).run();
  return new Response(null, { status: 204 });
}

/** Does the download link work? 1 = yes; 0 = GitHub says it's missing or leads elsewhere; -1 = GitHub gave no real answer.
 *  GitHub sometimes turns away requests from Cloudflare's shared addresses, which says nothing about the link, so this
 *  tries three times. It follows only the first redirect, which points at the latest release's file: GitHub counts every
 *  request for the file itself as a download, even one for its headers only, so our own checks would count as people. */
async function checkLink(headers) {
  let status = 0, to = "";
  for (let i = 0; i < 3; i++) {
    if (i) await new Promise(r => setTimeout(r, 2000 * i));
    try {
      const r = await fetch(DMG, { headers, redirect: "manual", cache: "no-store" });
      status = r.status; to = r.headers.get("location") || "";
      if (status === 302 && /\/releases\/download\/[^/]+\/LordMouse\.dmg$/.test(to)) return 1;
    } catch (e) { status = 0; to = String(e && e.message || e); }
  }
  console.log("Download link: GitHub answered", status, to);
  return status === 404 || status === 410 || (status >= 300 && status < 400) ? 0 : -1;
}

/** Every 10 minutes: check the site and the download; a few times a day: GitHub's numbers; daily: drop old rows. */
async function tick(env, now = new Date()) {
  const ua = { "user-agent": "LordMouse uptime check" };
  let site = 0;
  const t0 = Date.now();
  try { const r = await fetch(SITE, { headers: ua }); site = r.ok && (await r.text()).includes("LordMouse") ? 1 : 0; } catch {}
  const ms = Date.now() - t0;
  const download = await checkLink(ua);
  await env.DB.prepare("INSERT OR REPLACE INTO checks (at, site, download, ms) VALUES (?1, ?2, ?3, ?4)").bind(now.toISOString().slice(0, 16), site, download, ms).run();

  const last = await env.DB.prepare("SELECT MAX(at) AS at FROM repo").first();
  if (!last || !last.at || now - new Date(last.at) > 6 * 3600e3) await github(env, now);

  if (now.getUTCHours() === 3 && now.getUTCMinutes() < 10) {
    await env.DB.batch([
      env.DB.prepare("DELETE FROM pings WHERE day < ?1").bind(daysAgo(400)),
      env.DB.prepare("DELETE FROM views WHERE day < ?1").bind(daysAgo(400)),
      env.DB.prepare("DELETE FROM checks WHERE at < ?1").bind(daysAgo(30)),
    ]);
  }
  return { site, download, ms };
}

/** Fallback: GitHub allows only 60 requests an hour from an address without a token, and Cloudflare's addresses
 *  are shared, so this often gets refused. The uptime Action normally sends these numbers instead. */
async function github(env, now) {
  const h = { "user-agent": "lordmouse-stats", accept: "application/vnd.github+json" };
  const rel = await fetch(`https://api.github.com/repos/${REPO}/releases?per_page=100`, { headers: h });
  const repo = await fetch(`https://api.github.com/repos/${REPO}`, { headers: h });
  if (!rel.ok || !repo.ok) return console.log("GitHub refused:", rel.status, repo.status, "left this hour:", repo.headers.get("x-ratelimit-remaining"));
  const j = await repo.json();
  await saveGitHub(env, now,
    (await rel.json()).map(r => ({ tag: r.tag_name, assets: (r.assets || []).map(a => ({ id: a.id, name: a.name, n: a.download_count })) })),
    { stars: j.stargazers_count, forks: j.forks_count, watchers: j.subscribers_count, issues: j.open_issues_count });
}

/** GitHub counts downloads per uploaded file, so replacing a release's file starts again at 0. Each file keeps its own
 *  row in `files`, and a day's total adds up every file there has been, minus the downloads our own checks made. */
async function saveGitHub(env, now, releases, repo) {
  const today = day(now);
  const s = [];
  for (const r of releases) for (const a of r.assets)
    s.push(env.DB.prepare("INSERT INTO files (id, tag, asset, total) VALUES (?1, ?2, ?3, ?4) ON CONFLICT (id) DO UPDATE SET tag = excluded.tag, asset = excluded.asset, total = MAX(files.total, excluded.total)")
      .bind(a.id, r.tag, a.name, a.n));
  s.push(env.DB.prepare("INSERT OR REPLACE INTO downloads (day, tag, asset, total) SELECT ?1, tag, asset, SUM(MAX(total - ours, 0)) FROM files GROUP BY tag, asset").bind(today));
  s.push(env.DB.prepare("INSERT OR REPLACE INTO repo (day, at, stars, forks, watchers, issues) VALUES (?1, ?2, ?3, ?4, ?5, ?6)")
    .bind(today, now.toISOString(), repo.stars, repo.forks, repo.watchers, repo.issues));
  await env.DB.batch(s);
}

/** GitHub's numbers from the uptime Action, which reads them with its own token. The request carries the
 *  ID token GitHub signs for that workflow run; it must be for this repo's uptime.yml on main. */
async function fromAction(req, env) {
  if (req.method !== "POST") return json({ error: "Send numbers with POST." }, 405, { allow: "POST" });
  const claims = await githubIdToken((req.headers.get("authorization") || "").replace(/^Bearer\s+/i, ""));
  if (!claims) return json({ error: "Needs a valid GitHub Actions ID token." }, 401);
  if (claims.repository !== REPO || claims.workflow_ref !== ACTION) return json({ error: "Not this repo's uptime workflow on main." }, 403);
  const text = await req.text();
  if (text.length > 16384) return json({ error: "Too big." }, 413);
  let b;
  try { b = JSON.parse(text); } catch { return json({ error: "Not JSON." }, 400); }
  const count = n => Number.isInteger(n) && n >= 0 && n < 1e9;
  const short = (s, n) => typeof s === "string" && s.length > 0 && s.length <= n;
  const ok = b && Array.isArray(b.releases) && b.releases.length <= 100 && b.repo && ["stars", "forks", "watchers", "issues"].every(k => count(b.repo[k]))
    && b.releases.every(r => r && short(r.tag, 60) && Array.isArray(r.assets) && r.assets.length <= 20 && r.assets.every(a => a && Number.isSafeInteger(a.id) && a.id > 0 && short(a.name, 120) && count(a.n)));
  if (!ok) return json({ error: "Unexpected fields." }, 400);
  await saveGitHub(env, new Date(), b.releases, b.repo);
  return new Response(null, { status: 204 });
}

/** Checks a GitHub Actions OIDC token against GitHub's published keys and returns its claims, or null. */
async function githubIdToken(jwt) {
  const parts = jwt.split(".");
  if (parts.length !== 3) return null;
  const bytes = s => { s = s.replace(/-/g, "+").replace(/_/g, "/"); return Uint8Array.from(atob(s + "=".repeat((4 - s.length % 4) % 4)), c => c.charCodeAt(0)); };
  const read = s => JSON.parse(new TextDecoder().decode(bytes(s)));
  try {
    const head = read(parts[0]);
    if (head.alg !== "RS256" || typeof head.kid !== "string") return null;
    const issuer = "https://token.actions.githubusercontent.com";
    const keys = await (await fetch(`${issuer}/.well-known/jwks`, { cf: { cacheTtl: 3600, cacheEverything: true } })).json();
    const jwk = (keys.keys || []).find(k => k.kid === head.kid && k.kty === "RSA");
    if (!jwk) return null;
    const key = await crypto.subtle.importKey("jwk", { kty: "RSA", n: jwk.n, e: jwk.e, alg: "RS256", ext: true }, { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["verify"]);
    if (!await crypto.subtle.verify("RSASSA-PKCS1-v1_5", key, bytes(parts[2]), new TextEncoder().encode(`${parts[0]}.${parts[1]}`))) return null;
    const c = read(parts[1]), now = Date.now() / 1000;
    const aud = Array.isArray(c.aud) ? c.aud : [c.aud];
    if (c.iss !== issuer || !aud.includes(AUDIENCE) || !(c.exp > now) || (c.nbf && c.nbf > now + 60)) return null;
    return c;
  } catch { return null; }
}

/** Serves a computed page from Cloudflare's cache for 5 minutes, so busy days don't read the database each time. */
async function cached(req, ctx, make) {
  if (typeof caches === "undefined" || req.method !== "GET") return make();
  const key = new Request(new URL(req.url).origin + new URL(req.url).pathname, { method: "GET" });
  const hit = await caches.default.match(key);
  if (hit) return hit;
  const res = await make();
  if (res.ok) ctx.waitUntil(caches.default.put(key, res.clone()));
  return res;
}

/** Everything the dashboard shows. */
async function numbers(env) {
  const d30 = daysAgo(29), d7 = daysAgo(6), d1 = day();
  const q = (sql, ...a) => env.DB.prepare(sql).bind(...a);
  const sums = EVENTS.map(e => `SUM(COALESCE(json_extract(counts, '$.${e}'), 0)) AS ${e}`).join(", ");
  // An app that updates itself may fetch a .sig file beside the new version. Counting both would count each update twice. A .txt holds only licences.
  const r = await env.DB.batch([
    q("SELECT tag, asset, total FROM downloads WHERE day = (SELECT MAX(day) FROM downloads) AND asset NOT LIKE '%.sig' AND asset NOT LIKE '%.txt' ORDER BY tag DESC"), // 0
    q("SELECT day, tag, SUM(total) AS n FROM downloads WHERE day >= ?1 AND asset NOT LIKE '%.sig' AND asset NOT LIKE '%.txt' GROUP BY day, tag ORDER BY day", daysAgo(30)), // 1
    q("SELECT * FROM repo ORDER BY day DESC LIMIT 1"),                                                               // 2
    q("SELECT stars FROM repo WHERE day <= ?1 ORDER BY day DESC LIMIT 1", daysAgo(7)),                              // 3
    q("SELECT day, SUM(n) AS n FROM views WHERE path = '/' AND day >= ?1 GROUP BY day", d30),                        // 4
    q("SELECT source, SUM(n) AS n FROM views WHERE path = '/' AND day >= ?1 GROUP BY source ORDER BY n DESC LIMIT 10", d30), // 5
    q("SELECT country, SUM(n) AS n FROM views WHERE path = '/' AND day >= ?1 GROUP BY country ORDER BY n DESC LIMIT 10", d30), // 6
    q("SELECT day, SUM(n) AS n FROM views WHERE path = '/download' AND day >= ?1 GROUP BY day", d30),               // 7
    q("SELECT day, COUNT(*) AS n FROM pings WHERE day >= ?1 GROUP BY day", d30),                                     // 8
    q("SELECT COUNT(DISTINCT id) AS n FROM pings WHERE day >= ?1", d30),                                             // 9
    q("SELECT COUNT(DISTINCT id) AS n FROM pings WHERE day >= ?1", d7),                                              // 10
    q("SELECT COUNT(*) AS n FROM pings WHERE day = ?1", d1),                                                         // 11
    q("SELECT v AS k, COUNT(DISTINCT id) AS n FROM pings WHERE day >= ?1 GROUP BY v ORDER BY n DESC LIMIT 8", d30),  // 12
    q("SELECT os AS k, COUNT(DISTINCT id) AS n FROM pings WHERE day >= ?1 GROUP BY os ORDER BY n DESC LIMIT 8", d30), // 13
    q("SELECT ai AS k, COUNT(DISTINCT id) AS n FROM pings WHERE day >= ?1 GROUP BY ai ORDER BY n DESC", d30),        // 14
    q("SELECT lang AS k, COUNT(DISTINCT id) AS n FROM pings WHERE day >= ?1 GROUP BY lang ORDER BY n DESC LIMIT 8", d30), // 15
    q("SELECT country AS k, COUNT(DISTINCT id) AS n FROM pings WHERE day >= ?1 GROUP BY country ORDER BY n DESC LIMIT 10", d30), // 16
    q("SELECT AVG(sees) AS sees, AVG(speaks) AS speaks, AVG(mcp) AS mcp, AVG(guide) AS guide FROM (SELECT MAX(sees) AS sees, MAX(speaks) AS speaks, MAX(mcp) AS mcp, MAX(guide) AS guide FROM pings WHERE day >= ?1 GROUP BY id)", d30), // 17
    q(`SELECT ${sums} FROM pings WHERE day >= ?1`, d30),                                                            // 18
    q("SELECT c.at, c.site, c.ms, l.download, l.at AS linkAt FROM checks c LEFT JOIN (SELECT at, download FROM checks WHERE download >= 0 ORDER BY at DESC LIMIT 1) l ORDER BY c.at DESC LIMIT 1"), // 19
    q("SELECT AVG(CASE WHEN download = 0 THEN 0 ELSE site END) AS up, COUNT(*) AS n FROM checks WHERE at >= ?1", daysAgo(7)), // 20
    q("SELECT source, SUM(n) AS n FROM views WHERE path = '/download' AND day >= ?1 GROUP BY source ORDER BY n DESC LIMIT 6", d30), // 21
  ]);
  const rows = i => r[i].results || [];
  const one = i => rows(i)[0] || {};
  const series = (list, from = 29) => { const m = Object.fromEntries(list.map(x => [x.day, x.n])); return Array.from({ length: from + 1 }, (_, i) => ({ day: daysAgo(from - i), n: m[daysAgo(from - i)] || 0 })); };

  // GitHub gives running totals; downloads on a day are the rise since the day before. These are the Mac app's only.
  const totals = Object.values(rows(1).reduce((m, x) => { const d = (m[x.day] ||= { day: x.day, n: 0 }); if (system(x.tag) === "Mac") d.n += x.n; return m; }, {})), perDay = {};
  for (let i = 1; i < totals.length; i++) perDay[totals[i].day] = Math.max(0, totals[i].n - totals[i - 1].n);
  const dl = series(Object.entries(perDay).map(([day, n]) => ({ day, n })));
  const files = rows(0);
  const byVersion = Object.values(files.reduce((m, f) => { (m[f.tag] ||= { k: f.tag, system: system(f.tag), n: 0 }).n += f.total; return m; }, {}));
  const systems = Object.values(byVersion.reduce((m, v) => { (m[v.system] ||= { k: v.system, n: 0 }).n += v.n; return m; }, { Mac: { k: "Mac", n: 0 } }));
  const visits = series(rows(4)), clicks = series(rows(7)), macs = series(rows(8));
  const sum = (s, n = 30) => s.slice(-n).reduce((a, x) => a + x.n, 0);
  const repo = one(2), starsBefore = one(3).stars;
  const t = one(18), worked = t.worked || 0, steps = worked + (t.unsure || 0) + (t.failed || 0);
  const f = one(17), last = one(19), up = one(20);

  return {
    updated: new Date().toISOString(),
    downloads: { total: systems[0].n, systems, last7: sum(dl, 7), last30: sum(dl), daily: dl, byVersion, clicks30: sum(clicks), clickSources: rows(21) },
    github: { stars: repo.stars ?? null, starsLast7: repo.stars != null && starsBefore != null ? repo.stars - starsBefore : null, forks: repo.forks ?? null, watchers: repo.watchers ?? null, issues: repo.issues ?? null, at: repo.at ?? null },
    website: { last7: sum(visits, 7), last30: sum(visits), daily: visits, sources: rows(5), countries: rows(6) },
    app: {
      today: one(11).n || 0, last7: one(10).n || 0, last30: one(9).n || 0, daily: macs,
      versions: rows(12), macos: rows(13), ai: rows(14), languages: rows(15), countries: rows(16),
      options: { sees: f.sees ?? null, speaks: f.speaks ?? null, mcp: f.mcp ?? null, guide: f.guide ?? null },
      counts: Object.fromEntries(EVENTS.map(e => [e, t[e] || 0])),
      workedShare: steps ? worked / steps : null,
    },
    uptime: { at: last.at ?? null, site: last.site ?? null, download: last.download ?? null, linkAt: last.linkAt ?? null, ms: last.ms ?? null, last7: up.n ? up.up : null },
  };
}

// ---- the page ----

const esc = s => String(s).replace(/[&<>"']/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
const fmt = n => (n == null ? "–" : Number(n).toLocaleString("en-US"));
const pct = x => (x == null ? "–" : `${Math.round(x * 100)}%`);
function region(cc) {
  if (!/^[A-Z]{2}$/.test(cc) || cc === "XX" || cc === "T1") return "Unknown";
  try { return `${String.fromCodePoint(...[...cc].map(c => 127397 + c.charCodeAt(0)))} ${new Intl.DisplayNames(["en"], { type: "region" }).of(cc)}`; } catch { return cc; }
}
function language(l) { try { return l === "xx" ? "Other" : new Intl.DisplayNames(["en"], { type: "language" }).of(l); } catch { return l; } }

function bars(s, label, W = 640) {
  const H = 120, max = Math.max(1, ...s.map(x => x.n)), w = W / s.length;
  const r = s.map((x, i) => { const h = x.n ? Math.max(3, Math.round((x.n / max) * H)) : 0; return `<rect x="${(i * w + 1.5).toFixed(1)}" y="${H - h}" width="${(w - 3).toFixed(1)}" height="${h}" rx="3"><title>${x.day}: ${fmt(x.n)}</title></rect>`; }).join("");
  const d = x => new Date(x + "T00:00:00Z").toLocaleDateString("en-US", { month: "short", day: "numeric", timeZone: "UTC" });
  return `<svg class="chart" viewBox="0 0 ${W} ${H + 22}" role="img" aria-label="${esc(label)}"><line x1="0" y1="${H + .5}" x2="${W}" y2="${H + .5}" class="axis"/>${r}<text x="0" y="${H + 18}">${d(s[0].day)}</text><text x="${W}" y="${H + 18}" text-anchor="end">${d(s[s.length - 1].day)}</text></svg>`;
}
function list(items, name = x => x, empty = "Nothing yet.") {
  if (!items || !items.length) return `<p class="empty">${empty}</p>`;
  const max = Math.max(...items.map(x => x.n), 1);
  return `<ul class="list">${items.map(x => `<li><span class="name">${esc(name(x.k ?? x.source ?? x.country))}</span><span class="track"><i style="width:${Math.max(2, Math.round((x.n / max) * 100))}%"></i></span><b>${fmt(x.n)}</b></li>`).join("")}</ul>`;
}
const peak = s => { const m = Math.max(0, ...s.map(x => x.n)); return m ? `<small class="peak">most in a day: ${fmt(m)}</small>` : ""; };
const plural = (n, one, many) => `${fmt(n)} ${n === 1 ? one : many}`;
const tile = (label, big, small) => `<div class="tile"><span>${label}</span><b>${big}</b><small>${small}</small></div>`;

function page(n) {
  const a = n.app, c = a.counts, w = n.website, d = n.downloads, g = n.github, u = n.uptime;
  const since = at => at ? Math.max(0, Math.round((Date.now() - new Date(at + ":00Z")) / 60000)) : null;
  const ago = since(u.at), linkAgo = since(u.linkAt);
  // GitHub's last real answer about the link stands for 6 hours. After that the page says it doesn't know.
  const linkKnown = linkAgo != null && linkAgo <= 360, linkBad = linkKnown && u.download === 0;
  const ok = u.site === 1 && !linkBad;
  // Another system's app is named only once it has a release.
  const others = d.systems.slice(1);
  const option = (label, x) => `<li><span class="name">${label}</span><span class="track"><i style="width:${x == null ? 0 : Math.max(2, Math.round(x * 100))}%"></i></span><b>${pct(x)}</b></li>`;
  return `<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>LordMouse in numbers</title>
<meta name="description" content="Public numbers for LordMouse: downloads, visits, and anonymous usage from Macs whose owners chose to share it.">
<meta name="robots" content="noindex">
<link rel="icon" href="/icon.png">
<style>
:root{--ink:#221A2E;--ink2:#5B4E66;--paper:#FFFBF1;--card:#fff;--line:#EDE3CC;--bar:#F59E1B;--track:#F6EEDB;--good:#1F9D55;--bad:#D93B3B;
--round:ui-rounded,"SF Pro Rounded",-apple-system,BlinkMacSystemFont,system-ui,sans-serif;--sans:-apple-system,BlinkMacSystemFont,"Segoe UI",system-ui,sans-serif}
@media (prefers-color-scheme:dark){:root{--ink:#F6F0E4;--ink2:#C5B9CF;--paper:#17121C;--card:#221B29;--line:#362C40;--track:#2E2638;--bar:#FFC23A}}
*{box-sizing:border-box}body{margin:0;background:var(--paper);color:var(--ink);font:16px/1.5 var(--sans)}
.wrap{max-width:1080px;margin:0 auto;padding:28px 22px 60px}
header{display:flex;align-items:center;gap:14px;flex-wrap:wrap}header img{width:44px;height:44px}
h1{font:800 clamp(28px,4vw,40px)/1.1 var(--round);margin:0;letter-spacing:-.02em}h2{font:700 21px var(--round);margin:0 0 14px;display:flex;align-items:baseline;justify-content:space-between;gap:10px;flex-wrap:wrap}.peak{font:500 13px var(--sans);color:var(--ink2)}
header p{margin:2px 0 0;color:var(--ink2)}header a.back{margin-left:auto;font-weight:600;color:inherit}
.tiles{display:grid;grid-template-columns:repeat(4,1fr);gap:14px;margin:26px 0}
.tile,.card{background:var(--card);border:1px solid var(--line);border-radius:20px;padding:18px 20px}
.tile span{display:block;color:var(--ink2);font-size:14px;font-weight:600}.tile b{display:block;font:800 34px/1.15 var(--round);margin:4px 0}.tile small{color:var(--ink2)}
.grid{display:grid;grid-template-columns:1fr 1fr;gap:14px;margin-bottom:14px}.full{grid-column:1/-1}
.chart{width:100%;height:auto;display:block}.chart rect{fill:var(--bar)}.chart text{font:12px var(--sans);fill:var(--ink2)}.chart .axis{stroke:var(--line)}
.list{list-style:none;margin:0;padding:0}.list li{display:grid;grid-template-columns:minmax(0,9.5em) 1fr auto;gap:12px;align-items:center;padding:5px 0}
.name{overflow:hidden;text-overflow:ellipsis;white-space:nowrap}.track{height:10px;border-radius:6px;background:var(--track);overflow:hidden}.track i{display:block;height:100%;background:var(--bar);border-radius:6px}
.list b{font-variant-numeric:tabular-nums;min-width:3ch;text-align:right}.empty{color:var(--ink2);margin:0}
.facts{display:grid;grid-template-columns:repeat(4,1fr);gap:10px;margin:0;padding:0;list-style:none}.facts li{background:var(--track);border-radius:14px;padding:10px 12px}.facts b{display:block;font:800 22px var(--round)}.facts span{font-size:13px;color:var(--ink2)}
.status{display:flex;align-items:center;gap:10px;font-weight:600}.dot{width:12px;height:12px;border-radius:50%;background:${ok ? "var(--good)" : u.at ? "var(--bad)" : "var(--ink2)"}}
.note{color:var(--ink2);font-size:14px}.note code{font-size:13px}footer{margin-top:28px;color:var(--ink2);font-size:14px}footer a{color:inherit}
@media (max-width:860px){.tiles{grid-template-columns:1fr 1fr}.grid{grid-template-columns:1fr}.facts{grid-template-columns:1fr 1fr}}
</style></head><body><div class="wrap">
<header><img src="/icon.png" alt=""><div><h1>LordMouse in numbers</h1><p>Public and updated every few minutes. No cookies, no IP addresses, nothing that identifies anyone.</p></div><a class="back" href="/">← lordmouse.com</a></header>

<section class="tiles">
${tile(others.length ? "Mac downloads" : "Downloads", fmt(d.total), `${fmt(d.last7)} in the last 7 days`)}
${tile("GitHub stars", fmt(g.stars), g.starsLast7 == null ? "counted a few times a day" : `${g.starsLast7 >= 0 ? "+" : ""}${fmt(g.starsLast7)} in the last 7 days`)}
${tile("Website visits", fmt(w.last30), `last 30 days · ${fmt(w.last7)} in the last 7`)}
${tile("Macs sharing usage", fmt(a.last30), `last 30 days · ${fmt(a.today)} today`)}
</section>

<section class="grid">
<div class="card"><h2>${others.length ? "Mac downloads" : "Downloads"} per day ${peak(d.daily)}</h2>${bars(d.daily, "Downloads per day, last 30 days")}<p class="note">From GitHub's own count of release files, without our own checks. ${others.map(x => `Not in here: ${plural(x.n, "download", "downloads")} for ${esc(x.k)}. `).join("")}${plural(d.clicks30, "click", "clicks")} on Download from the website in 30 days.</p></div>
<div class="card"><h2>Website visits per day ${peak(w.daily)}</h2>${bars(w.daily, "Website visits per day, last 30 days")}<p class="note">Home page visits in a browser, not robots. Counted without cookies.</p></div>
<div class="card full"><h2>Macs using LordMouse per day ${peak(a.daily)}</h2>${bars(a.daily, "Macs that sent usage counts per day, last 30 days", 1320)}<p class="note">Only Macs whose owners chose to share anonymous counts, so the real number is higher.</p></div>
</section>

<section class="grid">
<div class="card full"><h2>How requests went</h2><p class="note" style="margin-top:-8px">Last 30 days, from Macs that share counts.</p>
<ul class="facts">
<li><b>${fmt(c.request)}</b><span>requests</span></li>
<li><b>${pct(a.workedShare)}</b><span>of steps worked and were checked</span></li>
<li><b>${fmt(c.asked)}</b><span>times it asked first · ${fmt(c.declined)} said no</span></li>
<li><b>${fmt(c.answered)}</b><span>questions answered</span></li>
<li><b>${pct(c.request ? c.spoken / c.request : null)}</b><span>of requests spoken</span></li>
<li><b>${pct(c.request ? c.cloud / c.request : null)}</b><span>went to a cloud AI</span></li>
<li><b>${fmt(c.claudeCode)}</b><span>requests from Claude Code</span></li>
<li><b>${fmt(c.conversation)}</b><span>conversations</span></li>
<li><b>${fmt(c.phone)}</b><span>requests from a phone</span></li>
</ul></div>
<div class="card"><h2>Where visitors come from</h2>${list(w.sources)}</div>
<div class="card"><h2>Visitors' countries</h2>${list(w.countries, region)}</div>
<div class="card"><h2>AI people choose</h2>${list(a.ai, k => AIS[k] || k)}</div>
<div class="card"><h2>Options turned on</h2><ul class="list">${option("Sees the screen", a.options.sees)}${option("Speaks answers", a.options.speaks)}${option("Claude Code", a.options.mcp)}${option("Guide Mode", a.options.guide)}</ul></div>
<div class="card"><h2>App versions</h2>${list(a.versions)}</div>
<div class="card"><h2>macOS versions</h2>${list(a.macos, k => `macOS ${k}`)}</div>
<div class="card"><h2>Languages</h2>${list(a.languages, language)}</div>
<div class="card"><h2>Countries using the app</h2>${list(a.countries, region)}</div>
</section>

<section class="card"><h2>Is it up?</h2>
<p class="status"><span class="dot"></span>${u.at == null ? "Not checked yet." : ok ? (linkKnown ? "The website and the download link work." : "The website works. GitHub hasn't answered our checks of the download link lately.") : `Problem at the last check: ${u.site ? "" : "the website didn't load. "}${linkBad ? "The download link didn't work." : ""}`}</p>
<p class="note">Checked every 10 minutes${ago == null ? "" : `, last ${ago} min ago${u.ms ? ` (page loaded in ${fmt(u.ms)} ms)` : ""}`}. Up ${pct(u.last7)} of checks in the last 7 days.</p></section>

<footer>
<p><b>What the app sends, only if you agree.</b> Once a day: a random ID made on that Mac, the LordMouse and macOS versions, the language, which kind of AI is chosen, which options are on, how many days since sharing started, and how many requests there were and how they went. Never what anyone said, typed or saw, which apps they used, or their AI key or model. The server stores the country, not the address, and deletes these rows after about a year.</p>
<p><b>Website visits</b> are counted by a small script on the page, with no cookies and nothing stored on your device. Browsers that ask not to be tracked aren't counted.</p>
<p>Updated ${esc(n.updated.slice(0, 16).replace("T", " "))} UTC · <a href="/stats.json">JSON</a> · <a href="https://github.com/${REPO}/tree/main/stats">How this page works</a></p>
</footer>
</div></body></html>`;
}
