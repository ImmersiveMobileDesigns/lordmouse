#!/usr/bin/env python3
"""Builds the LordMouse website into site/public. Needs only Python 3, which comes with Xcode's tools.

    python3 site/build.py           build
    python3 site/build.py --check   build in a temporary folder and compare it with site/public

Pages are in pages/, the frame around them is layout.html, and settings.json has the switches.
Inside a page:  {{name}} puts in a setting,  {{mouse awake}} draws the mouse,
<!--if claude_plan--> ... <!--end claude_plan--> is left out when that setting is false or "hidden".
"""
import filecmp, hashlib, html, json, pathlib, re, shutil, sys, tempfile

HERE = pathlib.Path(__file__).resolve().parent
SET = json.loads((HERE / "settings.json").read_text())
CHANGELOG = HERE.parent / "CHANGELOG.md"
SWITCHES = ("email_signup", "feedback_form", "demo_video")


def mouse(kind="awake"):
    """The mouse from the app icon (Resources/LordMouse.icon), in one drawing so it can blink, sleep or lose its crown."""
    crown = ('<g class="m-crown" transform="translate(463.8 218.6) rotate(26) scale(.42)">'
             '<g class="m-line" stroke-width="58"><path d="M-170 110L-196-70L-92 14L0-120L92 14L196-70L170 110Z"/><circle cx="-198" cy="-92" r="34"/><circle cy="-148" r="38"/><circle cx="198" cy="-92" r="34"/><rect x="-186" y="80" width="372" height="72" rx="30"/></g>'
             '<g fill="#FFD24A"><path d="M-170 110L-196-70L-92 14L0-120L92 14L196-70L170 110Z"/><circle cx="-198" cy="-92" r="34"/><circle cy="-148" r="38"/><circle cx="198" cy="-92" r="34"/></g>'
             '<rect x="-186" y="80" width="372" height="72" rx="30" fill="#E8901A"/><circle cy="116" r="24" fill="#D6264F"/><circle cx="-104" cy="116" r="17" fill="#fff"/><circle cx="104" cy="116" r="17" fill="#fff"/></g>')
    if kind == "uncrowned":
        crown = crown.replace("translate(463.8 218.6) rotate(26)", "translate(800 860) rotate(-14)")
    eye = ('<path d="M358 409q26 22 52 0" fill="none" class="m-tail" stroke-width="13"/>' if kind == "asleep" else
           '<circle cx="384" cy="407" r="23" class="m-eye"/><circle cx="392" cy="399" r="8" fill="#fff" class="m-glint"/>')
    return ('<svg class="mouse" viewBox="250 90 %d 860" aria-hidden="true" focusable="false">'
            '<path d="M583.7 872.5C603.7 942.5 733.7 942.5 743.7 862.5C749.7 808.5 693.7 792.5 675.7 834.5" fill="none" class="m-tail" stroke-width="24"/>'
            '<path d="M318 262V790L450 674L542 889L625 856L536 648H698Z" class="m-body" stroke-width="32"/>'
            '<circle cx="615" cy="377.5" r="104" class="m-body" stroke-width="30"/><circle cx="619" cy="377.5" r="60" fill="#F6A3B4"/>'
            '%s<circle cx="320" cy="266" r="36" class="m-nose" stroke-width="22"/>%s</svg>') % (660 if kind == "uncrowned" else 520, eye, crown)


def dots(right, wrong):
    """One small pointer per benchmark request. The misses point the wrong way."""
    one = '<svg viewBox="0 0 14 20"%s><path d="M1.5 1.5v14l3.4-3 2.4 5.6 2.4-1-2.4-5.5H12Z"/></svg>'
    return one % "" * right + one % ' class="miss"' * wrong


def switched(text):
    def keep(m):
        value = SET[m[1]]
        return m[2] if value and value != "hidden" else ""
    return re.sub(r"[ \t]*<!--if (\w+)-->\n?(.*?)<!--end \1-->\n?", keep, text, flags=re.S)


def inline(md):
    md = "".join(p if i % 2 else re.sub(r'"([^"]*)"', "“\\1”", p).replace("'", "’") for i, p in enumerate(re.split(r"(`[^`]+`)", md)))
    out = html.escape(md, quote=False)
    out = re.sub(r"`([^`]+)`", r"<code>\1</code>", out)
    out = re.sub(r"\*\*(.+?)\*\*", r"<b>\1</b>", out)
    return re.sub(r"\[([^\]]+)\]\((https?://[^)]+)\)", lambda m: '<a href="%s">%s</a>' % (m[2].replace(SET["site"], ""), m[1]), out)


def changelog():
    """CHANGELOG.md as HTML. Notes to ourselves (lines that start with >) stay out."""
    out, open_list = [], False
    for line in CHANGELOG.read_text().splitlines():
        if line.startswith("## "):
            if open_list: out.append("</ul></section>")
            name = line[3:].strip()
            title, note = ("Next version", "Not released yet") if name == "Unreleased" else (name.split(" — ") + [""])[:2]
            out.append('<section class="release"><h2 id="%s">%s</h2><p class="when">%s</p><ul>' % (
                re.sub(r"[^a-z0-9]+", "-", title.lower()), html.escape(title), html.escape(note[:1].upper() + note[1:])))
            open_list = True
        elif line.startswith("- ") and open_list:
            if "Claude plan" in line and not SET["claude_plan"]: continue
            out.append("<li>%s</li>" % inline(line[2:]))
    return "\n".join(out + ["</ul></section>"])


