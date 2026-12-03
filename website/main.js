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
    // Each element carries its own translated text in data-versioned, with a {version} slot.
    const fill = (id) => {
      const el = document.getElementById(id);
      if (el && el.dataset.versioned) el.textContent = el.dataset.versioned.replace('{version}', version);
      return el;
    };
    const main = fill('dl-main');
    if (main) main.href = dmgUrl;
    const hero = document.getElementById('dl-hero');
    if (hero) hero.href = dmgUrl;
    fill('meta-download');
    fill('meta-hero');
  })
  .catch(() => { /* fallback: buttons already point at /releases */ });
