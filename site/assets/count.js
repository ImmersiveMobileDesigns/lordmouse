// Counts this visit and clicks on Download for the public numbers at /stats. No cookies, nothing stored on
// your device, and no IP address kept. Browsers that ask not to be tracked aren't counted.
// Only on lordmouse.com: a copy on another address, or on your own computer, sends nothing.
// The server (stats/worker.js) knows two things to count: "/" is a visit to Home, "/download" a click on Download.
(() => {
  if (location.hostname !== "lordmouse.com" || navigator.globalPrivacyControl || navigator.doNotTrack === "1" || !navigator.sendBeacon) return;
  const q = new URLSearchParams(location.search), src = q.get("ref") || q.get("utm_source") || "";
  const send = p => navigator.sendBeacon("/api/hit", JSON.stringify({ p, ref: document.referrer, src }));
  if (location.pathname === "/") send("/");
  document.querySelectorAll('a[href$="LordMouse.dmg"]').forEach(a => a.addEventListener("click", () => send("/download")));
})();