def tables(page):
    """On a phone each row of a .stack table becomes a block, so every cell needs its column's name, and roles that survive that."""
    def one(m):
        t = m[0]
        names = [re.sub(r"<[^>]+>", "", h).strip() for h in re.findall(r"<th scope=\"col\"[^>]*>(.*?)</th>", t, re.S)]
        def row(r):
            n = iter(names[1:])
            return re.sub(r"<td", lambda _: '<td role="cell" data-l="%s"' % html.escape(next(n)), r[0])
        t = re.sub(r"<tr>.*?</tr>", row, t, flags=re.S)
        for tag, role in (("<table", "table"), ("<thead", "rowgroup"), ("<tbody", "rowgroup"), ("<tr", "row"), ('<th scope="col"', "columnheader"), ('<th scope="row"', "rowheader")):
            t = re.sub(re.escape(tag) + r"(?=[ >])", '%s role="%s"' % (tag, role), t)
        return t
    return re.sub(r'<table class="stack.*?</table>', one, page, flags=re.S)


def build(out):
    if out.exists(): shutil.rmtree(out)
    shutil.copytree(HERE / "keep", out)
    shutil.copytree(HERE / "assets", out / "assets")
    for name in SWITCHES:
        if SET[name] not in ("hidden", "off", "on"): sys.exit('%s has to be "hidden", "off" or "on"' % name)
        if SET[name] == "on" and not SET[name + ("_file" if name == "demo_video" else "_address")]: sys.exit("%s is on but has no address or file" % name)
    layout, urls = (HERE / "layout.html").read_text(), []
    stamp = {p.relative_to(HERE).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest()[:8] for p in (HERE / "assets").rglob("*.*") if p.is_file()}
    for src in sorted((HERE / "pages").rglob("*.html")):
        head, body = src.read_text().split("\n---\n", 1)
        page = dict(re.split(r":\s*", l, maxsplit=1) for l in head.splitlines() if l.strip())
        name = src.relative_to(HERE / "pages").with_suffix("").as_posix()
        url = "/404.html" if name == "404" else "/" + re.sub(r"(^|/)index$", "", name).strip("/") + "/"
        url = url.replace("//", "/")
        top, _, rest = body.partition("<!--main-->")
        text = layout.replace("{{top}}", top).replace("{{main}}", rest)
        text = switched(text)
        for name_ in SWITCHES:      # an "off" place is shown, marked, and can't be used
            text = text.replace("{{%s_state}}" % name_, "" if SET[name_] == "on" else "disabled")
            text = re.sub(r"<!--when %s (\w+)-->(.*?)<!--/when-->" % name_, lambda m: m[2] if SET[name_] == m[1] else "", text, flags=re.S)
        text = text.replace("{{changelog}}", changelog() if "{{changelog}}" in text else "")
        text = re.sub(r"\{\{mouse(?: (\w+))?\}\}", lambda m: mouse(m[1] or "awake"), text)
        text = re.sub(r"\{\{dots (\d+) (\d+)\}\}", lambda m: dots(int(m[1]), int(m[2])), text)
        draft = page.get("draft") == "yes"
        values = {**{k: str(v) for k, v in SET.items()}, "title": page["title"], "description": page["description"], "url": SET["site"] + url,
                  "kind": page.get("kind", "page"), "robots": '<meta name="robots" content="noindex">\n' if draft or name == "404" else "",
                  "scripts": '<script src="/assets/try.js" defer></script>\n' if name == "index" else ""}
        text = re.sub(r"\{\{(\w+)\}\}", lambda m: html.escape(values[m[1]]) if m[1] in ("title", "description") else values[m[1]], text)
        text = text.replace('href="%s" data-nav' % url, 'href="%s" aria-current="page"' % url).replace(" data-nav", "")
        text = re.sub(r"/(assets/[\w./-]+)\"", lambda m: '/%s?%s"' % (m[1], stamp[m[1]]), tables(text))      # so browsers can keep these for a year
        dest = out / ("404.html" if name == "404" else url.strip("/") + "/index.html" if url != "/" else "index.html")
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_text(text)
        if not draft and name != "404": urls.append(SET["site"] + url)
    (out / "sitemap.xml").write_text('<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n' + "".join("  <url><loc>%s</loc></url>\n" % u for u in urls) + "</urlset>\n")
    (out / "robots.txt").write_text("User-agent: *\nDisallow: /api/\nDisallow: /relay/\n\nSitemap: %s/sitemap.xml\n" % SET["site"])
    return urls


def same(a, b):
    c = filecmp.dircmp(a, b)
    return not (c.left_only or c.right_only or filecmp.cmpfiles(a, b, c.common_files, shallow=False)[1]) and all(same(pathlib.Path(a) / d, pathlib.Path(b) / d) for d in c.common_dirs)


if __name__ == "__main__":
    if "--check" in sys.argv:
        with tempfile.TemporaryDirectory() as t:
            build(pathlib.Path(t) / "public")
            sys.exit(0 if same(pathlib.Path(t) / "public", HERE / "public") else "site/public is out of date. Run: python3 site/build.py")
    print("Built %d pages into %s" % (len(build(HERE / "public")), HERE / "public"))
