// Which of the three contrasts shows an image best? Used by catalog-browser.html
// and map.html. Works on the thumbnails, so it costs about 40 KB an image.
//
// score = detail - clipping - colour speckle - colour cast
//   detail    how evenly brightness is spread (entropy, 0 to 1)
//   clipping  share of pixels lost to pure black or white
//   speckle   colour jumping between neighbouring pixels: noise, not surface
//   cast      the whole image tinted
// The weights were set by eye on 10 scenes and checked on 20 others: a rule of
// thumb for looking at pictures, not a measurement.
const Contrast = (() => {
  const VIEWS = ['q128', 'histeq', 'stretch'];
  const LABEL = { q128: 'Bright', histeq: 'Strong', stretch: 'Natural' };
  const HINT = { q128: 'q128: evened out in 128 steps', histeq: 'histeq: most detail, can exaggerate noise and colour', stretch: 'stretch: closest to the real tones' };

  function score(px, w, h) {   // RGBA bytes
    const hist = new Float64Array(32), n = w * h, L = new Float32Array(n), R = new Float32Array(n), B = new Float32Array(n);
    let seen = 0, clip = 0, r = 0, b = 0, jump = 0, pairs = 0;
    for (let i = 0; i < n; i++) {
      const p = 4 * i, l = 0.299 * px[p] + 0.587 * px[p + 1] + 0.114 * px[p + 2];
      L[i] = px[p] + px[p + 1] + px[p + 2] ? l : -1;   // -1: no data
      if (L[i] < 0) continue;
      R[i] = px[p] - l; B[i] = px[p + 2] - l;
      seen++; hist[Math.min(31, l >> 3)]++; r += R[i]; b += B[i];
      if (l < 6 || l > 249) clip++;
    }
    if (!seen) return -Infinity;
    for (let i = 0; i < n; i++) {
      if (L[i] < 0) continue;
      for (const j of [i % w < w - 1 ? i + 1 : -1, i + w < n ? i + w : -1]) {
        if (j < 0 || L[j] < 0) continue;
        jump += Math.abs(R[i] - R[j]) + Math.abs(B[i] - B[j]); pairs += 2;
      }
    }
    let detail = 0;
    for (const c of hist) if (c) detail -= c / seen * Math.log2(c / seen);
    return detail / 5 - 0.5 * clip / seen - 8 * jump / Math.max(1, pairs) / 255 - (Math.abs(r) + Math.abs(b)) / 2 / seen / 255;
  }

  const load = url => new Promise((ok, no) => { const i = new Image(); i.onload = () => ok(i); i.onerror = no; i.src = url; });
  const known = new Map();
  // thumbs: { q128: url, histeq: url, stretch: url }. Resolves to a view name;
  // stretch if the thumbnails cannot be read (another host, or missing)
  function best(thumbs) {
    const key = thumbs.q128;
    if (!known.has(key)) known.set(key, Promise.all(VIEWS.map(async v => {
      const i = await load(thumbs[v]), c = document.createElement('canvas');
      c.width = i.naturalWidth; c.height = i.naturalHeight;
      const g = c.getContext('2d', { willReadFrequently: true }); g.drawImage(i, 0, 0);
      return score(g.getImageData(0, 0, c.width, c.height).data, c.width, c.height);
    })).then(s => VIEWS[s.indexOf(Math.max(...s))]).catch(() => { known.delete(key); return 'stretch'; }));
    return known.get(key);
  }
  return { VIEWS, LABEL, HINT, score, best };
})();
if (typeof module !== 'undefined') module.exports = Contrast;
