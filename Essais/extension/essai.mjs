// Un vrai Chrome, profil jetable, sans fenêtre : l'extension y est chargée puis actionnée comme par un clic.
import { spawn } from 'node:child_process'; import http from 'node:http'; import fs from 'node:fs'; import path from 'node:path';
// node essai.mjs exécutable dossier-de-travail dossier-de-l-extension
const [,, app, work, ext] = process.argv, lib = path.join(work, 'bibliotheque'), here = import.meta.dirname, matter = path.join(here, '../matiere'), bin = process.env.NAVIGATEUR || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const prof = path.join(work, 'profil'), box = path.join(lib, 'Courrier'); fs.rmSync(prof, { recursive: true, force: true }); fs.rmSync(lib, { recursive: true, force: true });
fs.mkdirSync(path.join(prof, 'NativeMessagingHosts'), { recursive: true }); fs.mkdirSync(lib, { recursive: true });
const wrap = path.join(work, 'hote.sh'); fs.writeFileSync(wrap, `#!/bin/bash\nMIND_LIBRARY="${lib}" exec "${app}" "$@"\n`, { mode: 0o755 });
fs.writeFileSync(path.join(prof, 'NativeMessagingHosts/io.github.livingtwice.mind.json'), JSON.stringify({ name: 'io.github.livingtwice.mind', description: 'essai', path: wrap, type: 'stdio', allowed_origins: ['chrome-extension://bodmoajeppoghjnjnmmmacbjmcfbmcjh/'] }));
const types = { html: 'text/html; charset=utf-8', jpg: 'image/jpeg' };
const web = http.createServer((q, r) => { const p = new URL(q.url, 'http://x').pathname, n = path.basename(p), f = n.endsWith('.jpg') ? path.join(matter, { grand: 'fractale', petit: 'rose', c: 'IMG_4031' }[n.slice(0, -4)] + '.jpg') : path.join(here, 'site', n); if (!fs.existsSync(f) || p === '/') { r.writeHead(404).end(); return } r.writeHead(200, { 'content-type': types[f.split('.').pop()] || 'text/plain', ...(q.url.includes('connexion') ? { 'set-cookie': 'abonne=1' } : {}) }); r.end(fs.readFileSync(f)) }).listen(0, '127.0.0.1');
await new Promise(r => web.on('listening', r)); const at = `http://127.0.0.1:${web.address().port}`;
const chrome = spawn(bin, ['--headless=new', '--remote-debugging-pipe', '--enable-unsafe-extension-debugging', '--no-first-run', '--no-default-browser-check', '--disable-sync', '--disable-background-networking', '--use-mock-keychain', `--user-data-dir=${prof}`, '--window-size=1200,900', 'about:blank'], { stdio: ['ignore', 'ignore', 'ignore', 'pipe', 'pipe'] });
let id = 0, rest = ''; const wait = new Map(), hear = [];
chrome.stdio[4].on('data', d => { rest += d; let i; while ((i = rest.indexOf('\0')) >= 0) { const m = JSON.parse(rest.slice(0, i)); rest = rest.slice(i + 1); if (m.id) { wait.get(m.id)?.(m); wait.delete(m.id) } else hear.forEach(f => f(m)) } });
const cdp = (method, params = {}, sessionId) => new Promise((ok, no) => { const n = ++id; const t = setTimeout(() => no(new Error('sans réponse : ' + method)), 15000); wait.set(n, m => { clearTimeout(t); m.error ? no(new Error(method + ' : ' + m.error.message)) : ok(m.result) }); chrome.stdio[3].write(JSON.stringify({ id: n, method, params, sessionId }) + '\0') });
const nap = ms => new Promise(r => setTimeout(r, ms)); let bad = 0; const check = (c, s) => { console.log((c ? '  ok ' : ' NON ') + s); if (!c) bad++ };
const letters = () => fs.existsSync(box) ? fs.readdirSync(box).filter(f => f.endsWith('.json')).sort().map(f => JSON.parse(fs.readFileSync(path.join(box, f)))) : [];
const arrive = async n => { for (let i = 0; i < 60; i++) { if (letters().length >= n) return true; await nap(100) } return false };
try {
  const { id: eid } = await cdp('Extensions.loadUnpacked', { path: ext }); check(eid === 'bodmoajeppoghjnjnmmmacbjmcfbmcjh', 'identifiant de l’extension ' + eid);
  const open = async u => { const { targetId } = await cdp('Target.createTarget', { url: u }); const { sessionId } = await cdp('Target.attachToTarget', { targetId, flatten: true }); await cdp('Runtime.enable', {}, sessionId); await nap(700); return { targetId, sessionId } };
  const js = async (s, expression) => (await cdp('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true }, s)).result.value;
  const press = async t => { const { targetInfos } = await cdp('Target.getTargets', { filter: [{ type: 'tab' }] }); const url = (await cdp('Target.getTargetInfo', { targetId: t })).targetInfo.url; return cdp('Extensions.triggerAction', { id: eid, targetId: targetInfos.find(x => x.url === url).targetId }) };
  const shot = async (s, name) => fs.writeFileSync(path.join(work, name + '.png'), Buffer.from((await cdp('Page.captureScreenshot', { format: 'png' }, s)).data, 'base64'));
  // 1. L'article réservé, lu par quelqu'un de connecté.
  const a = await open(at + '/article.html?connexion'); await js(a.sessionId, 'location.href="/article.html"'); await nap(900);
  await press(a.targetId); check(await arrive(1), 'un clic dépose la page'); const l0 = letters()[0] || {}; check(l0.kind === 'page' && l0.more === true && !l0.page && !!l0.title, 'la page part d’abord, avec son titre'); check(await arrive(2), 'son texte la suit'); const l1 = letters()[1] || {}; check(l1.kind === 'suite' && l1.url === l0.url && (l1.page?.text || 0) > 2000, `le texte réservé est dans le second pli : ${l1.page?.text} signes, ${l1.page?.blocks?.length} blocs`);
  await nap(250); check(await js(a.sessionId, '!!document.getElementById("mind-mot")'), 'le mot « Gardé dans Mind » paraît dans la page'); await shot(a.sessionId, 'mot'); check((await js(a.sessionId, 'location.pathname')) === '/article.html', 'l’onglet reste où il est');
  // 1 bis. Le temps du clic : le mot dans la page, puis le pli déposé. Mesuré sur une page longue.
  const c = await open(at + '/longue.html'); const n0 = letters().length; await js(c.sessionId, 'window.__t=0;new MutationObserver(()=>{if(!window.__t&&document.getElementById("mind-mot"))window.__t=performance.now()}).observe(document.documentElement,{childList:true})');
  const t0 = await js(c.sessionId, 'performance.now()'), w0 = Date.now(); await press(c.targetId); let kept = 0; for (let i = 0; i < 400 && !kept; i++) { if (letters().length > n0) kept = Date.now() - w0; else await nap(5) }
  const seen = Math.round(await js(c.sessionId, 'window.__t') - t0); check(seen > 0 && seen < 400, `le mot paraît en ${seen} ms`); check(kept > 0 && kept < 900, `la page est déposée en ${kept} ms`); await arrive(n0 + 2);
  // 1 ter. Une note et un tag depuis la page, puis un retour en arrière.
  const at2 = await js(c.sessionId, 'innerWidth'); const point = (type, x, y) => cdp('Input.dispatchMouseEvent', { type, x, y, button: type === 'mouseMoved' ? 'none' : 'left', clickCount: type === 'mouseMoved' ? 0 : 1 }, c.sessionId);
  await point('mouseMoved', at2 - 60, 44); await nap(250); await shot(c.sessionId, 'note'); await point('mousePressed', at2 - 190, 44); await point('mouseReleased', at2 - 190, 44); await cdp('Input.insertText', { text: 'à relire #essai' }, c.sessionId);
  for (const type of ['keyDown', 'keyUp']) await cdp('Input.dispatchKeyEvent', { type, key: 'Enter', code: 'Enter', windowsVirtualKeyCode: 13, text: type === 'keyDown' ? '\r' : undefined }, c.sessionId);
  await arrive(n0 + 3); const mot = letters()[n0 + 2] || {}; check(mot.kind === 'mot' && mot.text === 'à relire #essai' && mot.url.endsWith('/longue.html'), 'une note part depuis la page');
  for (const f of fs.readdirSync(box).sort().slice(n0)) fs.rmSync(path.join(box, f)); await cdp('Target.closeTarget', { targetId: c.targetId }); await cdp('Target.activateTarget', { targetId: a.targetId }); await nap(300);
  // 2. Un passage choisi.
  await js(a.sessionId, 'getSelection().selectAllChildren(document.querySelectorAll("p")[2])'); await press(a.targetId); check(await arrive(3), 'un passage choisi part seul'); check(letters()[2]?.kind === 'text' && letters()[2].text.startsWith('Il y avait'), `le pli porte le passage : ${JSON.stringify(letters()[2]).slice(0, 160)}`);
  // 3. La cueillette.
  const { targetInfos } = await cdp('Target.getTargets'); const sw = targetInfos.find(t => t.type === 'service_worker' && t.url.includes(eid)); const w = (await cdp('Target.attachToTarget', { targetId: sw.targetId, flatten: true })).sessionId;
  const b = await open(at + '/images.html'); await press(b.targetId); await arrive(5); const before = letters().length;
  await cdp('Runtime.evaluate', { expression: `chrome.tabs.query({}).then(t=>pick(t.find(x=>x.url?.includes('images.html'))))`, awaitPromise: true }, w); await nap(500); check(await js(b.sessionId, 'document.documentElement.lastElementChild.tagName') === 'DIV', 'la cueillette s’ouvre');
  const mid = async s => JSON.parse(await js(b.sessionId, `(()=>{const r=document.querySelector('${s}').getBoundingClientRect();return JSON.stringify([r.left+r.width/2,r.top+r.height/2])})()`));
  const click = async ([x, y]) => { for (const type of ['mouseMoved', 'mousePressed', 'mouseReleased']) await cdp('Input.dispatchMouseEvent', { type, x, y, button: type === 'mouseMoved' ? 'none' : 'left', clickCount: type === 'mouseMoved' ? 0 : 1 }, b.sessionId) };
  let n = before; for (const s of ['#un', '#deux', '#trois']) { await click(await mid(s)); check(await arrive(++n), `${s} est cueillie`) }
  await nap(300); await shot(b.sessionId, 'cueillette'); const got = letters().slice(before);
  check(got[0]?.src.endsWith('/grand.jpg'), 'la plus grande version part : ' + got[0]?.src); check((got[0]?.data || '').length > 100000, 'avec ses octets'); check(got[1]?.src.endsWith('/c.jpg') && got[1].title === 'Un fond', 'un fond de page aussi'); check(!got[2]?.src && (got[2]?.data || '').length > 5000, 'une image fabriquée par la page aussi');
  await click(await mid('#un')); await nap(500); check(letters().length === n, 'la même image ne part pas deux fois');
  await cdp('Input.dispatchKeyEvent', { type: 'keyDown', key: 'Escape', code: 'Escape', windowsVirtualKeyCode: 27 }, b.sessionId); await nap(200);
  await cdp('Input.dispatchMouseEvent', { type: 'mouseMoved', x: 5, y: 5 }, b.sessionId); check((await js(b.sessionId, '[...document.documentElement.children].filter(e => e.id !== "mind-mot").pop().tagName')) === 'BODY', 'Échap referme la cueillette');
  // 4. Le clic droit : une seule entrée, qui vise d'abord l'image, puis le passage, puis le lien. Le menu lui-même est au système : on appelle ce qu'il appelle.
  const evoke = async (page, info) => (await cdp('Runtime.evaluate', { expression: `chrome.tabs.query({}).then(t=>aim(${JSON.stringify(info)},t.find(x=>x.url?.includes('${page}')))).then(String,e=>'raté '+e)`, awaitPromise: true, returnByValue: true }, w)).result.value;
  let k = letters().length; await evoke('images.html', { mediaType: 'image', srcUrl: at + '/petit.jpg', linkUrl: at + '/article.html', frameId: 0 }); check(await arrive(k + 1), 'clic droit sur une image, même dans un lien'); check(letters()[k]?.kind === 'image' && (letters()[k].data || '').length > 5000 && !!letters()[k].mark, `l’image part avec ses octets : ${letters()[k]?.src}`);
  await cdp('Target.activateTarget', { targetId: a.targetId }); await js(a.sessionId, '(()=>{const p=document.querySelectorAll("p"),r=document.createRange();r.setStart(p[1],0);r.setEnd(p[2],1);getSelection().removeAllRanges();getSelection().addRange(r)})()');
  const line = await js(a.sessionId, 'String(getSelection()).replace(/\\s+/g," ")'); await evoke('article.html', { selectionText: line, frameId: 0 }); check(await arrive(k + 2), 'clic droit sur un passage surligné'); check(letters()[k + 1]?.kind === 'text' && letters()[k + 1].text.includes('\n'), 'le passage garde ses paragraphes');
  await evoke('article.html', { linkUrl: at + '/longue.html', frameId: 0 }); check(await arrive(k + 3), 'clic droit sur un lien'); check(letters()[k + 2]?.kind === 'link' && letters()[k + 2].url.endsWith('/longue.html'), 'le lien part seul');
  await js(a.sessionId, 'getSelection().removeAllRanges()'); await evoke('article.html', { frameId: 0 }); check(await arrive(k + 5), 'clic droit dans la page'); check(letters()[k + 3]?.kind === 'page' && letters()[k + 4]?.kind === 'suite', 'la page part, son texte la suit');
  // 5. Un objet en vente : son prix part avec la page, et la fiche entière la suit.
  const o = await open(at + '/objet.html'); k = letters().length; await press(o.targetId); check(await arrive(k + 2), 'un objet en vente se garde'); const g = letters()[k] || {}, h = letters()[k + 1]?.page || {};
  check(g.sells === 'oui' && g.price === '48.00 EUR' && g.brand === 'Atelier Brume', `le prix part avec la page : ${g.price}, ${g.brand}`); check(!!h.goods?.price && h.goods.sells === true, `la fiche la suit : ${h.goods?.price}`);
} catch (e) { check(false, String(e.message || e)) }
chrome.kill(); web.close(); console.log('échecs', bad); setTimeout(() => process.exit(bad), 300);
