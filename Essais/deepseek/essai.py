#!/usr/bin/env python3
"""DeepSeek en option : ce qui part, ce qui ne part jamais, ce que cela pèse, et ce que Mind fait d'un refus.
De faux DeepSeek répondent sur ce Mac : aucune clé, aucun texte ne sort. essai.py <exécutable de Mind> <dossier de travail>"""
import base64, concurrent.futures, http.server, json, os, shutil, sqlite3, subprocess, sys, threading

app, work = sys.argv[1], sys.argv[2]; here = os.path.dirname(os.path.abspath(__file__)); matter = os.path.join(os.path.dirname(here), "matiere")
good = bad = 0
def check(ok, say):
    global good, bad
    print(("  ok   " if ok else "  NON  ") + say, flush=True); good += bool(ok); bad += not ok

class Fake(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def answer(self, code, body):
        d = json.dumps(body).encode(); self.send_response(code); self.send_header("Content-Type", "application/json"); self.send_header("Content-Length", str(len(d))); self.end_headers(); self.wfile.write(d)
    def do_GET(self): self.answer(200, {"is_available": True, "balance_infos": [{"currency": "USD", "total_balance": "4.20"}]})
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"]))); self.server.seen.append((self.path, dict(self.headers), body)); mode = self.server.mode
        if mode == "refus": return self.answer(401, {"error": {"message": "Authentication Fails"}})
        if mode == "panne": return self.answer(503, {"error": {}})
        user = body["messages"][1]["content"]; text = user if isinstance(user, str) else user[0]["text"]; use = {"prompt_tokens": 1500, "prompt_cache_hit_tokens": 1000, "completion_tokens": 100}
        if mode == "vide" and not isinstance(user, str): return self.answer(200, {"usage": use, "choices": [{"message": {"content": "   "}}]})
        if "Nature : Livre" in text: said = {"constat": "", "titre": "Vingt mille lieues sous les mers", "auteur": "Jules Verne", "resume": "", "tags": ["roman", "phare", "mer"]}
        elif "gardien" in text: said = {"constat": "Un phare.", "titre": "Un phare dans la tempête.", "auteur": "", "resume": "Un gardien veille seul sur la mer.", "tags": ["Phare", "#solitude", "mer", "image", "un tag beaucoup trop long pour servir à qui que ce soit", "mer"]}
        else: said = {"constat": "Des montagnes.", "titre": "«\u00a0Photo de vallée glaciaire\u00a0»", "auteur": "Ansel Adams", "resume": "", "tags": ["vallée", "Montagne", "Alaska"]}
        self.answer(200, {"usage": use, "choices": [{"finish_reason": "stop", "message": {"content": json.dumps(said, ensure_ascii=False)}}]})

def run(name, script, mode="ok", eyes=False, on=True, key=True, like=None):
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Fake); server.seen, server.mode = [], mode; threading.Thread(target=server.serve_forever, daemon=True).start()
    lib = os.path.join(work, name); os.makedirs(lib, exist_ok=True); s = os.path.join(lib, "scenario.txt")
    if like: shutil.copytree(os.path.join(work, like, "bibliotheque"), os.path.join(lib, "bibliotheque"))
    open(s, "w").write("size 1100 760\ncalm on\nexamples off\n" + script + "\nquit\n")
    env = {**os.environ, "MIND_LIBRARY": os.path.join(lib, "bibliotheque"), "MIND_SHOTS": lib, "MIND_SCRIPT": s}
    if on: env.update(MIND_DEEPSEEK=f"http://127.0.0.1:{server.server_port}", MIND_DEEPSEEK_YEUX="1" if eyes else "0", MIND_DEEPSEEK_SANS_CLE="0" if key else "1")
    late = False
    with open(os.path.join(lib, "journal.txt"), "w") as log:
        try: subprocess.run([app], env=env, stdout=log, stderr=log, timeout=100)
        except subprocess.TimeoutExpired: late = True
    server.shutdown(); journal = open(os.path.join(lib, "journal.txt")).read()
    cards = [json.loads(x) for (x,) in sqlite3.connect(os.path.join(lib, "bibliotheque", "Library.sqlite")).execute("select json from cards")]
    return list(server.seen), cards, [l for l in journal.splitlines() if l.startswith("✗")] + (["trop long"] if late else [])
def said(q): c = q[2]["messages"][1]["content"]; return c if isinstance(c, str) else c[0]["text"]
def looked(q): return not isinstance(q[2]["messages"][1]["content"], str)
def picture(q): return base64.b64decode(q[2]["messages"][1]["content"][1]["image_url"]["url"].split(",")[1])
def size(j):
    i = 2
    while i < len(j):
        if j[i + 1] in (0xC0, 0xC1, 0xC2): return int.from_bytes(j[i + 7:i + 9], "big"), int.from_bytes(j[i + 5:i + 7], "big")
        i += 2 + int.from_bytes(j[i + 2:i + 4], "big")
