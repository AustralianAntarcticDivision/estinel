// The bar across the top of every page. It also carries the place and date from
// one page to the next: a page sets window.estinelAt to a function giving any of
// { site, lon, lat, res, date } for what is on screen, and reads it back from the
// address it is opened with. What a page does not know comes from the last page.
(() => {
  const PAGES = [['map.html', 'Map'], ['strip.html', 'Coast', 'Casey to Shackleton coast'], ['catalog-browser.html', 'Images', 'Image browser']];
  const here = location.pathname.split('/').pop(), KEY = 'estinel-at';
  const style = document.createElement('style');
  style.textContent = `#estinel-nav { display: flex; flex-wrap: wrap; align-items: stretch; gap: 0 4px; padding: 0 12px; background: #111827; border-bottom: 1px solid #374151; font: 14px/1.4 system-ui, sans-serif; color: #f3f4f6; flex: none; }
    #estinel-nav strong { padding: 9px 10px 9px 0; } #estinel-nav a { color: #9ca3af; text-decoration: none; padding: 9px 10px 7px; border-bottom: 2px solid transparent; }
    #estinel-nav a:hover { color: #fff; } #estinel-nav a[aria-current] { color: #fff; border-color: #3b82f6; } #estinel-nav a:focus-visible { outline: 2px solid #93c5fd; outline-offset: -2px; }`;
  document.head.append(style);
  const last = () => { try { return JSON.parse(sessionStorage.getItem(KEY)) || {}; } catch { return {}; } };
  function address(page) {
    const now = window.estinelAt?.() || {}, at = { ...last(), ...now }; try { sessionStorage.setItem(KEY, JSON.stringify(at)); } catch {}
    const placed = Number.isFinite(at.lon) && Number.isFinite(at.lat);
    if (page === 'map.html' && placed) {      // the address the map itself writes
      const polar = at.lat < -60, r = Math.min(at.res || 60, 2000);
      return `${page}#${polar ? 3031 : 3857}/${at.lon.toFixed(4)}/${at.lat.toFixed(4)}/${r.toFixed(1)}/${(polar ? -at.lon * Math.PI / 180 : 0).toFixed(3)}/${at.date || 'now'}`;
    }
    const q = new URLSearchParams();
    if (page === 'catalog-browser.html' && at.site) { q.set('location', at.site); if (at.date) q.set('date', at.date); }
    if (page === 'strip.html' && placed) { q.set('at', `${at.lon.toFixed(4)},${at.lat.toFixed(4)}`); if (at.res) q.set('res', at.res.toFixed(1)); }
    return page + (q.size ? '?' + q : '');
  }
  const nav = document.createElement('nav'); nav.id = 'estinel-nav'; nav.ariaLabel = 'estinel pages';
  nav.append(Object.assign(document.createElement('strong'), { textContent: 'estinel' }));
  for (const [page, name, title = ''] of PAGES) {
    const a = Object.assign(document.createElement('a'), { href: page, textContent: name, title });
    if (page === here) { a.setAttribute('aria-current', 'page'); a.onclick = e => { if (!e.ctrlKey && !e.metaKey && !e.shiftKey) e.preventDefault(); }; }
    else for (const e of ['pointerenter', 'pointerdown', 'focus', 'click']) a.addEventListener(e, () => { a.href = address(page); });
    nav.append(a);
  }
  document.body.prepend(nav);
})();
