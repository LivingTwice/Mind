// Rien ne part sur Internet : tout passe à l'app Mind de ce Mac, par un canal que le navigateur réserve à cette extension.
const host = "io.github.livingtwice.mind";
const web = u => /^https?:\/\//i.test(u || "");

// Une seule entrée au clic droit, quoi que l'on vise : deux entrées, et le navigateur les cacherait dans un sous-menu. Le reste attend sous l'icône.
chrome.runtime.onInstalled.addListener(() => chrome.contextMenus.removeAll(() => {
  chrome.contextMenus.create({ id: "envoyer", title: "Envoyer sur Mind", contexts: ["page", "selection", "link", "image", "video", "editable"], documentUrlPatterns: ["https://*/*", "http://*/*"] });
  for (const [id, title] of [["ouvrir", "Ouvrir Mind"], ["site", "Garder le site entier"], ["pick", "Cueillir des images…"]]) chrome.contextMenus.create({ id, title, contexts: ["action"] });
}));

const run = (tab, func, ...args) => chrome.scripting.executeScript({ target: { tabId: tab.id }, func, args }).then(r => r[0] && r[0].result);
// Dans le cadre même où l'on a cliqué : une image ou un passage vit parfois dans une page posée dans la page.
const within = (tab, frame, func, ...args) => chrome.scripting.executeScript({ target: { tabId: tab.id, frameIds: [frame || 0] }, func, args }).then(r => r[0] && r[0].result);
const mark = () => crypto.randomUUID().slice(0, 13);

// Un petit mot dans la page, posé avant même que Mind réponde. Il s'efface seul ; « + » ou le survol y ajoute une note, des tags, ou un retour en arrière.
function tell(text, state, more) {
  let e = document.getElementById("mind-mot"), hold = e && e.__mind;
  if (!hold || !e.isConnected) {
    if (e) e.remove();
    e = document.createElement("div"); e.id = "mind-mot"; const root = e.attachShadow({ mode: "closed" });
    root.innerHTML = `<style>:host{all:initial}*{box-sizing:border-box}.m{position:fixed;z-index:2147483647;right:22px;top:22px;display:flex;align-items:center;gap:10px;min-height:44px;padding:0 18px;border-radius:22px;background:rgba(255,255,255,.95);color:#1b1c24;font:italic 16px/1.2 ui-serif,"New York",Georgia,serif;box-shadow:0 10px 34px rgba(0,0,0,.2),0 0 0 .5px rgba(0,0,0,.08);animation:in .26s cubic-bezier(.2,1.2,.4,1);transition:opacity .2s}
      i{flex:none;width:9px;height:9px;border-radius:50%;background:#F0592B;transition:background .2s}.wait i{animation:beat .7s ease-in-out infinite alternate}.no i{background:#A2A7B8}.more{display:none;align-items:center;gap:8px}.open .more{display:flex}
      input{all:unset;width:190px;padding:7px 12px;border-radius:14px;background:rgba(128,132,150,.14);font:14px ui-rounded,system-ui;color:inherit;cursor:text}input::placeholder{color:inherit;opacity:.5}
      button{all:unset;cursor:pointer;padding:6px 4px;font:600 12.5px ui-rounded,system-ui;opacity:.6}button:hover,button:focus-visible{opacity:1}
      .plus{display:none;width:24px;height:24px;margin-right:-8px;padding:0;border-radius:50%;background:rgba(128,132,150,.16);font:500 16px/23px ui-rounded,system-ui;text-align:center}.can .plus{display:block}.open .plus{display:none}
      @keyframes in{from{transform:translateY(-10px);opacity:0}}@keyframes beat{to{opacity:.35}}@media(prefers-color-scheme:dark){.m{background:rgba(39,41,50,.96);color:#ecedf3}}@media(prefers-reduced-motion:reduce){.m,.wait i{animation:none}}</style>
      <div class="m" role="status"><i></i><span></span><button class="plus" aria-label="Ajouter une note ou des tags">+</button><div class="more"><input placeholder="Une note, #un-tag…" aria-label="Ajouter une note ou des tags"><button class="undo">Annuler</button></div></div>`;
    const m = root.querySelector(".m"), word = root.querySelector("span"), field = root.querySelector("input"), undo = root.querySelector(".undo"), plus = root.querySelector(".plus"); let clock, over = false, extra = null;
    const leave = n => { clearTimeout(clock); clock = setTimeout(() => { if (over || root.activeElement === field) return; m.style.opacity = 0; setTimeout(() => e.remove(), 220) }, n) };
    const say = letter => { try { chrome.runtime.sendMessage({ mot: { ...extra, ...letter } }) } catch {} };
    const shut = () => { extra = null; m.classList.remove("open", "can") };
    m.onmouseenter = () => { over = true; if (extra) m.classList.add("open") }; m.onmouseleave = () => { over = false; if (!field.value) leave(900) };
    plus.onclick = () => { m.classList.add("open"); field.focus() };
    field.onblur = () => { if (!over) leave(900) };
    for (const t of ["keydown", "keypress", "keyup"]) field.addEventListener(t, k => { k.stopPropagation(); if (t === "keydown" && k.key === "Escape") { field.value = ""; field.blur(); over = false; leave(0) } if (t === "keydown" && k.key === "Enter" && field.value.trim()) { say({ kind: "mot", text: field.value.trim() }); field.value = ""; field.blur(); shut(); word.textContent = "Noté"; over = false; leave(1100) } });
    undo.onclick = () => { say({ kind: "oubli" }); shut(); m.classList.add("no"); word.textContent = "Oublié"; over = false; leave(1100) };
    e.__mind = hold = (text, state, more) => { word.textContent = text; m.classList.toggle("wait", state === "wait"); m.classList.toggle("no", state === "no"); if (state !== "ok") shut(); if (more) { undo.style.display = more.known ? "none" : ""; extra = { url: more.url, mark: more.mark, of: more.of }; m.classList.add("can"); if (over) m.classList.add("open") } leave(state === "wait" ? 9000 : state === "no" ? 4200 : 2600) };
    document.documentElement.append(e);
  }
  hold(text, state, more);
}
// Une page protégée, un PDF ou la boutique d'extensions n'acceptent aucun mot : l'icône le dit à leur place.
async function say(tab, text, state, more = null) {
  try { await run(tab, tell, text, state, more); } catch {
    if (state === "wait") return;
    chrome.action.setBadgeBackgroundColor({ color: state === "no" ? "#A2A7B8" : "#F0592B" }); chrome.action.setBadgeTextColor({ color: "#fff" });
    chrome.action.setBadgeText({ tabId: tab.id, text: state === "no" ? "!" : "✓" }).catch(() => {}); setTimeout(() => chrome.action.setBadgeText({ tabId: tab.id, text: "" }).catch(() => {}), 2600);
  }
}