def one(cards, kind): return next((c for c in cards if c["kind"] == kind), {})

note = "Le gardien du phare compte les vagues depuis trente ans et ne parle plus qu’aux oiseaux de passage."
os.makedirs(work, exist_ok=True); photo = os.path.join(work, "IMG_4031.jpg"); shutil.copyfile(os.path.join(matter, "IMG_4031.jpg"), photo); book = os.path.join(matter, "lanterne.epub"); long = os.path.join(work, "gardien.md")
open(long, "w").write("\n\n".join([open(os.path.join(matter, "gardien.md")).read()] * 4))
# Un appareil et une description se cachent dans la photo : rien de tout cela ne doit partir.
subprocess.run(["sips", "-s", "make", "AppareilTemoin", "-s", "description", "ChezMoiTemoin", photo], capture_output=True); check(b"Temoin" in open(photo, "rb").read(), "la photo d'essai porte bien des traces")
token = "sk-" + "0" * 32
cases = {
    "texte": dict(script=f"keep {note}\nfile {photo}\nsettle 40\ndeepseek? répond\ndeepseek? 2 questions en tout"),
    "images": dict(script=f"file {photo}\nfile {matter}/affiche.png\nsettle 40", eyes=True),
    "image-refusee": dict(script=f"file {photo}\nsettle 40", mode="vide", eyes=True),
    "livre": dict(script=f"file {book}\nfile {long}\nsettle 60", eyes=True),
    "cachee": dict(script=f"keep {note}\nsettle 40\ncacher gardien\nreprendre"),
    "deja-faite": dict(script=f"keep {note}\nfile {photo}\nsettle 40\nreprendre"),
    "eteint": dict(script=f"keep {note}\nsettle 40", on=False),
    "refus": dict(script=f"keep {note}\nfile {photo}\nsettle 40\ndeepseek? refuse", mode="refus"),
    "panne": dict(script=f"file {photo}\nsettle 40\ndeepseek? ne répond pas", mode="panne"),
    "sans-cle": dict(script=f"deepseek? Il manque ta clé\nfile {photo}\nannonce? attend ta clé\nsettle 40\ncoller-cle https://platform.deepseek.com/api_keys\ndeepseek? pas une clé\ncoller-cle  {token}\ndeepseek? répond\nkeep {note}\nsettle 40", key=False),
}
with concurrent.futures.ThreadPoolExecutor(3) as pool:
    out = {n: f.result() for n, f in {n: pool.submit(run, n, **c) for n, c in cases.items()}.items()}
out["reprise"] = run("reprise", "reprendre", like="eteint")
for n, (_, _, faults) in out.items():
    for l in faults: check(False, n + " : " + l)

print("Allumé, sans les images"); q, cards, _ = out["texte"]; n, i = one(cards, "note"), one(cards, "image"); body = q[0][2] if q else {}
check(len(q) == 2, f"une seule question par carte ({len(q)})")
check(q and q[0][0] == "/chat/completions" and body.get("model") == "deepseek-flash" and body.get("response_format") == {"type": "json_object"} and body.get("thinking") == {"type": "disabled"} and "json" in body["messages"][0]["content"], "la question a la forme que DeepSeek attend")
check(all(x[1].get("Authorization") == "Bearer cle-temoin" for x in q) and not any("cle-temoin" in json.dumps(x[2]) for x in q), "la clé voyage dans l'en-tête, et nulle part ailleurs")
check(not any(looked(x) for x in q), "aucune image ne part tant qu'on ne l'a pas demandé")
check(n.get("mindTags") == ["phare", "solitude", "mer"], f"tags remis au propre : {n.get('mindTags')}"); check(n.get("title", "") == "", "une note garde le titre que tu lui donnes, ou n'en a pas")
check(i.get("title") == "Vallée glaciaire", f"une image sans nom reçoit un titre : « {i.get('title')} »"); check(i.get("mindTags") == ["vallée", "montagne", "Alaska"], f"et ses tags : {i.get('mindTags')}")
check(not any(os.environ.get("USER", "~~") in json.dumps(x[2], ensure_ascii=False) or "/Users/" in json.dumps(x[2]) for x in q), "ni nom d'utilisateur, ni chemin de fichier")

