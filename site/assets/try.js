// The LordMouse bar on Home: a small copy that works on this page, by exact words, the way the app does without an AI.
// The wording and the rules follow Sources/LordMouseCore/Language.swift and Engine.swift. Nothing typed here is sent anywhere.
(() => {
  const ask = document.querySelector(".ask"), form = ask.querySelector("form"), box = form.querySelector("input");
  const out = ask.querySelector(".said"), chips = ask.querySelector(".chips"), root = document.documentElement;
  const calm = matchMedia("(prefers-reduced-motion: reduce)");
  let numbered = [], marks = [], clock = 0, pending = null;
  ask.hidden = false;

  const make = (tag, cls, text) => { const e = document.createElement(tag); if (cls) e.className = cls; if (text) e.textContent = text; return e; };
  const norm = s => s.toLowerCase().replace(/&/g, " and ").replace(/-/g, "").replace(/[^\p{L}\p{N}]+/gu, " ").trim();
  const clean = s => s.trim().replace(/^(?:(?:please|ok|okay|hey|now|just|can you|could you|would you|i want to|lets|let's)[, ]+)+/i, "").replace(/[, ]+(?:please|thanks|thank you)[.!]*$/i, "").replace(/[.!]$/, "");
  const small = new Set("a an the this that it my me now make do some just".split(" "));
  const bare = s => norm(s).split(" ").filter(w => !small.has(w)).join(" ");
  const name = e => (e.getAttribute("aria-label") || e.textContent).trim().replace(/\s+/g, " ");
  const seen = e => { const r = e.getBoundingClientRect(); return r.width > 1 && r.height > 1 && getComputedStyle(e).visibility !== "hidden"; };
  const controls = () => [...document.querySelectorAll("a[href], button:not(:disabled), summary")].filter(e => !ask.contains(e) && !e.classList.contains("skip") && seen(e));

  const say = (text, ok = true) => {
    const line = make("p", ok ? "out" : "out no"), i = make("i", "", ok ? "✓" : "✕");
    i.setAttribute("aria-hidden", "true"); line.append(i, make("span", "", text));
    out.replaceChildren(line); chips.hidden = true;
  };
  const wipe = () => { marks.forEach(m => m.remove()); marks = []; numbered = []; };
  const put = (e, cls, text) => {
    const r = e.getBoundingClientRect(), m = make("div", cls, text), g = cls === "mark" ? 7 : 0;
    m.setAttribute("aria-hidden", "true");
    m.style.left = Math.max(2, r.left + scrollX - g - (g ? 0 : 8)) + "px"; m.style.top = Math.max(2, r.top + scrollY - g - (g ? 0 : 8)) + "px";
    if (g) { m.style.width = r.width + g * 2 + "px"; m.style.height = r.height + g * 2 + "px"; }
    document.body.append(m); marks.push(m);
  };
  const ring = e => {
    wipe();
    const r = e.getBoundingClientRect();
    if (r.top < 0 || r.bottom > innerHeight - 160) e.scrollIntoView({ block: "center", behavior: calm.matches ? "auto" : "smooth" });
    put(e, "mark");
  };

  const press = e => {
    ring(e); say("Pressing " + name(e) + "…");
    setTimeout(() => {
      say("Pressed " + name(e));
      // The app itself is only fetched when a person clicks the real button.
      if (e.matches('a[href$="LordMouse.dmg"]')) location.href = "/download/"; else e.click();
      setTimeout(wipe, 900);
    }, calm.matches ? 350 : 800);
  };
  const sure = (e) => {
    const s = make("div", "sure"), row = make("div", "row"), no = make("button", "btn quiet", "Don’t do it"), yes = make("button", "btn", "Do it");
    no.type = yes.type = "button"; ring(e);
    row.append(make("span", "", "No answer in a minute means no."), no, yes);
    s.append(make("b", "", "Press " + name(e) + "?"), make("span", "dim", "On this page. This may be hard to undo."), row);
    out.replaceChildren(s); chips.hidden = true; no.focus({ preventScroll: true });
    pending = yesno => { clearTimeout(clock); pending = null; if (yesno) press(e); else { wipe(); say("Cancelled. Nothing was pressed.", false); } box.focus({ preventScroll: true }); };
    no.onclick = () => pending && pending(false); yes.onclick = () => pending && pending(true);
    clock = setTimeout(() => pending && pending(false), 60000);
  };
  const risky = e => / (delete|send|remove|buy|pay|erase|reset) /.test(" " + norm(name(e)) + " ");
  const act = e => risky(e) ? sure(e) : press(e);

  const find = words => {
    const all = controls(), want = [norm(words)], g = norm(words).match(/^(?:click|press|tap|hit|select|choose|pick|open|go to|show)(?: on)?(?: the)? (.+?)(?: button| link| page)?$/);
    if (g) want.push(g[1]);
    for (const w of want) { const hit = all.filter(e => norm(name(e)) === w || (e.dataset.also || "") === w); if (hit.length) return hit.find(e => { const r = e.getBoundingClientRect(); return r.top >= 0 && r.bottom < innerHeight; }) || hit[0]; }
    const b = bare(g ? g[1] : words);
    return b && all.find(e => bare(name(e)) === b);
  };
  const isDark = () => (root.dataset.theme || (matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light")) === "dark";
  const relabel = () => { chips.querySelector("[data-theme-chip]").textContent = isDark() ? "turn off dark mode" : "turn on dark mode"; };
  relabel(); matchMedia("(prefers-color-scheme: dark)").addEventListener("change", relabel);
  const theme = t => { wipe(); root.dataset.theme = t; relabel(); say(t === "dark" ? "Turned on dark mode for this page" : "Turned on light mode for this page"); };
  const roll = (y, text) => { wipe(); scrollTo({ top: y, behavior: calm.matches ? "auto" : "smooth" }); say(text); };

  const run = raw => {
    const s = clean(raw), n = norm(s); let m;
    if (!n) return;
    if (pending) { if (/^(yes|do it|go ahead)$/.test(n)) return pending(true); if (/^(no|dont do it|stop|cancel)$/.test(n)) return pending(false); pending(false); }
    if (n === "stop") { wipe(); return say("Stopped."); }
    if (/^(show|number|label) (the |me )?(numbers|labels|buttons|everything|things)$/.test(n)) {
      wipe();
      const list = controls().filter(e => { const r = e.getBoundingClientRect(), a = ask.getBoundingClientRect(); return r.top >= 0 && r.bottom <= innerHeight && !(ask.classList.contains("float") && r.bottom > a.top && r.left < a.right && r.right > a.left); });
      list.forEach((e, i) => put(e, "num", String(i + 1))); numbered = list;
      return list.length ? say("Numbered " + list.length + " things. Type a number, like “number 3”.") : say("I can’t see anything to number here.", false);
    }
    if (/^(hide|clear|remove) (the )?(numbers|labels)$|^no numbers$/.test(n)) { wipe(); return say("Numbers hidden."); }
    if ((m = n.match(/^(?:(?:click|press|tap|choose|pick|open) )?(?:number )?(\d+)$/))) {
      if (!numbered.length) return say("Say “show numbers” first, then pick one.", false);
      const e = numbered[m[1] - 1];
      return e ? act(e) : say("Pick a number from 1 to " + numbered.length + ".", false);
    }
    if (/^(make it dark|turn on dark mode|dark mode|go dark)$/.test(n)) return theme("dark");
    if (/^(make it light|turn on light mode|light mode|turn off dark mode)$/.test(n)) return theme("light");
    if (/^(scroll|scroll down|page down|go down)$/.test(n)) return roll(scrollY + innerHeight * .75, "Scrolled down");
    if (/^(scroll up|page up|go up)$/.test(n)) return roll(scrollY - innerHeight * .75, "Scrolled up");
    if (/^(scroll|go|back) to (the )?top$/.test(n)) return roll(0, "Scrolled to the top");
    if (/^(scroll|go) to (the )?bottom$/.test(n)) return roll(root.scrollHeight, "Scrolled to the bottom");
    if ((m = n.match(/^(?:where is|wheres|where are|where do i find|where can i find|show me where|how do i get to|how do i open) (?:the |to )?(.+?)(?: is| are)?$/))) {
      const e = find(m[1]);
      if (!e) return say("I can’t see " + m[1] + " on this page.", false);
      ring(e); return say("It’s here: " + name(e) + ". You asked where, so I pressed nothing.");
    }
    wipe();
    if (/\?$/.test(raw.trim()) || /^(what|which|who|when|why|how|is|are|does|do|can)\b/.test(n)) return say("I can’t answer questions without an AI, and this page has none. The app can, with the AI you choose.", false);
    const e = find(s);
    if (e) return act(e);
    say("I can only follow exact words here. Use the exact name of a button or link, like “press Features”. I pressed nothing.", false);
  };

  const go = words => {
    if (!ask.classList.contains("float")) ask.parentNode.style.minHeight = ask.parentNode.offsetHeight + "px";   // so the page doesn't jump when the bar lifts off
    ask.classList.add("float"); run(words); box.value = "";
  };
  form.addEventListener("submit", e => { e.preventDefault(); go(box.value); });
  chips.addEventListener("click", e => { const b = e.target.closest("button"); if (b) go(b.textContent); });
  const close = () => { if (pending) pending(false); wipe(); ask.classList.remove("float"); ask.parentNode.style.minHeight = ""; out.replaceChildren(); chips.hidden = false; };
  ask.querySelector(".x").addEventListener("click", () => { close(); box.focus(); });
  ask.addEventListener("keydown", e => { if (e.key === "Escape") { if (pending) pending(false); else close(); } });
  addEventListener("resize", wipe);

  // The one thing here that can really be deleted.
  const toy = document.querySelector(".toy"), drafts = toy.querySelector(".drafts"), bin = toy.querySelector("button"), full = drafts.textContent;
  toy.hidden = false;
  bin.addEventListener("click", () => {
    const gone = bin.dataset.gone === "1";
    drafts.textContent = gone ? full : "No drafts. They’re gone, but this page can bring them back.";
    bin.textContent = gone ? "Delete All" : "Bring Them Back"; bin.dataset.gone = gone ? "" : "1";
  });
})();
