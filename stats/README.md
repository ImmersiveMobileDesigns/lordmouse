# LordMouse stats

The public numbers at [lordmouse.com/stats](https://lordmouse.com/stats) come from a small Cloudflare Worker, `worker.js`, with a D1 database, `schema.sql`.

| Path | What it does |
| --- | --- |
| `POST /api/ping` | Takes the app's anonymous daily counts, only from Macs whose owner said yes. Anything outside the expected fields is refused. |
| `POST /api/hit` | Counts a visit to the home page or a click on Download, sent by the script at the bottom of `docs/index.html`. Robots aren't counted. |
| `POST /api/github` | Takes star and download counts from `.github/workflows/uptime.yml`. Only accepted with the ID token GitHub signs for that workflow on `main`, checked against GitHub's published keys. |
| `GET /api/health` | Says the Worker is running. |
| `GET /stats`, `/stats.json` | The dashboard, and the same numbers as JSON. Cached for 5 minutes. |

Every 10 minutes a timer checks that the website loads and the download link works. GitHub sometimes turns away requests from Cloudflare's shared addresses, so the link is tried three times, and only a clear "not found" or a link that leads elsewhere counts as broken. GitHub allows only 60 requests an hour without a token from an address, and Cloudflare's addresses are shared, so the uptime workflow sends GitHub's numbers instead; the Worker reads them itself only if none have arrived for 6 hours.

## Counting downloads

- GitHub counts every request for a release file as a download, even one that asks only for its headers, and its count runs about 10 minutes behind. So neither check requests the file: the Worker follows only the first redirect, and the uptime workflow asks GitHub's API whether the file is there.
- GitHub starts a new file at 0, so replacing one would lose its downloads. The `files` table keeps a row for every file there has been, and the page shows them added up. Before replacing a file, run the uptime workflow once so its latest count is saved: `gh workflow run uptime.yml`.
- Files that end in `.sig` or `.txt` are saved but not counted: an app that updates itself may fetch a `.sig` beside the new version, and each update would count twice. A `.txt` holds only licences.
- A tag that is only a version, like `v0.1.0`, is the Mac app's. One with a name in front, like `name-v0.1.0`, is another system's, and the page and `downloads.systems` in `/stats.json` keep its downloads apart. `downloads.total` and the days are the Mac app's only.
- `files.ours` holds downloads that our own checks made before this was fixed. They are left out.

## What is kept

- **From the app:** a random ID made on that Mac, the LordMouse and macOS versions, the language, which kind of AI is chosen, which options are on, how many days since sharing started, and counts of requests and how they went.
- **From the website:** per day, the page, where the visitor came from (the site that linked, or a `?ref=` tag), and the country.
- The country comes from Cloudflare, worked out from the connection. IP addresses, cookies and user agents are never stored.
- Rows are deleted after about 400 days, uptime checks after 30.

The website stays on GitHub Pages and never goes through the Worker, so the site keeps working even if the Worker doesn't. The script on the page sends nothing for browsers that ask not to be tracked.

## Run it yourself

1. Create a D1 database and run `schema.sql` in it.
2. Upload `worker.js` as an ES module Worker with the database bound as `DB`.
3. Add a cron trigger `*/10 * * * *`, and routes for `your-domain/api/*` and `your-domain/stats*`.
4. Change `REPO`, `SITE` and `ACTION` at the top of `worker.js`.

To update one that already runs, upload only the new `worker.js`. The database, the cron trigger and the routes belong to the Worker's settings, so check that all three are still there afterwards. This folder has no `wrangler.toml`, so `npx wrangler deploy` has nothing to go by here.

`.github/workflows/uptime.yml` runs the same checks from GitHub every 15 minutes and emails when one fails.
