(() => {
  const abs = u => { try { return u ? new URL(u, location.href).href : '' } catch { return '' } };
  const clean = s => (s || '').replace(/\s+/g, ' ').trim();
  const meta = (...names) => { for (const n of names) { const e = document.querySelector(`meta[property="${n}"],meta[name="${n}"],meta[itemprop="${n}"]`); if (e && e.content) return clean(e.content) } return '' };
  const flat = j => Array.isArray(j) ? j.flatMap(flat) : j && typeof j === 'object' ? [j, ...flat(j['@graph'] || []), ...(j.mainEntity && typeof j.mainEntity === 'object' && !Array.isArray(j.mainEntity) ? flat(j.mainEntity) : [])] : [];
  const parse = t => { try { return JSON.parse(t) } catch { try { return JSON.parse(t.replace(/[\u0000-\u001f]+/g, ' ')) } catch { return [] } } };
  // Ce qui décrit la page passe devant ce qui décrit le site : la liste est coupée ensuite.
  const main = o => /Product|Recipe|Article|Posting|Book|Movie|Series|Album|Recording|Game|Listing|Apartment|House|Residence|Video|Restaurant|Hotel|Museum/.test(String(o['@type'])) ? 0 : 1;
  const ld = [...document.querySelectorAll('script[type="application/ld+json"]')].flatMap(s => flat(parse(s.textContent)))
    .map(o => { const c = { ...o }; delete c['@graph']; delete c.review; delete c.comment; return c }).sort((a, b) => main(a) - main(b)).slice(0, 14);
  // Les boutiques plus anciennes écrivent les mêmes données dans leurs balises.
  if (!ld.some(o => /Product/.test(String(o['@type'])))) {
    const said = (e, n) => { const x = e.querySelector(`[itemprop~="${n}"]`); return x ? clean(x.getAttribute('content') || x.getAttribute('datetime') || (x.tagName === 'IMG' && (x.currentSrc || x.src)) || (x.tagName === 'LINK' && x.href) || x.textContent) : '' };
    const e = [...document.querySelectorAll('[itemtype*="schema.org/Product"]')].find(e => said(e, 'price') || said(e, 'lowPrice'));
    if (e) ld.unshift({ '@type': 'Product', name: said(e, 'name'), brand: said(e, 'brand'), description: said(e, 'description').slice(0, 1200), color: said(e, 'color'), material: said(e, 'material'), gtin13: said(e, 'gtin13'),
      image: [...new Set([...e.querySelectorAll('[itemprop~="image"]')].map(i => abs(i.content || i.currentSrc || i.src || i.href)).filter(Boolean))].slice(0, 8),
      offers: { price: said(e, 'price') || said(e, 'lowPrice'), priceCurrency: said(e, 'priceCurrency'), availability: said(e, 'availability') } });
  }

  const bad = /comment|share|social|related|promo|newsletter|sidebar|cookie|consent|breadcrumb|advert|banner|subscribe|toolbar|menu|pagination|author-bio|recirc|outbrain|taboola|hatnote|homonymie|bandeau|navbox/i;
  // Un bandeau de consentement, une fenêtre posée par-dessus : jamais l'article, si long que soit leur texte.
  const veil = /gdpr|\bcmp\b|cmp[-_]|consent|cookie|didomi|onetrust|sp_message|truste|usercentrics|privacy[-_]?(wall|center|manager|pop|modal|banner)|cookiewall/i;
  const over = e => (e.getAttribute('role') === 'dialog' || e.getAttribute('role') === 'alertdialog' || e.getAttribute('aria-modal') === 'true' || e.tagName === 'DIALOG' || veil.test((typeof e.className === 'string' ? e.className : '') + ' ' + e.id)) && !e.querySelector('article,main');
  const skip = e => over(e) || /^(NAV|FOOTER|ASIDE|FORM|SCRIPT|STYLE|NOSCRIPT|BUTTON|SVG|IFRAME|HEADER|SELECT|TEMPLATE)$/i.test(e.tagName) || e.hidden || e.getAttribute('aria-hidden') === 'true' || (bad.test((typeof e.className === 'string' ? e.className : '') + ' ' + e.id) && !e.querySelector('article') && (e.textContent || '').length < 2500);

  // Le corps de l'article est l'ancêtre qui rassemble le plus de vrais paragraphes.
  // Les mentions légales sont longues et bien écrites, elles aussi : un texte qui n'est que cela laisse sa place au suivant.
  const law = /cookies?\b|consentement|consent\b|données (à caractère )?personnel|données vous concernant|données recueillies|informatique et libertés|\bRGPD\b|\bGDPR\b|personal data|privacy (policy|choices)|politique de confidentialité|finalités|traitements? de données|partners can use this|information about your activity|publicité personnalisée|personali[sz]ed advertising|annonceurs?\b|identifiants?\b/gi;
  const theme = (clean((document.querySelector('h1') || {}).textContent) + ' ' + document.title).search(law) >= 0;
  const legal = e => { if (theme) return false; const s = clean(e.innerText || e.textContent).slice(0, 40000), head = s.slice(0, 900); return (head.match(law) || []).length >= 3 || (s.match(law) || []).length * 420 > s.length };
  const score = new Map(), weight = new Map();
  for (const p of document.querySelectorAll('p,pre,blockquote')) {
    const n = clean(p.textContent).length; if (n < 45 || (!theme && (p.textContent.match(law) || []).length > 1)) continue;
    const links = [...p.querySelectorAll('a')].reduce((s, a) => s + a.textContent.length, 0);
    let value = Math.min(n, 900) * (1 - Math.min(1, links / n)), e = p.parentElement, k = 1;
    const way = []; let ok = true;
    while (e && e !== document.body) { if (skip(e)) { ok = false; break } way.push(e); e = e.parentElement }
    for (const e of way) { if (k > 0.1) { score.set(e, (score.get(e) || 0) + value * k); k *= 0.62 } if (ok) weight.set(e, (weight.get(e) || 0) + value) }
  }
  let root = document.querySelector('[itemprop="articleBody"]'), best = 0;
  if (!root || clean(root.textContent).length < 600) {
    root = null;
    for (const [e, s] of [...score].map(([e, s]) => [e, s * (e.closest('article,main,[role=main]') ? 1.35 : 1)]).sort((a, b) => b[1] - a[1]).slice(0, 14)) if (!legal(e)) { root = e; break }
    // Un article coupé en morceaux : on remonte tant que le parent apporte vraiment du texte.
    const home = root && root.closest('article,main,[role=main]');
    for (let e = root && root.parentElement, n = 0; e && e !== document.body && n < 7 && (!home || home.contains(e)); e = e.parentElement, n++) if ((weight.get(e) || 0) > (weight.get(root) || 0) * 1.5 && !legal(e)) root = e;
  }
  const blocks = [], seen = new Set();
  // Un texte et ce qui l'habille : gras, italique, code, liens. Chaque habit dit où il commence et combien il couvre.
  const habit = { B: 'b', STRONG: 'b', I: 'i', EM: 'i', CITE: 'i', VAR: 'i', DFN: 'i', CODE: 'c', KBD: 'c', SAMP: 'c', TT: 'c', SUP: 'u', SUB: 'd', MARK: 'm' };
  const mute = e => /^(SCRIPT|STYLE|NOSCRIPT|BUTTON|SVG|IFRAME|TEMPLATE|SELECT|INPUT|VIDEO|AUDIO)$/i.test(e.tagName) || e.hidden || (e.getAttribute('aria-hidden') === 'true' && !e.querySelector('math')) || (e.matches && e.matches('.mw-editsection,sup.reference,.noprint,.sr-only,.visually-hidden,.screen-reader-text,.headerlink,.anchor-link'));
  const rich = (root, without) => {
    let text = '', gap = false; const spans = [];
    const go = e => {
      for (const n of e.childNodes) {
        if (n.nodeType === 3) {
          for (const part of n.nodeValue.split(/([ \t\n\r\f]+)/)) { if (!part) continue; if (/^[ \t\n\r\f]+$/.test(part)) gap = text.length > 0 && !text.endsWith('\u2028'); else { if (gap) { text += ' '; gap = false } text += part } }
        } else if (n.nodeType === 1) {
          if (n.tagName === 'BR') { text = text.replace(/ +$/, '') + (text ? '\u2028' : ''); gap = false; continue }
          if (mute(n) || (without && without.test(n.tagName))) continue;
          const wall = /^(P|DIV|LI|TR|H[1-6])$/.test(n.tagName) && text && !text.endsWith('\u2028'); if (wall) { text += '\u2028'; gap = false }
          const from = text.length + (gap ? 1 : 0); go(n);
          const to = text.length, href = n.tagName === 'A' ? abs(n.getAttribute('href')) : '', s = /^https?:/.test(href) && href.split('#')[0] !== location.href.split('#')[0] ? href : habit[n.tagName];
          if (s && to > from && spans.length < 400) spans.push({ at: from, n: to - from, s });
        }
      }
    };
    go(root);
    const trimmed = text.replace(/[\s\u2028]+$/, ''), lead = trimmed.match(/^[\s\u2028]*/)[0].length;
    return { text: trimmed.slice(lead), spans: spans.map(s => ({ ...s, at: s.at - lead })).map(s => ({ ...s, n: Math.min(s.n, trimmed.length - lead - s.at) })).filter(s => s.at >= 0 && s.n > 0) };
  };
  // Un texte séparé par des lignes vides est fait de plusieurs paragraphes.
  const cut = r => { const out = []; let at = 0; for (const part of r.text.split(/(\u2028{2,})/)) { if (part && !/^\u2028+$/.test(part)) out.push({ text: part, spans: r.spans.filter(s => s.at < at + part.length && s.at + s.n > at).map(s => { const a = Math.max(s.at, at), b = Math.min(s.at + s.n, at + part.length); return { ...s, at: a - at, n: b - a } }) }); at += part.length } return out };
  // Ce qui n'est que lien compte à part : une page faite de liens est un sommaire, pas un article.
  let tied = 0, whole = 0, prose = 0;
  const add = (form, r, level, from) => {
    if (typeof r === 'string') r = { text: clean(r), spans: [] };
    const key = form + r.text; if (!r.text || seen.has(key)) return; seen.add(key);
    const linked = from && from.closest && from.closest('a[href]') ? r.text.length : r.spans.filter(s => s.s.length > 1).reduce((n, s) => n + s.n, 0);
    whole += r.text.length; tied += Math.min(r.text.length, linked); if (form === 'paragraph' && r.text.length > 110 && linked < r.text.length * 0.4) prose += r.text.length;
    const text = r.text.slice(0, 8000), spans = r.spans.filter(s => s.at + s.n <= text.length && !(form === 'heading' && s.s === 'b'));
    blocks.push({ form, text, file: '', l: linked / r.text.length, ...(spans.length ? { spans } : {}), ...(level ? { level } : {}) });
  };
  // La plus grande version que la page connaît d'une image, sans dépasser ce qui se voit.
  const finest = i => {
    const set = (i.srcset || i.dataset.srcset || (i.closest('picture') && i.closest('picture').querySelector('source[srcset]') || {}).srcset || '').split(/,\s+/).map(s => s.trim().split(/\s+/)).filter(a => a[0] && !a[0].startsWith('data:')).sort((a, b) => parseFloat(b[1] || 0) - parseFloat(a[1] || 0));
    const large = set.find(a => parseFloat(a[1]) <= 1800) || set[0];
    return abs((large && large[0]) || i.dataset.src || i.dataset.original || i.currentSrc || i.src);
  };
  const picture = (e, words) => {
    const i = e.tagName === 'IMG' ? e : e.querySelector('img'); if (!i) return;
    const src = finest(i);
    if (!src || src.startsWith('data:') || seen.has(src) || (i.naturalWidth > 1 && i.naturalWidth < 240) || (window.__mindDry ? parseInt(i.getAttribute('width')) < 160 : i.width && i.width < 160 && i.naturalWidth < 400)) return;
    seen.add(src);
    const c = (e.closest('figure') || e).querySelector && (e.closest('figure') || e).querySelector('figcaption'), r = c ? rich(c) : { text: clean(words || i.alt), spans: [] };
    blocks.push({ form: 'image', text: r.text.replace(/\u2028+/g, ' ').slice(0, 600), file: src });
  };
  const flat_ = e => !e.querySelector('p,div,ul,ol,table,h1,h2,h3,h4,h5,h6,blockquote,pre,figure,section,article,img,dl');
  const list = (e, depth) => {
    let n = 0;
    for (const l of e.children) {
      if (l.tagName === 'UL' || l.tagName === 'OL') { list(l, depth + 1); continue }
      if (l.tagName !== 'LI' || skip(l)) continue;
      add(e.tagName === 'OL' ? 'number' : 'bullet', rich(l, /^(UL|OL|TABLE|FIGURE|PRE)$/), depth, l); n++;
      for (const i of l.querySelectorAll(':scope img')) picture(i);
      for (const s of l.querySelectorAll(':scope > ul, :scope > ol, :scope > * > ul, :scope > * > ol')) list(s, depth + 1);
    }
    return n;
  };
  const table = e => {
    if (/infobox|navbox|metadata|ambox|sidebar|toc/i.test(e.className)) return true;
    const rows = [...e.rows].map(r => [...r.cells]), cols = Math.max(0, ...rows.map(r => r.length));
    if (cols < 2 || cols > 9 || rows.length < 2 || e.querySelector('table,ul,h1,h2,h3,pre') || rows.some(r => r.some(c => clean(c.textContent).length > 260))) return false;
    for (const r of rows.slice(0, 80)) {
      let text = ''; const spans = [];
      r.forEach((c, i) => { const x = rich(c); const t = x.text.replace(/\u2028+/g, ' '); if (i) text += '\t'; if (c.tagName === 'TH' && t) spans.push({ at: text.length, n: t.length, s: 'b' }); for (const s of x.spans) spans.push({ ...s, at: s.at + text.length }); text += t });
      if (text.trim()) blocks.push({ form: 'paragraph', text, file: '', level: -cols, ...(spans.length ? { spans } : {}) });
    }
    return true;
  };
  const walk = (e, depth) => {
    if (blocks.length > 900 || depth > 40) return;
    for (const c of e.children) {
      if (skip(c) || mute(c)) continue;
      const t = c.tagName;
      if (/^H[1-6]$/.test(t)) add('heading', rich(c), +t[1], c);
      else if (t === 'P') { for (const i of c.querySelectorAll('img')) picture(i); for (const r of cut(rich(c, /^(FIGURE)$/))) add('paragraph', r, 0, c) }
      else if (t === 'BLOCKQUOTE') { for (const r of cut(rich(c))) add('quote', r, 0, c) }
      else if (t === 'PRE') { const s = c.innerText.replace(/\s+$/, ''); if (s) blocks.push({ form: 'code', text: s.slice(0, 5000), file: '' }) }
      else if (t === 'UL' || t === 'OL') list(c, 0);
      else if (t === 'DL') { for (const d of c.children) if (d.tagName === 'DT') { const r = rich(d); add('paragraph', { text: r.text, spans: [{ at: 0, n: r.text.length, s: 'b' }] }, 0, d) } else if (flat_(d)) add('paragraph', rich(d), 0, d); else walk(d, depth + 1) }
      else if (t === 'TABLE') { if (!table(c)) walk(c, depth + 1) }
      else if (t === 'FIGURE' || t === 'IMG' || t === 'PICTURE') { const pre = t === 'FIGURE' && c.querySelector('pre'); if (pre) blocks.push({ form: 'code', text: pre.innerText.replace(/\s+$/, '').slice(0, 5000), file: '' }); else if (t === 'FIGURE' && c.querySelector('table')) table(c.querySelector('table')); else if (t === 'FIGURE' && c.querySelectorAll('img').length > 1) c.querySelectorAll('img').forEach(i => picture(i)); else picture(c); if (t === 'FIGURE' && !c.querySelector('img,pre,table') && c.querySelector('blockquote,p')) walk(c, depth + 1) }
      else if (flat_(c)) { const r = rich(c); if (r.text.length > (e === root ? 60 : 120)) for (const x of cut(r)) add('paragraph', x, 0, c) }
      else walk(c, depth + 1);
    }
  };
  if (root) walk(root, 0);
  // Les vieilles pages n'ont pas de paragraphes, seulement des retours à la ligne.
  if (blocks.reduce((s, b) => s + b.text.length, 0) < 500) {
    let host = document.body, more = host;
    while (more) { host = more; more = [...host.children].find(e => !skip(e) && (e.innerText || '').length > (document.body.innerText || '').length * 0.7); }
    const parts = cut(rich(host)).filter(r => r.text.length > 40), all = parts.reduce((s, r) => s + r.text.length, 0);
    if (parts.length > 3 && all > 1800 && all / parts.length > 110) { blocks.length = 0; seen.clear(); tied = whole = prose = 0; parts.forEach(r => add('paragraph', r, 0, host)); }
  }
  const h1 = clean((document.querySelector('h1') || {}).textContent);
  // Ce qui entoure l'article sans en être : date et mots-clés au-dessus, inscription à la lettre, autres titres à la fin.
  const isText = b => /[\p{L}\p{N}]/u.test(b.text), wide = b => b.form === 'paragraph' && b.text.length > 110;
  const strip = f => { for (let i = blocks.length - 1; i >= 0; i--) if (f(blocks[i], i)) blocks.splice(i, 1) };
  strip(b => b.form !== 'image' && b.form !== 'code' && !isText(b));
  blocks.forEach(b => { if (b.form === 'image') b.text = b.text.replace(/\s*\((large preview|agrandir)\)\s*/i, '').replace(/^(image|photo|illustration)$/i, '') });
  strip((b, i) => b.form === 'image' && i > 0 && blocks[i - 1].form === 'image' && b.text.length > 12 && blocks[i - 1].text === b.text);
  strip(b => b.form === 'paragraph' && b.text.length < 40 && /^(nos réseaux|suivre .* sur|suivez.nous|follow us( on)?|partager|share)\s*:?$/i.test(b.text));
  strip((b, i) => i < 9 && b.form === 'paragraph' && b.text.length < 90 && /^(par |by |publié|published|mis à jour|updated|posted|temps de lecture|reading time)/i.test(b.text));
  // Un article coupé par un péage le dit à la fin. On garde ce que la page montre, et l'on sait qu'il manque une suite.
  const toll = /réservée? aux abonnés|il vous reste [\d.,]+ ?%|subscribers? only|to (continue|keep) reading|continue reading (this|with|for)|lire la suite \?|already a subscriber|déjà abonné/i;
  let locked = !blocks.slice(0, -10).some(b => toll.test(b.text)) && blocks.slice(-10).some(b => b.text.length < 260 && toll.test(b.text)) || (blocks.length < 4 && !!document.querySelector('[class*="paywall" i],[id*="paywall" i]'));
  const call = /newsletter|abonn(ez|é)|réservée? aux|il vous reste|écran d.accueil|inscri(vez|re|vant)|connectez-vous|se connecter|débloque|envie de lire|clin d.œil|suivez-nous|follow us|sign (up|in)|subscrib/i;
  const trim = () => { while (blocks.length > 1 && (b => b.form !== 'image' && b.form !== 'code' && b.text.length < 220 && call.test(b.text) || /^sans engagement/i.test(b.text))(blocks[blocks.length - 1])) { if (blocks.length < 14 && toll.test(blocks[blocks.length - 1].text)) locked = true; blocks.pop() } };
  trim();
  const gate = blocks.length < 7 && /vérification de sécurité|just a moment|attention required|access (is )?(denied|blocked)|accès (refusé|bloqué)|verify(ing)? (that )?you are (a )?human|are you a robot|êtes pas un robot|enable javascript and cookies|unusual traffic/i.test(h1 + ' ' + document.title + ' ' + blocks.map(b => b.text).join(' '));
  if (gate) blocks.length = 0;
  const first = blocks.findIndex(wide);
  if (first > 0) strip((b, i) => i < first && ((b.form === 'bullet' || b.form === 'number') && b.text.length < 60 || b.form === 'paragraph' && b.text.length < 60 && (/\bmin(utes?)?\b|^(by|par)\b|\d{4}|^(share|partager|publié|published|updated|mis à jour)/i.test(b.text) || (b.spans || []).some(s => s.s.length > 1 && s.n > b.text.length * 0.6))));
  const letter = /newsletter|subscribe|sign up|abonnez|s.abonner|inscrivez|inscription à la|access options|get (unlimited )?access/i;
  for (let i = 0; i < blocks.length; i++) if (blocks[i].form === 'heading' && letter.test(blocks[i].text) && blocks[i].text.length < 70) { let n = 1; while (n < 8 && blocks[i + n] && blocks[i + n].form === 'paragraph' && blocks[i + n].text.length < 140) n++; blocks.splice(i--, n) }
  const aside_ = /^(lire|voir|écouter|read|see|watch)\s*(aussi|également|also|more|next|plus)\b|^(à lire|à voir)\b|^(related|recommended)\s*:|^(article réservé|offrir (l.article|cet article)|partager sur|share (this|on)|reprints and permissions|download references)/i;
  strip(b => (b.form === 'paragraph' || b.form === 'heading') && b.text.length < 220 && aside_.test(b.text));
  const tail = blocks.findIndex((b, i) => b.form === 'heading' && i > blocks.length * 0.25 && i > 0 && /^(latest on|related (articles|stories|content|posts|reading)|subjects|jobs|recommended|you (may|might) also|more (from|on|stories)|read next|comments?$|commentaires|sur le même sujet|articles? (liés|similaires|associés)|dans la même rubrique|les plus lus|most (read|popular)|about the author$)/i.test(b.text));
  if (tail > 0 && !blocks.slice(tail).some(b => b.form === 'paragraph' && b.text.length > 400)) blocks.length = tail;
  // Une fin faite de liens et de vignettes annonce d'autres articles : elle ne fait pas partie de celui-ci.
  const start = blocks.findIndex(b => wide(b) && !(b.l > 0.5));
  if (start >= 0 && !/wikipedia\.org$/.test(location.hostname)) {
    let from = -1, all = 0, tie = 0;
    for (let i = blocks.length - 1; i > start; i--) {
      const b = blocks[i], n = b.form === 'image' ? 60 : b.text.length;
      if (b.form !== 'image' && !(b.l > 0.5) && (b.text.length > 260 || b.form === 'quote' || b.form === 'code')) break;
      all += n; tie += b.form === 'image' ? 30 : n * (b.l || 0);
      if (blocks.length - i >= 5 && tie / all > 0.45 && (b.l > 0.5 || b.form === 'heading' || b.form === 'image')) from = i;
    }
    if (from > 0) blocks.length = from;
  }
  trim(); blocks.forEach(b => delete b.l);
  while (blocks.length && (blocks[blocks.length - 1].form === 'heading' || blocks[blocks.length - 1].form === 'image' && !blocks.some((b, i) => i > blocks.length - 6 && i < blocks.length - 1 && wide(b)))) blocks.pop();
  while (blocks.length && blocks[0].form === 'heading' && clean(blocks[0].text).toLowerCase() === h1.toLowerCase()) blocks.shift();

  // L'ISBN se trouve dans les données de la page, ou à côté de son nom.
  const isbn = meta('books:isbn', 'book:isbn', 'isbn') || clean((document.querySelector('[itemprop="isbn"],[itemprop="gtin13"]') || {}).content || (document.querySelector('[itemprop="isbn"],[itemprop="gtin13"]') || {}).textContent) || (((document.body.innerText || '').match(/(?:ISBN|EAN)(?:-1[03])?[^0-9]{0,24}(97[89][- ]?(?:\d[- ]?){9}\d)/i) || [])[1] || '');
  const icon = [...document.querySelectorAll('link[rel~="icon"],link[rel="apple-touch-icon"]')].sort((a, b) => (b.rel.includes('apple') - a.rel.includes('apple')) || parseInt(b.sizes?.value || 0) - parseInt(a.sizes?.value || 0))[0];
  const biggest = [...document.images].filter(i => i.naturalWidth > 380 && i.naturalHeight > 260 && i.getBoundingClientRect().top < 1600).sort((a, b) => b.naturalWidth * b.naturalHeight - a.naturalWidth * a.naturalHeight)[0];
  const text = blocks.filter(b => b.form !== 'image').reduce((s, b) => s + b.text.length, 0);

  // Ce qu'un magasin montre sans toujours le publier : un bouton d'achat, un prix à côté du nom, d'autres vues de l'objet.
  const goods = (() => {
    try {
      const buy = /^(ajouter|acheter|commander|précommander)$|^(ajouter (cet article )?(au|à (mon|votre)) (panier|sac|cabas)|acheter (maintenant|cet article)|add to (cart|bag|basket|trolley)|buy( it)? now|pre-?order( now)?$|in den (warenkorb|einkaufswagen)|añadir (al carrito|a la cesta)|aggiungi al carrello)/i;
      const sells = [...document.querySelectorAll('button,input[type="submit"],[role="button"],a[class*="cart" i],a[class*="panier" i],a[class*="buy" i]')].slice(0, 700).some(b => buy.test(clean(b.innerText || b.value || b.getAttribute('aria-label'))));
      const cost = '(?:[€$£¥]|CHF|EUR|USD|GBP)\\s?\\d[\\d\\s.,\'’]*|\\d[\\d\\s.,\'’]*(?:€(?:\\s?\\d{2}(?!\\d))?|\\$|£|¥|CHF|EUR|USD|GBP|kr(?![a-z])|zł)';
      const h = document.querySelector('h1'), base = h ? h.getBoundingClientRect().bottom : 300;
      const seen = [...document.querySelectorAll('[class*="price" i],[class*="prix" i],[id*="price" i],[id*="prix" i],[data-testid*="price" i],[data-test*="price" i],[data-price]')].slice(0, 500).map(e => {
        const t = clean(e.innerText || ''), all = t.length < 60 ? t.match(new RegExp(cost, 'g')) || [] : []; if (all.length !== 1) return null;
        const r = e.getBoundingClientRect(), s = getComputedStyle(e); if (r.width < 6 || r.height < 6 || s.visibility === 'hidden') return null;
        const old = !!e.closest('s,del,strike,[class*="old" i],[class*="strike" i],[class*="crossed" i],[class*="barre" i],[class*="compare" i],[class*="original" i],[class*="price-was" i],[class*="was-price" i]') || /line-through/.test(s.textDecorationLine) || !!e.querySelector('s,del,strike');
        return { t: clean(all[0]), old, size: parseFloat(s.fontSize) || 12, gap: Math.abs(r.top - base) };
      }).filter(x => x && x.gap < 900);
      const amazon = /(^|\.)amazon\./.test(location.hostname), one = q => clean((document.querySelector(q) || {}).textContent);
      const best = seen.filter(x => !x.old).sort((a, b) => (b.size - b.gap / 50) - (a.size - a.gap / 50))[0], was = seen.filter(x => x.old).sort((a, b) => a.gap - b.gap)[0];
      const price = amazon ? one('#corePrice_feature_div .a-offscreen,#corePriceDisplay_desktop_feature_div .a-offscreen,.a-price .a-offscreen') || (best || {}).t : (best || {}).t;
      // Les autres vues se rangent autour de la plus grande.
      const hall = biggest && biggest.closest('[class*="gallery" i],[class*="carousel" i],[class*="slider" i],[class*="swiper" i],[class*="media" i],[id*="gallery" i],[class*="images" i],[class*="thumb" i]');
      let views = amazon ? [...document.querySelectorAll('script')].flatMap(s => [...(s.textContent.match(/"hiRes":"(https:[^"]+)"/g) || [])].map(m => m.slice(9, -1))) : [...(hall ? hall.querySelectorAll('img') : [])].filter(i => i.naturalWidth >= 300 || i.srcset || i.dataset.src).map(finest);
      views = [...new Set(views.filter(u => /^https?:/.test(u) && !/\.svg(\?|$)/.test(u)))].slice(0, 8);
      // Vingt lignes qui ne sont qu'un prix : c'est un rayon, pas un objet.
      const only = new RegExp('^\\W{0,3}(from |dès |à partir de )?' + '(' + cost + ')' + '\\W{0,3}$', 'i'), shelf = (document.body.innerText || '').split('\n').filter(l => l.length < 40 && only.test(clean(l))).length;
      if (!price && !sells && shelf < 10) return undefined;
      return { sells, shelf, price: price || '', was: (amazon ? one('.basisPrice .a-offscreen') : (was || {}).t) || '', brand: amazon ? one('#bylineInfo').replace(/^(marque|brand)\s*:\s*|^(visit the|visitez la boutique|visiter la boutique|accéder à la boutique)\s*/i, '').replace(/\s+store$/i, '') : '', stock: amazon ? one('#availability span') : '',
        score: amazon ? one('#acrPopover .a-icon-alt') : '', votes: amazon ? one('#acrCustomerReviewText') : '', images: views, intro: price ? clean((document.querySelector('main,[role=main]') || document.body).innerText).slice(0, 2600) : '' };
    } catch { return undefined }
  })();

  // Prépare la capture : sans bandeaux de consentement ni voiles.
  // Une page que quelqu'un regarde reste telle qu'elle est.
  if (!window.__mindPeek) for (const e of document.querySelectorAll('body *')) {
    const s = getComputedStyle(e);
    if ((s.position === 'fixed' || s.position === 'sticky') && (/cookie|consent|gdpr|didomi|onetrust|sp_message|cmp|privacy|modal|overlay|popup/i.test(e.className + ' ' + e.id) || (e.offsetHeight > innerHeight * 0.5 && e.offsetWidth > innerWidth * 0.6))) e.remove();
  }
  if (!window.__mindPeek) document.documentElement.style.overflow = 'visible', document.body.style.overflow = 'visible';
  return JSON.stringify({
    title: meta('og:title', 'twitter:title') || h1 || clean(document.title), heading: h1, page: clean(document.title),
    description: meta('og:description', 'description', 'twitter:description'), image: abs(meta('og:image', 'og:image:url', 'twitter:image', 'twitter:image:src')) || (biggest ? biggest.currentSrc || biggest.src : ''),
    site: meta('og:site_name', 'application-name'), author: meta('author', 'article:author', 'book:author', 'music:musician_description', 'twitter:creator'), type: meta('og:type'), published: meta('article:published_time', 'date'),
    price: meta('product:price:amount', 'og:price:amount', 'price'), currency: meta('product:price:currency', 'og:price:currency', 'priceCurrency'), brand: meta('product:brand', 'og:brand'), goods,
    isbn, icon: abs(icon && icon.href), url: location.href, height: Math.max(document.body.scrollHeight, document.documentElement.scrollHeight), text, prose, tied: whole ? tied / whole : 0, locked, gate, ld, blocks,
    links: window.__mindPeek ? undefined : [...new Set([...document.links].map(a => a.href.split('#')[0]))].slice(0, 700)
  });
})()