// Donne la lettre à Mind. Si l'app n'est pas encore reliée au navigateur, elle s'ouvre et propose : l'ancien chemin.
async function send(tab, letter, quiet) {
  letter.mark = mark();
  try {
    const r = await chrome.runtime.sendNativeMessage(host, letter);
    if (!r || !r.ok) throw new Error("refus");
    if (!quiet) say(tab, r.known ? "Déjà dans Mind, remontée en tête" : { page: "Gardé dans Mind", image: "Image gardée", text: "Passage gardé", link: letter.whole ? "Mind lit le site entier" : "Lien gardé" }[letter.kind] || "Gardé", "ok", letter.whole ? null : { url: letter.url || "", mark: letter.mark, of: letter.kind, known: !!r.known });
    return true;
  } catch {
    if (quiet) return false;
    const { url, src, title, text, by, isbn, price, brand, image } = letter, at = letter.kind === "image" ? src : url;
    const uri = "mind://save?" + new URLSearchParams(Object.entries({ url: at, title, text, by, isbn, price, brand, image }).filter(([, v]) => v && String(v).length < 7000));
    say(tab, "Relie Mind : Réglages, Capture", "no");
    // Depuis la page elle-même : l'onglet reste où il est. Une page protégée passe par un onglet éphémère.
    try { await run(tab, u => { location.href = u; }, uri); } catch { const t = await chrome.tabs.create({ url: uri, active: false }); setTimeout(() => chrome.tabs.remove(t.id).catch(() => {}), 4000); }
    return false;
  }
}

