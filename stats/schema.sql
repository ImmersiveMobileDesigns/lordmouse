-- LordMouse stats database (Cloudflare D1). No IP addresses, no cookies, nothing that names a person.

-- Anonymous daily counts from Macs whose owner chose to share them. id is a random ID made on that Mac.
CREATE TABLE IF NOT EXISTS pings (
  day TEXT NOT NULL, id TEXT NOT NULL,
  v TEXT, os TEXT, ai TEXT, lang TEXT, country TEXT, age INTEGER,
  sees INTEGER, speaks INTEGER, mcp INTEGER, guide INTEGER,
  counts TEXT NOT NULL DEFAULT '{}',
  PRIMARY KEY (day, id)
);

-- Visits to the home page and clicks on Download, counted per day, source and country.
CREATE TABLE IF NOT EXISTS views (
  day TEXT NOT NULL, path TEXT NOT NULL, source TEXT NOT NULL, country TEXT NOT NULL, n INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (day, path, source, country)
);

-- Every release file there has been, with GitHub's latest download count for it. Replacing a file gives the new one its
-- own id and a count from 0; the old row stays, so its downloads still add up. ours = downloads made by our own checks.
CREATE TABLE IF NOT EXISTS files (
  id INTEGER PRIMARY KEY, tag TEXT NOT NULL, asset TEXT NOT NULL, total INTEGER NOT NULL, ours INTEGER NOT NULL DEFAULT 0
);

-- Download totals at the end of each day, added up from files. Saved a few times a day.
CREATE TABLE IF NOT EXISTS downloads (
  day TEXT NOT NULL, tag TEXT NOT NULL, asset TEXT NOT NULL, total INTEGER NOT NULL,
  PRIMARY KEY (day, tag, asset)
);

-- Stars, forks and watchers on GitHub.
CREATE TABLE IF NOT EXISTS repo (
  day TEXT PRIMARY KEY, at TEXT NOT NULL, stars INTEGER, forks INTEGER, watchers INTEGER, issues INTEGER
);

-- Uptime checks of the website and the download link, every 10 minutes. download is -1 when GitHub gave no real answer.
CREATE TABLE IF NOT EXISTS checks (
  at TEXT PRIMARY KEY, site INTEGER NOT NULL, download INTEGER NOT NULL, ms INTEGER
);
