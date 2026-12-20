// Small things every page shares. Everything on the site also works without this file.
(() => {
  // Close the phone menu with Esc or a click elsewhere.
  const menu = document.querySelector(".menu");
  addEventListener("keydown", e => { if (e.key === "Escape" && menu.open) { menu.open = false; menu.querySelector("summary").focus(); } });
  addEventListener("click", e => { if (menu.open && !menu.contains(e.target)) menu.open = false; });

  // GitHub counts every request for the app as a download, so a copy of this site on your own computer never asks for it.
  const local = /^(localhost|127\.|\[::1\]|192\.168\.|10\.)|\.local$/.test(location.hostname) || location.protocol === "file:";
  const after = document.querySelector("[data-after-download]");
  document.querySelectorAll('a[href$="LordMouse.dmg"]').forEach(a => a.addEventListener("click", e => {
    if (local) e.preventDefault();
    if (!after) return;
    const how = document.createElement("a");
    how.href = "/download/#install"; how.textContent = "See the four steps";
    after.replaceChildren(local ? "This is a local copy of the site, so nothing was downloaded. " : "Downloading. Next, open it and drag LordMouse into Applications. ", how, ".");
  }));
})();