// Le navigateur voit la vraie page : son titre, sa couverture, son ISBN, son prix. Rien ici n'oblige la page à se recomposer : c'est l'affaire de quelques millisecondes.
function look() {
  const flat = s => (s || "").replace(/\s+/g, " ").trim();
  const meta = (...names) => { for (const n of names) { const e = document.querySelector(`meta[property="${n}"],meta[name="${n}"],meta[itemprop="${n}"]`); if (e && e.content) return e.content.trim(); } return ""; };
  const text = s => flat((document.querySelector(s) || {}).textContent);
  const said = [...document.querySelectorAll('script[type="application/ld+json"]')].map(s => s.textContent), first = r => { for (const s of said) { const m = s.match(r); if (m) return m[1]; } return ""; };
  const front = document.querySelector("#landingImage,#imgBlkFront,#ebooksImgBlkFront");
  const image = (front && (front.dataset.oldHires || front.src)) || meta("og:image", "twitter:image");
  // Un objet en vente le dit dans ses données. Une page qui en présente vingt ne dit rien ici : son texte, lu ensuite, tranchera.
  const sells = /product/i.test(meta("og:type")) || said.some(s => /"@type"\s*:\s*\[?\s*"(?:https?:\/\/schema\.org\/)?Product(Group)?"/.test(s) && !/ItemList|CollectionPage/.test(s));
  const cost = meta("product:price:amount", "og:price:amount") || (sells ? first(/"(?:price|lowPrice)"\s*:\s*"?(\d[\d.,]*)/) : ""), unit = meta("product:price:currency", "og:price:currency") || (sells ? first(/"priceCurrency"\s*:\s*"([A-Z]{3})"/) : "");
  return {
    title: (text("#productTitle") || meta("og:title") || document.title).slice(0, 300), isbn: meta("books:isbn", "book:isbn", "isbn") || first(/"(?:isbn|gtin13)"\s*:\s*"?(97[89][\d-]{10,14})/),
    image: /^https?:/.test(image) ? image.slice(0, 900) : "", by: (text(".author a") || meta("book:author", "author")).slice(0, 120),
    price: (text(".a-price .a-offscreen") || flat(cost + " " + unit)).slice(0, 24), brand: meta("product:brand", "og:brand").slice(0, 60), sells: sells ? "oui" : "", text: String(getSelection()).trim().slice(0, 20000)
  };
}
// Le texte entier, tel que la personne l'a sous les yeux : abonnement et connexion compris.
async function read(tab) {
  try { await run(tab, () => { window.__mindPeek = 1; }); const [r] = await chrome.scripting.executeScript({ target: { tabId: tab.id }, files: ["reader.js"] }); const p = JSON.parse(r.result); return p.text > 300 || p.isbn || p.goods ? p : undefined; } catch { return undefined; }
}
// Deux plis : la page part aussitôt, elle est gardée même si l'onglet se ferme. Son texte entier la rejoint une fois lu.
async function page(tab, whole) {
  let seen = { title: tab.title }, open = false;
  say(tab, "Je garde…", "wait");
  try { seen = await run(tab, look) || seen; open = true; } catch {}
  if (seen.text && !whole) return send(tab, { kind: "text", url: tab.url, title: seen.title, by: seen.by, text: seen.text });
  if (!await send(tab, { kind: "page", url: tab.url, ...seen, text: "", more: open })) return false;
  if (open) chrome.runtime.sendNativeMessage(host, { kind: "suite", url: tab.url, page: await read(tab) }).catch(() => {});
  return true;
}

// La même image, dans la plus grande taille que la page connaît, avec le mot qui la décrit.
function grand(src) {
  const i = [...document.images].find(i => i.currentSrc === src || i.src === src); if (!i) return null;
  const at = u => { try { return new URL(u, location.href).href } catch { return "" } }, sets = [i.srcset, ...[...((i.closest("picture") || { querySelectorAll: () => [] }).querySelectorAll("source"))].map(s => s.srcset)];
  const all = sets.flatMap(s => [...(s || "").matchAll(/(\S+)\s+([\d.]+)([wx])/g)].map(m => [m[1], m[2] * (m[3] === "x" ? 1000 : 1)])).sort((a, b) => b[1] - a[1]);
  const link = i.closest("a[href]"), full = link && /\.(jpe?g|png|webp|gif|avif)(\?|$)/i.test(link.pathname + link.search) ? link.href : "";
  return { src: at(full || i.dataset.oldHires || i.dataset.original || (all[0] || [])[0] || src) || src, title: (i.alt || i.title || "").trim().slice(0, 200) };
}
// Une image que seul le navigateur peut lire (fabriquée par la page, ou réservée aux connectés) part avec ses octets.
async function bytes(src) {
  try {
    const u = new URL(src, location.href), own = u.origin === location.origin || /^(blob|data):$/.test(u.protocol);
    if (!own) return "";
    const b = await (await fetch(u.href, { credentials: "include" })).blob(); if (!/^image\//.test(b.type) || b.size > 40e6) return "";
    return await new Promise(done => { const f = new FileReader(); f.onload = () => done(String(f.result).split(",")[1] || ""); f.onerror = () => done(""); f.readAsDataURL(b); });
  } catch { return ""; }
}
async function image(tab, src, title, quiet, frame) {
  if (!quiet) say(tab, "Je garde…", "wait");
  if (!quiet) try { const big = await within(tab, frame, grand, src); if (big) { title = title || big.title; src = big.src; } } catch {}
  let data = ""; try { data = await within(tab, frame, bytes, src) || ""; } catch {}
  if (!data && !web(src)) { if (!quiet) say(tab, "Cette image ne se laisse pas prendre.", "no"); return false; }
  return send(tab, { kind: "image", src: web(src) ? src : "", data, url: tab.url, title: title || "", page: undefined }, quiet);
}
// Le menu ne donne le passage que sur une ligne : la page, elle, sait où sont ses paragraphes.
async function passage(tab, info) {
  let text = ""; try { text = (await within(tab, info.frameId, () => String(getSelection())) || "").trim(); } catch {}
  const flat = s => s.replace(/\s+/g, ""), said = (info.selectionText || "").trim();
  if (!text || said && !flat(text).startsWith(flat(said).slice(0, 40))) text = said;
  let seen = {}; try { seen = await run(tab, look) || {}; } catch {}
  return send(tab, { kind: "text", url: tab.url, title: seen.title || tab.title, by: seen.by, text: text.slice(0, 20000) });
}
const pick = async tab => { if (web(tab.url)) try { await chrome.scripting.executeScript({ target: { tabId: tab.id }, files: ["cueillir.js"] }); } catch {} };
// Ce que l'on vise d'abord : l'image, même dans un lien ; puis le passage surligné ; puis le lien ; sinon la page.
function aim(info, tab) {
  if (info.mediaType === "image" && info.srcUrl) return image(tab, info.srcUrl, "", false, info.frameId);
  if ((info.selectionText || "").trim()) return passage(tab, info);
  if (web(info.linkUrl)) return send(tab, { kind: "link", url: info.linkUrl });
  return page(tab, true);
}
// Mind se montre, sur une recherche s'il y en a une.
const open = q => chrome.runtime.sendNativeMessage(host, { kind: "ouvrir", q: q || "" }).then(r => { if (!r || !r.ok) throw 0; }).catch(() => chrome.tabs.update({ url: "mind://search?" + new URLSearchParams({ q: q || "" }) }));

chrome.action.onClicked.addListener(tab => { if (web(tab.url)) page(tab); else say(tab, "", "no"); });
chrome.commands.onCommand.addListener((name, tab) => { if (name === "cueillir" && tab) pick(tab); });
chrome.contextMenus.onClicked.addListener((info, tab) => {
  switch (info.menuItemId) {
    case "envoyer": return aim(info, tab);
    case "ouvrir": return open();
    case "pick": return pick(tab);
    case "site": return web(tab.url) && send(tab, { kind: "link", url: tab.url, whole: true });
  }
});
chrome.runtime.onMessage.addListener((m, from, answer) => { if (m && m.mot && from.tab && ["mot", "oubli"].includes(m.mot.kind)) { chrome.runtime.sendNativeMessage(host, m.mot).catch(() => {}); return; } if (m && m.cueillir && from.tab) { image(from.tab, m.cueillir, m.title, true).then(answer); return true; } });

// « mind » puis une espace dans la barre d'adresse cherche dans Mind.
chrome.omnibox.onInputEntered.addListener(open);
