// La cueillette : chaque image de la page se garde d'un clic. Échap pour finir.
(() => {
  if (window.__mindPick) { window.__mindPick(); return }
  const kept = new Map(), box = document.createElement('div'), root = box.attachShadow({ mode: 'closed' });
  root.innerHTML = `<style>:host{all:initial}*{box-sizing:border-box}
    .ring{position:fixed;z-index:2147483646;border:3px solid #F0592B;border-radius:12px;pointer-events:none;opacity:0;transition:all .16s ease-out}
    .ring b{position:absolute;right:8px;top:8px;padding:7px 13px;border-radius:16px;background:#F0592B;color:#fff;font:600 13px ui-rounded,system-ui}
    .done{position:absolute;z-index:2147483645;width:26px;height:26px;border-radius:50%;background:#F0592B;color:#fff;font:700 14px/26px system-ui;text-align:center;pointer-events:none;box-shadow:0 2px 8px rgba(0,0,0,.3)}
    .bar{position:fixed;z-index:2147483647;left:50%;bottom:24px;transform:translateX(-50%);display:flex;gap:14px;align-items:center;padding:11px 12px 11px 20px;border-radius:24px;background:rgba(255,255,255,.95);color:#1b1c24;font:italic 16px ui-serif,"New York",Georgia,serif;box-shadow:0 10px 34px rgba(0,0,0,.24)}
    button{all:unset;cursor:pointer;padding:7px 14px;border-radius:15px;background:#F0592B;color:#fff;font:600 13px ui-rounded,system-ui}button:focus-visible{outline:2px solid #1b1c24;outline-offset:2px}
    @media(prefers-color-scheme:dark){.bar{background:rgba(39,41,50,.96);color:#ecedf3}}</style>
    <div class="ring"><b>Garder</b></div><div class="bar" role="status"><span></span><button>Terminé</button></div>`;
  const ring = root.querySelector('.ring'), word = root.querySelector('.bar span'), tag = ring.querySelector('b');
  let now = null;
  const count = () => { const n = [...kept.values()].filter(Boolean).length; word.textContent = n ? (n > 1 ? `${n} images gardées` : 'Une image gardée') : 'Clique les images à garder' };
  // La plus grande version que la page connaît, pas la vignette affichée.
  const best = i => {
    const all = [...(i.srcset || '').matchAll(/(\S+)\s+([\d.]+)([wx])/g)].map(m => [m[1], m[2] * (m[3] === 'x' ? 1000 : 1)]).sort((a, b) => b[1] - a[1]);
    const link = i.closest('a[href]'), full = link && /\.(jpe?g|png|webp|gif|avif)(\?|$)/i.test(link.href) ? link.href : '';
    return new URL(full || i.dataset.oldHires || i.dataset.original || (all[0] || [])[0] || i.currentSrc || i.src, location.href).href;
  };
  const under = (x, y) => {
    for (const e of document.elementsFromPoint(x, y)) {
      if (e === box) continue;
      const r = e.getBoundingClientRect(); if (r.width < 70 || r.height < 70) continue;
      if (e.tagName === 'IMG' && (e.currentSrc || e.src)) return { e, src: best(e), title: e.alt || '' };
      if (e.tagName === 'VIDEO' && e.poster) return { e, src: e.poster, title: '' };
      const back = getComputedStyle(e).backgroundImage.match(/url\(["']?(.*?)["']?\)/); if (back && e !== document.body && e !== document.documentElement) return { e, src: new URL(back[1], location.href).href, title: e.getAttribute('aria-label') || '' };
    }
    return null;
  };
  const place = () => { if (!now) { ring.style.opacity = 0; return } const r = now.e.getBoundingClientRect(); Object.assign(ring.style, { left: r.left - 5 + 'px', top: r.top - 5 + 'px', width: r.width + 10 + 'px', height: r.height + 10 + 'px', opacity: 1 }); tag.textContent = kept.get(now.src) ? 'Gardée' : 'Garder' };
  const move = e => { now = under(e.clientX, e.clientY); place() };
  const stop = e => { e.preventDefault(); e.stopImmediatePropagation() };
  const press = e => { if (e.composedPath().includes(box)) return; if (under(e.clientX, e.clientY)) stop(e) };
  const click = async e => {
    if (e.composedPath().includes(box)) return;
    const hit = under(e.clientX, e.clientY); if (!hit) return; stop(e); now = hit; place();
    if (kept.has(hit.src)) return; kept.set(hit.src, false); tag.textContent = '…';
    const ok = await chrome.runtime.sendMessage({ cueillir: hit.src, title: hit.title || document.title }).catch(() => false);
    if (!ok) { kept.delete(hit.src); tag.textContent = 'Impossible'; word.textContent = 'Ouvre Mind, puis Réglages, Capture, pour relier ce navigateur.'; return }
    kept.set(hit.src, true); const r = hit.e.getBoundingClientRect(), d = document.createElement('div'); d.className = 'done'; d.textContent = '✓'; Object.assign(d.style, { left: r.left + scrollX + 8 + 'px', top: r.top + scrollY + 8 + 'px' }); root.append(d); count(); place();
  };
  const key = e => { if (e.key === 'Escape') { stop(e); end() } };
  const on = [['pointermove', move], ['pointerdown', press], ['mousedown', press], ['click', click], ['keydown', key], ['scroll', place]];
  const end = () => { on.forEach(([n, f]) => removeEventListener(n, f, true)); box.remove(); delete window.__mindPick };
  on.forEach(([n, f]) => addEventListener(n, f, true)); root.querySelector('button').onclick = end; window.__mindPick = end;
  // Le repère des images gardées suit la page : la boîte elle-même reste sans épaisseur, en haut du document.
  Object.assign(box.style, { position: 'absolute', left: 0, top: 0, width: 0, height: 0 }); count(); document.documentElement.append(box);
})()
