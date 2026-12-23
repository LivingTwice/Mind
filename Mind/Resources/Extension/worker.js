// Rien ne part sur Internet : tout passe à l'app Mind de ce Mac, par un canal que le navigateur réserve à cette extension.
const host = "io.github.livingtwice.mind";
const web = u => /^https?:\/\//i.test(u || "");

chrome.runtime.onInstalled.addListener(() => chrome.contextMenus.removeAll(() => {
  const labels = { page: "Garder cette page dans Mind", selection: "Garder ce passage dans Mind", link: "Garder ce lien dans Mind", image: "Garder cette image dans Mind" };
  for (const [id, title] of Object.entries(labels)) chrome.contextMenus.create({ id, title, contexts: [id], documentUrlPatterns: ["https://*/*", "http://*/*"] });
  chrome.contextMenus.create({ id: "site", title: "Garder le site entier dans Mind", contexts: ["page"], documentUrlPatterns: ["https://*/*", "http://*/*"] });
  chrome.contextMenus.create({ id: "pick", title: "Cueillir des images…", contexts: ["page", "image"], documentUrlPatterns: ["https://*/*", "http://*/*"] });
}));

const run = (tab, func, ...args) => chrome.scripting.executeScript({ target: { tabId: tab.id }, func, args }).then(r => r[0] && r[0].result);

// Un petit mot dans la page, posé avant même que Mind réponde. Il s'efface seul ; au survol, il reste et propose une note ou un retour en arrière.
function tell(text, state, more) {
  let e = document.getElementById("mind-mot"), hold = e && e.__mind;
  if (!hold || !e.isConnected) {
    if (e) e.remove();
    e = document.createElement("div"); e.id = "mind-mot"; const root = e.attachShadow({ mode: "closed" });
    root.innerHTML = `<style>:host{all:initial}*{box-sizing:border-box}.m{position:fixed;z-index:2147483647;right:22px;top:22px;display:flex;align-items:center;gap:10px;min-height:44px;padding:0 18px;border-radius:22px;background:rgba(255,255,255,.95);color:#1b1c24;font:italic 16px/1.2 ui-serif,"New York",Georgia,serif;box-shadow:0 10px 34px rgba(0,0,0,.2),0 0 0 .5px rgba(0,0,0,.08);animation:in .26s cubic-bezier(.2,1.2,.4,1);transition:opacity .2s}
      i{flex:none;width:9px;height:9px;border-radius:50%;background:#F0592B;transition:background .2s}.wait i{animation:beat .7s ease-in-out infinite alternate}.no i{background:#A2A7B8}.more{display:none;align-items:center;gap:8px}.open .more{display:flex}
      input{all:unset;width:190px;padding:7px 12px;border-radius:14px;background:rgba(128,132,150,.14);font:14px ui-rounded,system-ui;color:inherit;cursor:text}input::placeholder{color:inherit;opacity:.5}
      button{all:unset;cursor:pointer;padding:6px 4px;font:600 12.5px ui-rounded,system-ui;opacity:.6}button:hover,button:focus-visible{opacity:1}
      @keyframes in{from{transform:translateY(-10px);opacity:0}}@keyframes beat{to{opacity:.35}}@media(prefers-color-scheme:dark){.m{background:rgba(39,41,50,.96);color:#ecedf3}}@media(prefers-reduced-motion:reduce){.m,.wait i{animation:none}}</style>
      <div class="m" role="status"><i></i><span></span><div class="more"><input placeholder="Une note, #un-tag…" aria-label="Ajouter une note ou des tags"><button>Annuler</button></div></div>`;
    const m = root.querySelector(".m"), word = root.querySelector("span"), field = root.querySelector("input"), undo = root.querySelector("button"); let clock, over = false, extra = null;
    const leave = n => { clearTimeout(clock); clock = setTimeout(() => { if (over || root.activeElement === field) return; m.style.opacity = 0; setTimeout(() => e.remove(), 220) }, n) };
    const say = letter => { try { chrome.runtime.sendMessage({ mot: { ...extra, ...letter } }) } catch {} };
    m.onmouseenter = () => { over = true; if (extra) m.classList.add("open") }; m.onmouseleave = () => { over = false; if (!field.value) leave(900) };
    field.onblur = () => { if (!over) leave(900) };
    for (const t of ["keydown", "keypress", "keyup"]) field.addEventListener(t, k => { k.stopPropagation(); if (t === "keydown" && k.key === "Escape") { field.value = ""; field.blur(); over = false; leave(0) } if (t === "keydown" && k.key === "Enter" && field.value.trim()) { say({ kind: "mot", text: field.value.trim() }); extra = null; field.blur(); m.classList.remove("open"); word.textContent = "Noté"; over = false; leave(1100) } });
    undo.onclick = () => { say({ kind: "oubli" }); extra = null; m.classList.remove("open"); m.classList.add("no"); word.textContent = "Oublié"; over = false; leave(1100) };
    e.__mind = hold = (text, state, more) => { word.textContent = text; m.classList.toggle("wait", state === "wait"); m.classList.toggle("no", state === "no"); if (more) { extra = more; if (over) m.classList.add("open") } leave(state === "wait" ? 9000 : state === "no" ? 4200 : 1900) };
    document.documentElement.append(e);
  }
  hold(text, state, more);
}

