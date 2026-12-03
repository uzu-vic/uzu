# Application iPhone / Android : la version embarquée (mobile/www) démarre seule, sans serveur Next.
# Usage : node scripts/build-mobile.mjs --no-sync (variables publiques de test), puis python3 tests/mobile_shell_e2e.py
# Vérifie, en iPhone 13 et Pixel 7 : page de connexion affichée, aucune erreur, pas de service worker, aucune route /api
# embarquée ; en mode « application » simulé (pont natif factice) : classe uzu-native posée, liens vers le site public.
import asyncio, http.server, os, socketserver, threading, json
from functools import partial
from playwright.async_api import async_playwright

ROOT = os.path.join(os.path.dirname(__file__), "..", "mobile", "www")
PORT = 3200
R = []
def ok(label, cond, extra=""):
    R.append(bool(cond)); print(("✔ " if cond else "✖ ") + label + ("" if cond else f" → {extra}"))

class Quiet(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *a): pass

def serve():
    h = partial(Quiet, directory=ROOT)
    socketserver.TCPServer.allow_reuse_address = True
    srv = socketserver.TCPServer(("127.0.0.1", PORT), h)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    return srv

# Pont natif factice : @capacitor/core reconnaît un iPhone (webkit.messageHandlers.bridge) ; les appels natifs ne
# reçoivent jamais de réponse, comme une extension absente : l'application doit rester utilisable.
FAKE_IOS = "window.webkit = { messageHandlers: { bridge: { postMessage: function () {} } } };"

async def main():
    srv = serve()
    ok("pas de route /api embarquée", not os.path.exists(os.path.join(ROOT, "api")))
    ok("pas de service worker embarqué", not os.path.exists(os.path.join(ROOT, "sw.js")))
    v = json.load(open(os.path.join(ROOT, "version.json")))
    ok("adresse publique du site inscrite (https)", str(v.get("site", "")).startswith("https://"))
    async with async_playwright() as p:
        b = await p.chromium.launch()
        for dev in ["iPhone 13", "Pixel 7"]:
            for mode in ["web", "app"]:
                ctx = await b.new_context(**p.devices[dev])
                if mode == "app": await ctx.add_init_script(FAKE_IOS)
                # Supabase : aucune réponse réseau réelle (la page de connexion ne doit pas en dépendre)
                await ctx.route("**/*.supabase.co/**", lambda r: r.fulfill(status=200, body="{}", headers={"content-type": "application/json", "access-control-allow-origin": "*"}))
                pg = await ctx.new_page(); errs = []
                pg.on("pageerror", lambda e: errs.append(str(e)))
                await pg.goto(f"http://127.0.0.1:{PORT}/", wait_until="load")
                await pg.wait_for_timeout(2500)
                txt = await pg.inner_text("body")
                tag = f"{dev} · {'application simulée' if mode == 'app' else 'navigateur'}"
                ok(f"{tag} : écran d'accueil affiché", "Se connecter" in txt or "Ta progression" in txt, txt[:120])
                ok(f"{tag} : aucune erreur de page", not errs, errs[:2])
                cls = await pg.evaluate("document.documentElement.className")
                if mode == "app": ok(f"{tag} : mode application reconnu (classe uzu-native)", "uzu-native" in cls and "uzu-ios" in cls, cls)
                else: ok(f"{tag} : mode navigateur inchangé", "uzu-native" not in cls, cls)
                sw = await pg.evaluate("navigator.serviceWorker ? navigator.serviceWorker.getRegistrations().then(r => r.length) : 0")
                ok(f"{tag} : aucun service worker enregistré", sw == 0, sw)
                if dev == "iPhone 13" and mode == "web": await pg.screenshot(path="/tmp/mobile-shell-iphone.png")
                await ctx.close()
        # Pages légales embarquées (lien depuis les stores et depuis l'application)
        ctx = await b.new_context(**p.devices["iPhone 13"]); pg = await ctx.new_page()
        for path, word in [("/confidentialite/", "onfidentialit"), ("/conditions/", "ondition"), ("/suppression-compte/", "uppression")]:
            r = await pg.goto(f"http://127.0.0.1:{PORT}{path}")
            ok(f"page {path} embarquée", r and r.status == 200 and word in (await pg.inner_text("body")))
        await ctx.close(); await b.close()
    srv.shutdown()
    print(f"\n{sum(R)}/{len(R)} contrôles réussis")

asyncio.run(main())
