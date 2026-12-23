// Met une page de livre en colonnes, tourne les pages, retrouve et surligne des passages.
// Tourne dans un monde à part : les scripts du livre, eux, sont coupés.
(() => {
  const post = m => webkit.messageHandlers.mind.postMessage(m), root = document.documentElement, body = document.querySelector('body');
  if (!body || root.localName === 'parsererror' || document.querySelector('parsererror')) { post({ kind: 'broken' }); return; }
  const NS = 'http://www.w3.org/1999/xhtml', style = document.createElementNS(NS, 'style');
  (document.querySelector('head') || root).appendChild(style);
  let look = null, page = 0, pages = 1, gap = 80, step = 1, marks = [], ranges = [], ready = false, index = null, fixed = false, anchor = 0, turnOf = 0;

  // MARK: Texte du chapitre. Chaque caractère garde l'adresse de son nœud.
  const fold = c => { const n = c.normalize('NFD')[0].toLowerCase(); return n === '’' ? "'" : n; };
  function text() {
    if (index) return index;
    const walk = document.createTreeWalker(body, NodeFilter.SHOW_TEXT, n => n.parentElement && n.parentElement.closest('style,script,title') ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_ACCEPT);
    const nodes = [], starts = []; let n = 0;
    while (walk.nextNode()) { nodes.push(walk.currentNode); starts.push(n); n += walk.currentNode.data.length; }
    // Version sans espaces ni accents, pour retrouver un passage quelle que soit sa mise en page.
    const dense = [], map = [];
    nodes.forEach((t, i) => { const s = t.data; for (let k = 0; k < s.length; k++) { const c = s[k]; if (/\s|\u00ad/.test(c)) continue; dense.push(fold(c)); map.push(starts[i] + k); } });
    return index = { nodes, starts, length: n, dense: dense.join(''), map };
  }
  function spot(at) {
    const t = text(); let a = 0, b = t.nodes.length - 1;
    while (a < b) { const m = (a + b + 1) >> 1; if (t.starts[m] <= at) a = m; else b = m - 1; }
    return t.nodes.length ? [t.nodes[a], Math.min(t.nodes[a].data.length, Math.max(0, at - t.starts[a]))] : null;
  }
  function range(from, to) {
    const a = spot(from), b = spot(to); if (!a || !b) return null;
    const r = document.createRange(); r.setStart(a[0], a[1]); r.setEnd(b[0], Math.min(b[0].data.length, b[1] + 1)); return r;
  }
  const squeeze = s => [...s].filter(c => !/\s|\u00ad/.test(c)).map(fold).join('');
  function find(s, after = 0) {
    const t = text(), q = squeeze(s); if (!q) return null;
    const i = t.dense.indexOf(q, after); return i < 0 ? null : { range: range(t.map[i], t.map[i + q.length - 1]), at: i, end: i + q.length };
  }

  // MARK: Mise en page
  function css() {
    const o = look, wide = o.width, two = o.spread; gap = two ? 92 : 64; step = wide;
    const col = two ? (wide - 2 * gap) / 2 : wide - gap;
    return `
      html{width:${wide}px!important;height:${o.height}px!important;margin:0!important;padding:0!important;overflow:hidden!important;background:transparent!important;font-size:${o.size}px!important;-webkit-text-size-adjust:none}
      body{box-sizing:border-box!important;width:${wide - gap}px!important;max-width:none!important;min-width:0!important;height:${o.height}px!important;max-height:none!important;min-height:0!important;margin:0 ${gap / 2}px!important;padding:0!important;border:0!important;
        columns:auto!important;column-width:${col}px!important;column-gap:${gap}px!important;column-fill:auto!important;background:transparent!important;color:${o.ink}!important;font-size:1rem;line-height:1.62;
        font-family:${o.face}!important;-webkit-hyphens:auto;hyphens:auto;overflow-wrap:break-word;will-change:transform;-webkit-font-smoothing:antialiased;float:none!important;position:static!important}
      body *{background-color:transparent!important;max-width:100%}
      body :not(a){color:inherit!important}
      p,li,div,blockquote,h1,h2,h3,h4,h5,h6,td,th,dd,dt,em,i,b,strong,a{font-family:inherit!important}
      pre,code,tt{font-family:ui-monospace,monospace!important;white-space:pre-wrap}
      p,li,blockquote,dd{line-height:1.62!important;orphans:2;widows:2}
      p{text-align:${o.justify ? 'justify' : 'start'}}
      ${o.absolute ? 'p,li,dd,dt,td,th,blockquote,div,span{font-size:1rem!important}' : ''}
      h1,h2,h3,h4,h5,h6{line-height:1.25!important;break-after:avoid;-webkit-hyphens:none;hyphens:none;text-align:${'center'}}
      a,a *{color:${o.accent}!important;text-decoration:none!important}
      img,svg,video{max-width:100%!important;max-height:${Math.floor(o.height * 0.96)}px!important;object-fit:contain;break-inside:avoid;${o.dim ? 'filter:brightness(.82);' : ''}}
      figure,table{break-inside:avoid;margin-left:0;margin-right:0}
      table{font-size:.86em}
      hr{border:0;border-top:1px solid currentColor;opacity:.25}
      ::selection{background:${o.pick}}
      ::highlight(mind){background-color:${o.mark}}
      ::highlight(trouve){background-color:${o.found}}
      ${fixed ? 'body{column-width:auto!important;display:flex!important;align-items:center!important;justify-content:center!important;flex-direction:column}body img,body svg{max-height:${o.height}px!important;height:auto;width:auto}body svg{width:100%!important;height:${o.height}px!important}' : ''}`;
  }
  function measure() {
    const wide = body.scrollWidth; pages = fixed ? 1 : Math.max(1, Math.ceil((wide + gap - 2) / step));
  }
  // Décalage réel des pages, même au milieu d'un mouvement.
  const shift = () => gap / 2 - body.getBoundingClientRect().left;
  const place = r => { const b = r.getClientRects()[0] || r.getBoundingClientRect(); return Math.max(0, Math.min(pages - 1, Math.floor((b.left + shift() + 1) / step))); };
  // Une espace n'a pas toujours de place à l'écran : on prend le premier signe qui en a une.
  function solid(at) { const t = text(); let lo = 0, hi = t.map.length; while (lo < hi) { const m = (lo + hi) >> 1; if (t.map[m] < at) lo = m + 1; else hi = m; } return lo < t.map.length ? t.map[lo] : at; }
  // Le premier caractère visible sert de marque-page : la taille du texte peut changer, la phrase reste.
  function here() {
    const t = text(); if (!t.nodes.length || !ready) return 0;
    let a = 0, b = t.nodes.length - 1; const edge = page * step - shift() + 1;
    const left = i => { const r = document.createRange(); r.selectNodeContents(t.nodes[i]); const q = r.getClientRects(); return q.length ? q[q.length - 1].right : null; };
    while (a < b) { const m = (a + b) >> 1; let k = m, x = left(k); while (x === null && k < b) x = left(++k); if (x === null) { b = m; continue; } if (x > edge) b = m; else a = k + 1; }
    const node = t.nodes[a], n = node.data.length; let lo = 0, hi = n;
    const x = i => { const r = document.createRange(); r.setStart(node, i); r.setEnd(node, Math.min(n, i + 1)); return r.getBoundingClientRect().right; };
    while (lo < hi) { const m = (lo + hi) >> 1; if (x(m) > edge) hi = m; else lo = m + 1; }
    return solid(t.starts[a] + Math.min(lo, Math.max(0, n - 1)));
  }
  function tell(extra) { anchor = here(); post(Object.assign({ kind: 'page', page, pages, at: anchor, length: text().length }, extra || {})); }
  function show(p, smooth) {
    page = Math.max(0, Math.min(pages - 1, p));
    body.style.transition = smooth && !look.calm ? 'transform .42s cubic-bezier(.22,.8,.24,1)' : 'none';
    body.style.transform = `translate3d(${-page * step}px,0,0)`;
  }
  function paint() {
    ranges = marks.map(m => { const f = find(m); return f ? { text: m, range: f.range } : null; }).filter(Boolean);
    CSS.highlights.set('mind', new Highlight(...ranges.map(r => r.range)));
  }
  // Un livre dont les tailles sont figées en points ignore le réglage du lecteur : on le mesure, puis on l'ajuste.
  function calibrate() {
    const count = {}; let all = 0;
    for (const p of [...document.querySelectorAll('p,li,div')].filter(e => e.textContent.trim().length > 60 && !e.querySelector('p,div')).slice(0, 60)) { const s = parseFloat(getComputedStyle(p).fontSize); count[s] = (count[s] || 0) + p.textContent.length; all++; }
    if (!all) return;
    const main = parseFloat(Object.entries(count).sort((a, b) => b[1] - a[1])[0][0]);
    if (Math.abs(main / look.size - 1) < 0.04) return;
    body.style.setProperty('font-size', (look.size / main) + 'rem', 'important');
    const again = [...document.querySelectorAll('p,li,div')].find(e => e.textContent.trim().length > 60 && !e.querySelector('p,div'));
    if (again && Math.abs(parseFloat(getComputedStyle(again).fontSize) - main) < 0.2) { body.style.removeProperty('font-size'); look.absolute = true; style.textContent = css(); }
  }
  async function dress(o, to) {
    // Le marque-page est celui de la dernière page posée : pendant un changement de taille, l'écran ne dit plus rien de juste.
    const at = ready ? anchor : null, turn = ++turnOf; look = o;
    if (!root.lang) root.lang = root.getAttribute('xml:lang') || o.lang || 'fr';
    fixed = body.textContent.trim().length < 8 && document.querySelectorAll('img,svg').length === 1;
    body.style.removeProperty('font-size'); style.textContent = css(); calibrate();
    await Promise.race([Promise.all([document.fonts.ready, ...[...document.images].map(i => i.complete ? 0 : new Promise(d => { i.onload = i.onerror = d; }))]), new Promise(d => setTimeout(d, 900))]);
    if (turn !== turnOf) return;
    measure();
    if (at !== null) { ready = true; const r = range(solid(at), solid(at)); show(r ? place(r) : page, false); }
    else { show(0, false); ready = true; land(to || {}); }
    paint(); const kept = anchor; tell({ fresh: at === null }); if (at !== null) anchor = kept;
  }
  function land(to) {
    if (to.end) return show(pages - 1, false);
    if (to.anchor) { const e = document.getElementById(to.anchor) || document.getElementsByName(to.anchor)[0]; if (e) { const r = document.createRange(); r.selectNodeContents(e); return show(place(r.getClientRects().length ? r : e), false); } }
    if (to.passage) return void reveal(to.passage, to.words);
    if (to.at) { const r = range(solid(to.at), solid(to.at)); if (r) return show(place(r), false); }
    if (to.part) show(Math.round(to.part * (pages - 1)), false);
  }
  function reveal(passage, words) {
    const f = find(passage) || (words ? find(words) : null); if (!f) return false;
    let hit = f; if (words) { const w = find(words, f.at); if (w && w.at <= f.end) hit = w; }
    show(place(hit.range), false);
    CSS.highlights.set('trouve', new Highlight(hit.range)); setTimeout(() => CSS.highlights.delete('trouve'), 2600);
    return true;
  }
  let quiet = 0;
  function turn(by) {
    if (!ready) return;
    getSelection().removeAllRanges(); post({ kind: 'clear' });
    const to = page + by;
    if (to < 0 || to >= pages) { post({ kind: 'edge', by }); return; }
    show(to, true); tell();
  }

  // MARK: Gestes
  let sum = 0, last = 0, spent = false;
  addEventListener('wheel', e => {
    e.preventDefault(); const now = performance.now(), d = Math.abs(e.deltaX) > Math.abs(e.deltaY) ? e.deltaX : e.deltaY;
    if (now - last > 160) { sum = 0; spent = false; } last = now;
    // Un élan de trackpad ne tourne qu'une page.
    if (spent) return; sum += d; if (Math.abs(sum) > 26) { spent = true; turn(sum > 0 ? 1 : -1); }
  }, { passive: false });
  const box = r => { const b = r.getBoundingClientRect(), f = r.getClientRects()[0] || b; return { x: (f.left + f.right) / 2, y: f.top, bottom: b.bottom }; };
  let down = null;
  addEventListener('mousedown', e => { down = [e.clientX, e.clientY]; });
  addEventListener('mouseup', e => setTimeout(() => {
    const s = getSelection(), t = s.toString().trim();
    if (t.length > 1 && !s.isCollapsed) { post(Object.assign({ kind: 'select', text: t }, box(s.getRangeAt(0)))); return; }
    if (down && Math.hypot(e.clientX - down[0], e.clientY - down[1]) > 5) return;
    if (e.target.closest && e.target.closest('a')) return;
    const at = document.caretRangeFromPoint(e.clientX, e.clientY), m = at && ranges.find(r => r.range.isPointInRange(at.startContainer, at.startOffset));
    if (m) { post(Object.assign({ kind: 'select', text: m.text, kept: true }, box(m.range))); return; }
    post({ kind: 'clear' });
    if (e.clientX < step * 0.14) turn(-1); else if (e.clientX > step * 0.86) turn(1);
  }, 0));
  addEventListener('click', e => {
    const a = e.target.closest && e.target.closest('a'); if (!a) return;
    const href = a.getAttribute('href') || a.getAttributeNS('http://www.w3.org/1999/xlink', 'href'); if (!href) return;
    e.preventDefault(); e.stopPropagation();
    const word = a.textContent.trim(), call = /noteref|footnote/.test(a.getAttributeNS('http://www.idpf.org/2007/ops', 'type') || '') || /^[\[(]?([0-9]{1,4}|[*†‡]+|[a-z])[\])]?$/i.test(word);
    post(Object.assign({ kind: 'link', href: a.href.baseVal || a.href || href, raw: href, note: call }, box((() => { const r = document.createRange(); r.selectNodeContents(a); return r; })())));
  }, true);

  window.mind = {
    dress, turn, reveal,
    first() { show(0, true); tell(); }, last() { show(pages - 1, true); tell(); },
    land(to) { land(to); tell(); }, mark(list) { marks = list; if (ready) paint(); },
    unselect() { getSelection().removeAllRanges(); },
    // Le texte à lire à voix haute, depuis la page ouverte.
    rest() { const t = text(), a = here(); const r = range(a, Math.max(a, t.length - 1)); return r ? r.toString() : ''; }
  };
  post({ kind: 'loaded' });
})();