// Donne la lettre à Mind. Si l'app n'est pas encore reliée au navigateur, elle s'ouvre et propose : l'ancien chemin.
async function send(tab, letter, quiet) {
  try {
    const r = await chrome.runtime.sendNativeMessage(host, letter);
    if (!r || !r.ok) throw new Error("refus");
    if (!quiet) run(tab, tell, { page: "Gardé dans Mind", image: "Image gardée", text: "Passage gardé", link: letter.whole ? "Mind lit le site entier" : "Lien gardé" }[letter.kind] || "Gardé", "ok", ["page", "link"].includes(letter.kind) ? { url: letter.url } : undefined).catch(() => {});
    return true;
  } catch {
    if (quiet) return false;
    const { url, src, title, text, by, isbn, price, image } = letter, at = letter.kind === "image" ? src : url;
    const uri = "mind://save?" + new URLSearchParams(Object.entries({ url: at, title, text, by, isbn, price, image }).filter(([, v]) => v && String(v).length < 7000));
    // Depuis la page elle-même : l'onglet reste où il est. Une page protégée passe par un onglet éphémère.
    try { await run(tab, u => { location.href = u; }, uri); } catch { const t = await chrome.tabs.create({ url: uri, active: false }); setTimeout(() => chrome.tabs.remove(t.id).catch(() => {}), 4000); }
    return false;
  }
}

// Le navigateur voit la vraie page : son titre, sa couverture, son ISBN. Rien ici n'oblige la page à se recomposer : c'est l'affaire de quelques millisecondes.
function look() {
  const flat = s => (s || "").replace(/\s+/g, " ").trim();
  const meta = (...names) => { for (const n of names) { const e = document.querySelector(`meta[property="${n}"],meta[name="${n}"],meta[itemprop="${n}"]`); if (e && e.content) return e.content.trim(); } return ""; };
  const text = s => flat((document.querySelector(s) || {}).textContent);
  let isbn = meta("books:isbn", "book:isbn", "isbn");
  if (!isbn) for (const s of document.querySelectorAll('script[type="application/ld+json"]')) { const m = s.textContent.match(/"(?:isbn|gtin13)"\s*:\s*"?(97[89][\d-]{10,14})/); if (m) { isbn = m[1]; break; } }
  const front = document.querySelector("#landingImage,#imgBlkFront,#ebooksImgBlkFront");
  const image = (front && (front.dataset.oldHires || front.src)) || meta("og:image", "twitter:image");
  return {
    title: (text("#productTitle") || meta("og:title") || document.title).slice(0, 300), isbn,
    image: /^https?:/.test(image) ? image.slice(0, 900) : "", by: (text(".author a") || meta("book:author", "author")).slice(0, 120),
    price: text(".a-price .a-offscreen").slice(0, 20), text: String(getSelection()).trim().slice(0, 20000)
  };
}
// Le texte entier, tel que la personne l'a sous les yeux : abonnement et connexion compris.
async function read(tab) {
  try { await run(tab, () => { window.__mindPeek = 1; }); const [r] = await chrome.scripting.executeScript({ target: { tabId: tab.id }, files: ["reader.js"] }); const p = JSON.parse(r.result); return p.text > 300 || p.isbn ? p : undefined; } catch { return undefined; }
}
// Deux plis : la page part aussitôt, elle est gardée même si l'onglet se ferme. Son texte entier la rejoint une fois lu.
async function page(tab, whole) {
  let seen = { title: tab.title }, open = false;
  run(tab, tell, "Je garde…", "wait").catch(() => {});
  try { seen = await run(tab, look) || seen; open = true; } catch {}
  if (seen.text && !whole) return send(tab, { kind: "text", url: tab.url, title: seen.title, by: seen.by, text: seen.text });
  if (!await send(tab, { kind: "page", url: tab.url, ...seen, text: "", more: open })) return false;
  if (open) chrome.runtime.sendNativeMessage(host, { kind: "suite", url: tab.url, page: await read(tab) }).catch(() => {});
  return true;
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
async function image(tab, src, title, quiet) {
  if (!quiet) run(tab, tell, "Je garde…", "wait").catch(() => {});
  let data = ""; try { data = await run(tab, bytes, src) || ""; } catch {}
  if (!data && !web(src)) { if (!quiet) run(tab, tell, "Cette image ne se laisse pas prendre.", "no").catch(() => {}); return false; }
  return send(tab, { kind: "image", src: web(src) ? src : "", data, url: tab.url, title: title || "", page: undefined }, quiet);
}
const pick = async tab => { if (web(tab.url)) try { await chrome.scripting.executeScript({ target: { tabId: tab.id }, files: ["cueillir.js"] }); } catch {} };

chrome.action.onClicked.addListener(tab => { if (web(tab.url)) page(tab); });
chrome.commands.onCommand.addListener((name, tab) => { if (name === "cueillir" && tab) pick(tab); });
chrome.contextMenus.onClicked.addListener((info, tab) => {
  switch (info.menuItemId) {
    case "pick": return pick(tab);
    case "page": return page(tab, true);
    case "image": return image(tab, info.srcUrl);
    case "link": return web(info.linkUrl) && send(tab, { kind: "link", url: info.linkUrl });
    case "site": return send(tab, { kind: "link", url: tab.url, whole: true });
    case "selection": return send(tab, { kind: "text", url: info.pageUrl, title: tab.title, text: (info.selectionText || "").slice(0, 20000) });
  }
});
chrome.runtime.onMessage.addListener((m, from, answer) => { if (m && m.mot && from.tab && ["mot", "oubli"].includes(m.mot.kind)) { chrome.runtime.sendNativeMessage(host, m.mot).catch(() => {}); return; } if (m && m.cueillir && from.tab) { image(from.tab, m.cueillir, m.title, true).then(answer); return true; } });

// « mind » puis une espace dans la barre d'adresse cherche dans Mind.
chrome.omnibox.onInputEntered.addListener(q => chrome.tabs.update({ url: "mind://search?" + new URLSearchParams({ q }) }));
