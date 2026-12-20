# The LordMouse website

Plain files that any web server can host. `public/` is the finished site, and everything else here makes it. It isn't live: lordmouse.com still serves `docs/`.

## Look at it

```bash
python3 -m http.server 8080 --directory site/public
```

Then open http://localhost:8080. On your own computer nothing is counted and the download button doesn't download, because GitHub counts every request for the app. `/stats` gives a "not found" page there: it comes from a Cloudflare Worker, not from these files.

## Change it

```bash
python3 site/build.py
```

That needs only Python 3. Commit `public/` along with your change. `python3 site/build.py --check` says whether `public/` is up to date.

| Where | What |
| --- | --- |
| `pages/` | One file per page: a title, a description, then the page. `blog/` works the same way. |
| `layout.html` | The header and footer around every page |
| `settings.json` | Links, dates and the switches below |
| `assets/` | Styles, scripts and pictures. The build adds a code to each address, so browsers can keep them for a year. |
| `keep/` | Files copied from `docs/` that keep their old addresses: `/phone/`, `/llms.txt`, `/skill/SKILL.md`, `/icon.png`, `/social.png` |

The changelog page is made from `CHANGELOG.md`. Lines there that start with `>` are left out.

## Switches in `settings.json`

| Switch | Now | What it does |
| --- | --- | --- |
| `claude_plan` | `true` | Everything about using a Claude plan. `false` takes it off every page, the changelog included, except for “On from the start” on the privacy page. Change that one by hand. |
| `email_signup` | `"off"` | The sign-up form on Home. `"off"` shows it greyed out and marked, `"hidden"` leaves it out, `"on"` needs `email_signup_address`. |
| `feedback_form` | `"off"` | The form at the end of Help. The same three choices, with `feedback_form_address`. |
| `demo_video` | `"hidden"` | A video on Home. The same three choices, with `demo_video_file`, a file in `assets/`. Give it captions. |
| `checked` | a date | When the facts on the Compare page were last checked. Check them again before you change it. |
| `privacy_updated` | a date | Shown on the privacy page. Change it when that page changes. |

A form that is on sends a normal web form (`email`, or `message` and `email`) to its address. If that address is on another site, add it to `form-action` in the server settings below. Update the privacy page before you turn on either form: it says nothing about them yet.

To publish a blog post, remove `draft: yes` from its top, and the Draft labels in the post and in `pages/blog/index.html`.

## Keep it up to date

- Run `python3 site/build.py` again when `CHANGELOG.md` has changed.
- Copy `docs/phone/`, `docs/llms.txt` and `docs/skill/SKILL.md` into `keep/` again if they have changed, then build. `diff -r docs/phone site/keep/phone` shows any difference.
- Make the pictures of Setup again if Setup has changed. They are in `assets/img/`: `setup-allow`, `setup-press` and `setup-voice`, each light and dark, and the same three as `lordmouse-setup-….png` for the press kit.

## What the server has to do

- Serve `index.html` for a folder, and send `/privacy` on to `/privacy/`. `/phone` has to become `/phone/`, because that page finds its files from there.
- Answer with `404.html`, and the code 404, when there's nothing at an address.
- Leave `/stats`, `/stats.json`, `/api/*` and `/relay/*` alone. Cloudflare Workers answer those before a request reaches the server. That only works while lordmouse.com goes **through Cloudflare's proxy** (the orange cloud in its DNS settings). Without it, the public numbers and phone control stop working.
- Keep no IP addresses. The privacy page promises it, so access logs are off in the example.

The visit counter is the same as on the current page. It counts visits to Home and clicks on a download button, only on lordmouse.com.

The uptime check looks for the words "Download for Mac" on Home. Keep them.

### nginx

An example. Everything but the HTTPS parts and the redirects between addresses has been run on nginx 1.30.6: every page, the 404 page, the folder redirects and the headers work. Run `nginx -t` before you use it.

```nginx
map $uri $lordmouse_cache {
    default                  "no-cache";
    ~^/assets/               "public, max-age=31536000, immutable";
    ~\.(png|txt|md|xml)$     "public, max-age=3600";
}

server {
    listen 80;
    listen [::]:80;
    server_name lordmouse.com www.lordmouse.com;
    return 301 https://lordmouse.com$request_uri;
}

server {
    listen 443 ssl;
    listen [::]:443 ssl;
    http2 on;                               # before nginx 1.25.1: "listen 443 ssl http2;" and no line here
    server_name www.lordmouse.com;
    ssl_certificate     /etc/ssl/lordmouse/fullchain.pem;
    ssl_certificate_key /etc/ssl/lordmouse/privkey.pem;
    access_log off;
    return 301 https://lordmouse.com$request_uri;
}

server {
    listen 443 ssl;
    listen [::]:443 ssl;
    http2 on;
    server_name lordmouse.com;
    ssl_certificate     /etc/ssl/lordmouse/fullchain.pem;
    ssl_certificate_key /etc/ssl/lordmouse/privkey.pem;

    root /var/www/lordmouse/public;         # a copy of site/public
    index index.html;
    absolute_redirect off;
    server_tokens off;

    # The privacy page says no addresses are kept.
    access_log off;
    error_log /var/log/nginx/lordmouse.log crit;

    charset utf-8;
    charset_types text/plain text/css text/javascript application/javascript text/markdown application/xml;
    gzip on;
    gzip_vary on;
    gzip_types text/plain text/css text/javascript application/javascript text/markdown application/xml application/manifest+json;

    # Keep add_header lines here and in no location block: one inside a location replaces all of these.
    add_header Cache-Control $lordmouse_cache always;
    add_header Content-Security-Policy "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self'; media-src 'self'; manifest-src 'self'; connect-src 'self' wss://lordmouse.com; form-action 'self'; base-uri 'none'; frame-ancestors 'none'" always;
    add_header Referrer-Policy strict-origin-when-cross-origin always;
    add_header Strict-Transport-Security "max-age=31536000" always;
    add_header X-Content-Type-Options nosniff always;

    error_page 404 /404.html;
    location = /404.html { internal; }

    location / { try_files $uri $uri/ =404; }
    location ~ \.webmanifest$ { types { } default_type application/manifest+json; }
    location ~ \.md$          { types { } default_type text/markdown; }
}
```
