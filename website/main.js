// Single-open FAQ accordion using <details>
document.querySelectorAll('.qa').forEach((d) => {
  d.addEventListener('toggle', () => {
    if (d.open) {
      document.querySelectorAll('.qa[open]').forEach((o) => { if (o !== d) o.open = false; });
    }
  });
});

// Populate download links from version.json
const REPO = 'https://github.com/qtld88/FilmCan';
fetch('/version.json')
  .then((r) => (r.ok ? r.json() : Promise.reject()))
  .then(({ version, tag, dmg }) => {
    const dmgUrl = `${REPO}/releases/download/${tag}/${dmg}`;
    // Localized templates come from data-versioned (filled per locale by
    // scripts/build_docs.py); English is the fallback.
    const setVersioned = (el, fallback) => {
      if (!el) return;
      const tpl = el.dataset.versioned || fallback;
      el.textContent = tpl.split('{version}').join(version);
    };
    const main = document.getElementById('dl-main');
    const hero = document.getElementById('dl-hero');
    if (main) { main.href = dmgUrl; setVersioned(main, '⬇ Download {version} (.dmg)'); }
    if (hero) { hero.href = dmgUrl; }
    setVersioned(document.getElementById('meta-download'), 'FilmCan {version}, universal, requires macOS 13 Ventura or later');
    setVersioned(document.getElementById('meta-hero'), 'FilmCan {version}, universal, macOS 13 Ventura or later');
  })
  .catch(() => { /* fallback: buttons already point at /releases */ });