print("Allumé, avec les images"); q, cards, _ = out["images"]; plain = next((x for x in q if "Affiche" not in said(x)), None); poster = next((x for x in q if x is not plain), None)
check(len(q) == 2 and all(map(looked, q)), "l'image part quand on l'a demandé")
if plain and poster:
    raw = picture(plain); check(raw[:3] == b"\xff\xd8\xff" and b"Temoin" not in raw, "sans ce que l'appareil y avait écrit"); check(max(size(raw)) <= 768 and max(size(picture(poster))) <= 1280, f"réduite : {size(raw)}, et un peu moins quand il y a du texte à lire : {size(picture(poster))}")
    check(said(plain).strip() == "Nature : Image", "un nom de fichier qui ne dit rien ne part pas"); check("Vu par le Mac" not in said(plain) and "Écrit sur" not in said(poster), "ce que l'image montre n'est pas répété en mots")
q, cards, _ = out["image-refusee"]; check(len(q) == 2 and looked(q[0]) and not looked(q[1]) and "Vu par le Mac" in said(q[1]), "une image refusée : on redemande une fois, avec les mots seuls"); check(cards and cards[0]["title"] == "Vallée glaciaire", "et la carte est rangée")

print("Un livre et un long texte"); q, cards, _ = out["livre"]; b = one(cards, "book"); lq = max(q, key=lambda x: len(said(x)), default=None)
check(b.get("title") == "La lanterne du phare" and b.get("author") == "Camille Essai", f"un titre et un auteur venus d'ailleurs sont refusés : « {b.get('title')} », {b.get('author')}")
check(q and not any(looked(x) for x in q if "Nature : Livre" in said(x)), "la couverture ne part pas quand le titre et l'auteur sont déjà connus")
check(lq and len(said(lq)) < 3200, f"un long texte tient en quelques extraits ({os.path.getsize(long)} signes, {len(said(lq)) if lq else 0} envoyés)")

print("Ce qui reste ici, et ce qui ne se paie pas deux fois")
check(len(out["cachee"][0]) == 1, f"une carte cachée ne repart pas ({len(out['cachee'][0])} question)"); q, cards, _ = out["deja-faite"]
check(len(q) == 2 and one(cards, "image").get("title") == "Vallée glaciaire" and one(cards, "note").get("mindTags") == ["phare", "solitude", "mer"], f"« Reprendre » n'envoie pas de nouveau les cartes déjà rangées ({len(q)} questions)")
q, cards, _ = out["reprise"]; check(len(q) == 1 and cards and cards[0]["mindTags"] == ["phare", "solitude", "mer"], "mais il envoie celles que le Mac avait rangées seul")
q, cards, _ = out["eteint"]; check(len(q) == 0, "éteint, rien ne part"); check(cards and cards[0]["mindTags"] != ["phare", "solitude", "mer"], "et le modèle du Mac s'en charge")

print("Sans clé, puis avec"); q, cards, _ = out["sans-cle"]; check(len(q) == 1 and q[0][1].get("Authorization") == "Bearer " + token, "sans clé, rien ne part et Mind le dit ; collée, elle sert aussitôt")

print("Quand DeepSeek ne veut pas"); q, cards, _ = out["refus"]; i = one(cards, "image")
check(len(q) <= 2, f"une clé refusée n'est pas redemandée sans fin ({len(q)})"); check(i.get("title", "").startswith(("Vallée", "Montagne")) and i.get("mindTags"), f"le Mac prend la suite : « {i.get('title')} », {i.get('mindTags')}")
q, cards, _ = out["panne"]; check(len(q) == 3 and cards and cards[0]["mindTags"], f"en panne : trois essais, puis le Mac ({cards[0]['mindTags'] if cards else 'rien'})")

print("Ce que pèse une question")
role = len(q[0][2]["messages"][0]["content"]) if q else 0
for name, x in [("note", out["texte"][0][0]), ("photo", plain), ("affiche", poster), ("long texte", lq)]:
    if not x: continue
    w, h = size(picture(x)) if looked(x) else (0, 0); area = max(w * h, 544 * 544) if w else 0; tokens = len(said(x)) * 0.3 + area / 1650
    # Consigne déjà connue de DeepSeek, réponse d'environ 130 jetons, au tarif le plus cher.
    print(f"       {name:11} {len(said(x)):5} signes, image {w}×{h} : environ {tokens:4.0f} jetons nouveaux, {(role * .3 * .006 + tokens * .3 + 130 * 1.2) / 10_000:.3f} centime de dollar au plus")
with open(os.path.join(work, "envois.txt"), "w") as f: f.write("\n\n=====\n".join(f"{n}{' + image' if looked(x) else ''}\n{said(x)}" for n, (q, _, _) in out.items() for x in q))
print(f"{good} vérifications, {bad} à revoir"); sys.exit(bad > 0)
