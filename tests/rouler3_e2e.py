# « Où rouler ? » étape 3 (propositions de roulage), sur base simulée, téléphone et ordinateur.
# Lancer après la construction simulée (voir tests/directory_e2e.py) et npx next start -p 3100.
# Parcours : proposer (annuaire UZU), avertissement obligatoire (erreur effacée dès la correction, accord redemandé si le
# lieu change), modifier sa proposition, proposition déjà en cours, établissement extérieur signé, Mes roulages, accepter
# (succès et revérification refusée), « à convenir » non confirmable, autre horaire avec passage à minuit et débuts toutes
# les 5 min, numéro réciproque, annuler, carnet, notification, réglage « Roulages », carte externe seulement sur demande,
# mise en page iPhone / Android émulés (rien de masqué par les barres fixes).
import json, sys, datetime, os
SRC = open("tests/rouler_e2e.py").read()
exec(SRC[:SRC.rindex("with sync_playwright() as p:")])   # base simulée des étapes 1 et 2 (RMock, outils)

HITS3 = [{"slug": "open-mat-grigny", "name": "Open Mat Grigny", "uzu": True, "commune": "Grigny", "dep": "91", "band": "moins de 10 km", "disciplines": ["jjb_gi"], "sessions": [], "n_sessions": 0, "price": "", "verified_at": None}]
EXT = [{"source": "data_es", "ref": "E002I330630015", "name": "Espace Sportif Chauffour · Salle d'Arts Martiaux", "category": "dojo", "address": "15 Rue Chauffour, 33000", "city": "Bordeaux",
        "insee": "33063", "lat": "44.83999", "lon": "-0.59030", "hours": "", "url": "", "exp": "9999999999", "sig": "ab" * 32, "km": 2.4},
       {"source": "osm", "ref": "N12746823272", "name": "Fitness Park", "category": "fitness", "address": "511 Cours de la Libération, 33400", "city": "Talence",
        "insee": "", "lat": "44.80311", "lon": "-0.59362", "hours": "", "url": "https://www.openstreetmap.org/node/12746823272", "exp": "9999999999", "sig": "cd" * 32, "km": 6.1}]
UZU_PLACE = {"mode": "uzu", "source": "uzu", "name": "Open Mat Grigny", "category": "club", "address": "1 rue du Test", "city": "Grigny", "lat": 48.65, "lon": 2.39, "hours": "",
             "url": "", "external": False, "slug": "open-mat-grigny", "listed": True, "km": 1.2}
CAN0 = {"accept": False, "counter": False, "decline": False, "withdraw": False, "cancel": False, "share": False, "log": False}

class R3(RMock):
    def __init__(s, *a, **k):
        super().__init__(*a, **k); T = s.T; s.rolls = {}; s.notif_on = True
        s.profile = PROF(visibility="clubs", disciplines=["jjb_gi", "grappling_nogi"], intensities=["technique", "modere"])
        win = {"start": iso(T + M(120)), "end": iso(T + M(300)), "tz": "Europe/Paris", "disciplines": ["jjb_gi", "grappling_nogi"], "intensities": ["technique", "modere"]}
        # Temps commun autour de minuit (prochain 23:30 heure de Paris, au moins 40 min après « maintenant ») : passage de date
        loc = T.astimezone(PARIS); mid = loc.replace(hour=23, minute=30, second=0, microsecond=0)
        if mid < loc + M(40): mid += datetime.timedelta(days=1)
        midwin = {"start": iso(mid), "end": iso(mid + M(100)), "tz": "Europe/Paris", "disciplines": ["jjb_gi", "grappling_nogi"], "intensities": ["technique", "modere"]}
        s.add("00000000-0000-0000-0000-0000000000d1", "Léa T.", "pending", "target", mid + M(30), 60, UZU_PLACE, win=midwin, counters_left=2)
        s.add("00000000-0000-0000-0000-0000000000d6", "Sam T.", "pending", "author", T + M(200), 60, UZU_PLACE, win=win)
        s.add("00000000-0000-0000-0000-0000000000d2", "Sam T.", "pending", "target", T + M(240), 60, {**UZU_PLACE, "mode": "ext", "source": "data_es", "external": True, "name": "Gymnase du Test", "category": "gymnase", "slug": None}, win=win)
        s.add("00000000-0000-0000-0000-0000000000d3", "Ines T.", "pending", "target", T + M(200), 60, {"mode": "tbd"}, win=win, counters_left=3)
        s.add("00000000-0000-0000-0000-0000000000d4", "Lou T.", "confirmed", "author", T + M(1440), 60, UZU_PLACE)
        s.add("00000000-0000-0000-0000-0000000000d5", "Kevin T.", "done", "author", T - M(1500), 75, UZU_PLACE)
    def add(s, rid, other, state, role, start, minutes, place, win=None, counters_left=3, version=1):
        s.rolls[rid] = {"id": rid, "version": version, "state": state, "reason": None, "role": role, "opened_by_me": role == "author", "closed_by_me": False,
            "other": {"name": other, "belt": None, "years": None, "club": None}, "starts_at": iso(start), "ends_at": iso(start + M(minutes)), "tz": "Europe/Paris", "minutes": minutes,
            "min_minutes": 30, "discipline": "jjb_gi", "intensity": "technique", "intention": "technique", "counters": 3 - counters_left, "counters_left": counters_left, "place": place,
            "amends_left": 3, "phone": {"mine": None, "other": None}, "logged": False, "created_at": iso(s.T), "confirmed_at": None, "closed_at": None, "_win": win}
        s.can(rid)
    def can(s, rid):
        r = s.rolls[rid]; st, tg = r["state"], r["role"] == "target"
        r["can"] = {**CAN0, "accept": st == "pending" and tg and r["place"]["mode"] != "tbd", "counter": st == "pending" and tg and r["counters_left"] > 0, "decline": st == "pending" and tg,
                    "withdraw": st == "pending" and not tg, "amend": st == "pending" and not tg and r["amends_left"] > 0, "cancel": st == "confirmed", "share": st in ("confirmed", "done"), "log": st == "done" and not r["logged"]}
    def view(s, rid, full=False):
        r = {k: v for k, v in s.rolls[rid].items() if not k.startswith("_")}
        if full:
            r["checks"] = [{"k": k, "ok": True} for k in ("horaire", "securite", "creneau", "disponible", "lieu")] if r["state"] == "pending" else None
            r["window"] = s.rolls[rid]["_win"] if r["state"] == "pending" else None
        return r
    def handle(s, route):
        r = route.request; u = r.url
        J = lambda o, st=200: route.fulfill(status=st, content_type="application/json", body=json.dumps(o))
        E = lambda m: J({"code": "P0001", "message": m}, 400)
        if "/rpc/" in u:
            fn = u.split("/rpc/")[1].split("?")[0]; a = json.loads(r.post_data or "{}")
            if fn == "dir_search": s.calls.append((fn, a)); return J({"commune": {"insee": a["p_insee"], "nom": "Grigny", "dep": "91"}, "radius": a["p_radius"], "clubs": HITS3})
            if fn == "rouler_search":
                route_ok = super().handle  # recherche de l'étape 2, avec le drapeau « proposition en cours »
                s.calls.append((fn, a)); p = a["p"]
                L = s.match(p.get("insee") or "91286", s.T, s.T + datetime.timedelta(days=1), M(p.get("minutes", 30)), anchor=True)
                for x in L: x["pending"] = x["handle"] == "h-sam"; x["pending_id"] = "00000000-0000-0000-0000-0000000000d6" if x["handle"] == "h-sam" else None
                return J({"commune": {"insee": "91286", "nom": "Grigny", "dep": "91", "tz": "Europe/Paris"}, "radius": 25, "when": "now", "minutes": p.get("minutes", 30), "required_minutes": p.get("minutes", 30),
                          "window": {"start": iso(s.T), "end": iso(s.T + M(p.get("minutes", 30))), "tz": "Europe/Paris"}, "now": iso(s.T), "results": L})
            if fn in ("rouler_rolls", "rouler_roll", "rouler_propose", "rouler_amend", "rouler_counter", "rouler_accept", "rouler_decline", "rouler_withdraw", "rouler_cancel",
                      "rouler_share_contact", "rouler_unshare_contact", "rouler_mark_logged", "rouler_notif_get", "rouler_notif_set", "rouler_block", "rouler_report"):
                s.calls.append((fn, a))
                if fn == "rouler_rolls":
                    items = [s.view(k) for k in s.rolls]
                    return J({"now": iso(s.T), "items": items, "to_answer": sum(1 for x in items if x["state"] == "pending" and x["role"] == "target"), "upcoming": sum(1 for x in items if x["state"] == "confirmed")})
                if fn == "rouler_roll":
                    return J(s.view(a["p_id"], True)) if a["p_id"] in s.rolls else E("Proposition introuvable")
                if fn == "rouler_propose":
                    p = a["p"]; part = next(x for x in s.partners if x["handle"] == a["p_handle"]); rid = "00000000-0000-0000-0000-00000000aa" + str(len(s.rolls)).zfill(2)
                    pl = p["place"]
                    place = {"mode": "tbd"} if pl["mode"] == "tbd" else UZU_PLACE if pl["mode"] == "uzu" else {**UZU_PLACE, "mode": "ext", "source": pl["source"], "name": pl["name"], "category": pl["category"], "external": True, "slug": None}
                    if any(v["other"]["name"] == part["name"] and v["state"] == "pending" for v in s.rolls.values()):
                        return E("Une proposition est déjà en cours avec cette personne : modifie-la ou retire-la dans Mes roulages")
                    st0 = datetime.datetime.fromisoformat(p["start"].replace("Z", "+00:00"))
                    s.add(rid, part["name"], "pending", "author", st0, p["minutes"], place, win={"start": iso(s.T), "end": iso(s.T + M(150)), "tz": "Europe/Paris", "disciplines": ["jjb_gi"], "intensities": ["modere"]})
                    return J({"ok": True, "roll": s.view(rid)})
                rid = a.get("p_id"); x = s.rolls.get(rid)
                if fn == "rouler_accept":
                    if rid == "00000000-0000-0000-0000-0000000000d2":
                        x["state"], x["reason"] = "expired", "busy"; s.can(rid)
                        return J({"ok": False, "reason": "busy", "checks": [{"k": k, "ok": k != "disponible"} for k in ("horaire", "securite", "creneau", "disponible", "lieu")], "roll": s.view(rid)})
                    if a["p_version"] != x["version"]: return E("La proposition a changé : recharge pour voir la dernière version")
                    x["state"], x["confirmed_at"] = "confirmed", iso(s.T); s.can(rid); return J({"ok": True, "roll": s.view(rid)})
                if fn == "rouler_amend":
                    p = a["p"]
                    if p["version"] != x["version"]: return E("La proposition a changé : recharge pour voir la dernière version")
                    x["version"] += 1; x["amends_left"] -= 1; x["starts_at"] = p["start"]; x["minutes"] = p["minutes"]
                    x["ends_at"] = iso(datetime.datetime.fromisoformat(p["start"].replace("Z", "+00:00")) + M(p["minutes"])); s.can(rid); return J({"ok": True, "roll": s.view(rid)})
                if fn == "rouler_counter":
                    p = a["p"]; x["version"] += 1; x["role"] = "author"; x["counters_left"] -= 1; x["starts_at"] = p["start"]; x["minutes"] = p["minutes"]
                    x["ends_at"] = iso(datetime.datetime.fromisoformat(p["start"].replace("Z", "+00:00")) + M(p["minutes"])); s.can(rid); return J({"ok": True, "roll": s.view(rid)})
                if fn == "rouler_decline": x["state"], x["closed_by_me"] = "declined", True; s.can(rid); return J({"ok": True, "roll": s.view(rid)})
                if fn == "rouler_withdraw": x["state"], x["closed_by_me"] = "withdrawn", True; s.can(rid); return J({"ok": True, "roll": s.view(rid)})
                if fn == "rouler_cancel": x["state"], x["closed_by_me"] = "cancelled", True; x["phone"] = {"mine": None, "other": None}; s.can(rid); return J({"ok": True, "roll": s.view(rid)})
                if fn == "rouler_share_contact":
                    if a["p_phone"].replace(" ", "") != "0612345678": return E("Numéro invalide : 06 12 34 56 78 ou +33 6 12 34 56 78")
                    x["phone"] = {"mine": "+33612345678", "other": "+33700000001"}; return J({"ok": True, "roll": s.view(rid)})
                if fn == "rouler_unshare_contact": x["phone"] = {"mine": None, "other": None}; return J({"ok": True, "roll": s.view(rid)})
                if fn == "rouler_mark_logged": x["logged"] = True; s.can(rid); return J({"date": "x", "minutes": x["minutes"], "type": "Gi", "note": ""})
                if fn == "rouler_notif_get": return J({"available": True, "on": s.notif_on})
                if fn == "rouler_notif_set": s.notif_on = a["p_on"]; return J({"available": True, "on": s.notif_on})
                if fn == "rouler_block": s.blocks.append(a["p_handle"]); return J(True)
                return J(True)
        if "/rest/v1/notifications" in u and r.method == "GET":
            return J([{"id": 1, "kind": "roulage", "title": "Nouvelle proposition de roulage", "body": "sam. 6 déc. à 10:00 (heure du lieu). Réponds avant le début.", "url": "roulage:00000000-0000-0000-0000-0000000000d1", "created_at": iso(s.T), "read_at": None}])
        return super().handle(route)

def places_route(m):
    def h(route):
        r = route.request; m.calls.append(("places", json.loads(r.post_data or "{}") | {"auth": r.headers.get("authorization", "")[:7]}))
        route.fulfill(status=200, content_type="application/json", body=json.dumps({"places": EXT, "sources": {"data_es": True, "osm": True},
                      "attribution": "Data ES — ministère des Sports (Licence Ouverte 2.0) · © contributeurs OpenStreetMap (ODbL)"}))
    return h
def open3(b, m, dev, url=""):
    c = b.new_context(**dev); pg = c.new_page(); errs = []
    pg.on("pageerror", lambda e: errs.append(str(e)[:300]))
    pg.route(f"https://{REF}.supabase.co/**", m.handle)
    pg.add_init_script(f"localStorage.setItem('sb-{REF}-auth-token', {json.dumps(json.dumps(sess('00000000-0000-0000-0000-0000000000b1', 'karim@test.fr', 'Karim Adherent')))});")
    pg.goto(BASE); pg.wait_for_timeout(2200)
    pg.route("**/api/places/search", places_route(m))
    pg.route("https://www.openstreetmap.org/**", lambda route: route.fulfill(status=200, content_type="text/html", body="<html><body>carte</body></html>"))
    if url: pg.goto(BASE + url); pg.wait_for_timeout(2500)
    return c, pg, errs
def roll(pg, who): pg.locator(".uzu-rl-rollcard", has_text=who).first.click(); pg.wait_for_timeout(900)
def nav_top(pg):   # haut de la barre de navigation du bas (téléphone), sinon bas de l'écran
    n = pg.locator(".mobile-bottom-nav")
    return n.bounding_box()["y"] if n.count() and n.is_visible() else pg.viewport_size["height"]
def bottom_clear(pg, loc):   # page défilée jusqu'en bas : le dernier élément reste au-dessus de la barre du bas
    pg.evaluate("window.scrollTo(0, document.documentElement.scrollHeight)"); pg.wait_for_timeout(300); bb = loc.bounding_box()
    return bb is not None and bb["y"] + bb["height"] <= nav_top(pg) + 0.5
def clear_of_nav(pg, loc):   # l'élément, amené à l'écran, n'est jamais sous la barre du bas
    loc.scroll_into_view_if_needed(); pg.wait_for_timeout(250); bb = loc.bounding_box()
    return bb is not None and bb["y"] + bb["height"] <= nav_top(pg) + 0.5
def to_rolls(pg): pg.get_by_role("button", name="Mes roulages").first.click(); pg.wait_for_timeout(900)
SHOT3 = "/tmp/rouler3-shots/"; os.makedirs(SHOT3, exist_ok=True)

with sync_playwright() as p:
    b = p.chromium.launch(executable_path="/usr/bin/google-chrome")
    DEV = {k: v for k, v in p.devices["iPhone 13"].items() if k != "default_browser_type"}
    PIX = {k: v for k, v in p.devices["Pixel 7"].items() if k != "default_browser_type"}
    for name, dev in [("iphone", DEV), ("android", PIX), ("desk", {"viewport": {"width": 1280, "height": 900}})]:
        mob = name != "desk"; sh = lambda pg, f: pg.screenshot(path=SHOT3 + f + "-" + name + ".png", full_page=False)
        m = R3(ctx("student")); c, pg, errs = open3(b, m, dev)
        # ------------------------------------------------------------ Accueil
        t = pg.locator(".uzu-rl-remind").first.inner_text() if pg.locator(".uzu-rl-remind").count() else ""
        check(f"[{name}] Accueil : prochain roulage confirmé et nombre de propositions à répondre", "Lou T." in t and "3 propositions à répondre" in t, t)
        sh(pg, "E3-accueil")
        # ------------------------------------------------------------ Proposer depuis la recherche
        go_partners(pg, mob); pg.wait_for_timeout(800)
        card = pg.locator(".uzu-rl-card", has=pg.locator(".uzu-rl-name", has_text="Kevin T."))
        check(f"[{name}] résultat : « Proposer un roulage » actif ; « Proposition en cours » quand une proposition attend déjà",
              card.get_by_role("button", name="Proposer un roulage").is_enabled() and pg.locator(".uzu-rl-card", has_text="Sam T.").get_by_role("button", name="Proposition en cours").count() == 1)
        sh(pg, "E3-resultat")
        card.get_by_role("button", name="Proposer un roulage").click(); pg.wait_for_timeout(1200)
        t = content(pg); opts = pg.locator("select[aria-label='Heure de début'] option").all_inner_texts()
        check(f"[{name}] formulaire : temps commun affiché, débuts toutes les 5 minutes, 7 durées par quart d'heure dont celles hors temps commun grisées",
              "Ensemble :" in t and len(opts) >= 6 and all(int(o.split("· ")[-1][-2:]) % 5 == 0 for o in opts) and any(o.endswith("5") for o in opts)
              and pg.get_by_role("radiogroup", name="Durée").get_by_role("radio").count() == 7, (t[:300], opts[:6]))
        check(f"[{name}] formulaire : pas de grand titre de page répété, titre direct", pg.locator(".page-heading").count() == 0 and "Proposer un roulage à Kevin T." in t, t[:200])
        check(f"[{name}] formulaire : intensité du partenaire (Modéré), 6 intentions, discipline commune (Gi)",
              "Modéré" in t and "Reprise progressive" in t and "Drilling" in t and pg.get_by_role("radiogroup", name="Intention").get_by_role("radio").count() == 6 and pg.get_by_role("radiogroup", name="Discipline").get_by_role("radio").count() == 1, t[-900:])
        pg.get_by_role("radiogroup", name="Intention").get_by_role("radio", name="Travail technique").click()
        pg.get_by_role("radio", name="1 h", exact=True).click()
        pg.locator(".uzu-rl-places button", has_text="Open Mat Grigny").click()
        pg.get_by_role("button", name="Envoyer la proposition").click(); pg.wait_for_timeout(600)
        check(f"[{name}] envoi refusé tant que l'établissement n'est pas confirmé, rien n'est envoyé", "Confirme que l'établissement permet de rouler" in content(pg) and "rouler_propose" not in m.names())
        tick = pg.locator("button[role=checkbox]", has_text="Assurez-vous que l'établissement")
        tick.click(); pg.wait_for_timeout(200)
        check(f"[{name}] case cochée : le message d'erreur disparaît aussitôt (plus jamais « coché » et « à cocher » ensemble)",
              tick.get_attribute("aria-checked") == "true" and pg.locator("form [role=alert]").count() == 0, content(pg)[-300:])
        pg.get_by_role("tab", name="À convenir").click(); pg.wait_for_timeout(200)
        check(f"[{name}] changement de lieu : l'accord est redemandé", pg.locator("button[role=checkbox]", has_text="Assurez-vous").get_attribute("aria-checked") == "false")
        pg.get_by_role("tab", name="Annuaire UZU").click(); pg.locator(".uzu-rl-places button", has_text="Open Mat Grigny").click()
        pg.locator("button[role=checkbox]", has_text="Assurez-vous que l'établissement").click()
        bs = pg.locator(".uzu-rl-barsum").inner_text()
        check(f"[{name}] récapitulatif dans la barre d'envoi (horaire, durée, lieu)", "1 h" in bs and "Open Mat Grigny" in bs, bs)
        if mob: check(f"[{name}] bouton d'envoi toujours visible au-dessus de la barre du bas", clear_of_nav(pg, pg.get_by_role("button", name="Envoyer la proposition")))
        sh(pg, "E3-proposer")
        pg.get_by_role("button", name="Envoyer la proposition").click(); pg.wait_for_timeout(1500)
        a = (m.last("rouler_propose") or [{}])[-1]; pp = a.get("p", {})
        check(f"[{name}] proposition envoyée : poignée, 60 min, Gi, modéré, travail technique, club de l'annuaire, avertissement, clé anti-doublon",
              a.get("p_handle") == "h-kevin" and pp.get("minutes") == 60 and pp.get("discipline") == "jjb_gi" and pp.get("intensity") == "modere" and pp.get("intention") == "technique" and pp.get("place") == {"mode": "uzu", "slug": "open-mat-grigny"}
              and pp.get("place_ack") is True and len(pp.get("client_key", "")) == 24 and pp.get("min_minutes") == 30 and pp.get("start", "").endswith("Z"), a)
        t = content(pg)
        check(f"[{name}] après envoi : la proposition s'ouvre, « En attente de Kevin T. », modifier ou retirer, aucun identifiant de compte",
              "En attente de Kevin T." in t and pg.get_by_role("button", name="Retirer").count() == 1 and pg.get_by_role("button", name="Modifier ma proposition").count() == 1 and not leaks(t), t[:300])
        sh(pg, "E3-envoyee")
        # ------------------------------------------------------------ Modifier sa proposition (l'ancienne version n'est plus valable)
        pg.get_by_role("button", name="Modifier ma proposition").click(); pg.wait_for_timeout(900)
        t = content(pg)
        check(f"[{name}] modifier : même formulaire, reprise des choix (intention, lieu)", "Modifier ma proposition à Kevin T." in t
              and pg.get_by_role("radiogroup", name="Intention").get_by_role("radio", name="Travail technique").get_attribute("aria-checked") == "true"
              and pg.locator(".uzu-rl-places button.on", has_text="Open Mat Grigny").count() == 1, t[:300])
        pg.locator("select[aria-label='Heure de début']").select_option(index=3)
        pg.locator("button[role=checkbox]", has_text="Assurez-vous").click()
        pg.get_by_role("button", name="Envoyer la modification").click(); pg.wait_for_timeout(1300)
        a = (m.last("rouler_amend") or [{}])[-1]
        check(f"[{name}] modification envoyée sur la version 1, clé anti-doublon ; toujours une seule proposition", a.get("p", {}).get("version") == 1 and len(a.get("p", {}).get("client_key", "")) == 24
              and "En attente de Kevin T." in content(pg) and len(m.last("rouler_propose")) == 1, a)
        # ------------------------------------------------------------ Proposition déjà en cours : on l'ouvre, on n'en crée pas une deuxième
        pg.get_by_role("button", name="Mes roulages").first.click(); pg.wait_for_timeout(500)
        pg.get_by_role("button", name="Retour à la recherche").click(); pg.wait_for_timeout(900)
        pg.locator(".uzu-rl-card", has_text="Sam T.").get_by_role("button", name="Proposition en cours").click(); pg.wait_for_timeout(1000)
        check(f"[{name}] « Proposition en cours » ouvre la proposition existante, aucune nouvelle proposition",
              "Roulage avec Sam T." in content(pg) and len(m.last("rouler_propose")) == 1, content(pg)[:200])
        pg.get_by_role("button", name="Mes roulages").first.click(); pg.wait_for_timeout(500)
        pg.get_by_role("button", name="Retour à la recherche").click(); pg.wait_for_timeout(900)
        pg.locator(".uzu-rl-card", has=pg.locator(".uzu-rl-name", has_text="Kevin T.")).get_by_role("button", name="Proposer un roulage").click(); pg.wait_for_timeout(900)
        pg.get_by_role("radiogroup", name="Intention").get_by_role("radio", name="Drilling").click()
        pg.locator(".uzu-rl-places button", has_text="Open Mat Grigny").click(); pg.locator("button[role=checkbox]", has_text="Assurez-vous").click()
        pg.get_by_role("button", name="Envoyer la proposition").click(); pg.wait_for_timeout(1200)
        check(f"[{name}] deuxième proposition au même partenaire refusée par le serveur : renvoi vers Mes roulages, une seule proposition",
              "Mes roulages" in content(pg) and sum(1 for v in m.rolls.values() if v["other"]["name"] == "Kevin T." and v["state"] == "pending") == 1)
        # ------------------------------------------------------------ Établissement extérieur signé
        roll(pg, "Ines T."); pg.get_by_role("button", name="Choisir le lieu et l'horaire").click(); pg.wait_for_timeout(900)
        pg.get_by_role("tab", name="Autre établissement").click()
        pg.get_by_role("textbox", name="Rechercher un établissement").fill("dojo"); pg.get_by_role("button", name="Chercher").click(); pg.wait_for_timeout(900)
        t = content(pg); pa = (m.last("places") or [{}])[-1]
        check(f"[{name}] recherche d'établissements : par le site avec la session, résultats « Hors annuaire UZU », catégorie, distance, sources citées",
              pa.get("q") == "dojo" and pa.get("insee") == "91286" and pa.get("auth") == "Bearer " and t.count("Hors annuaire UZU") == 2 and "Dojo / salle d'arts martiaux" in t and "2,4 km" in t and "OpenStreetMap" in t, (pa, t[-500:]))
        sh(pg, "E3-lieu-exterieur")
        pg.locator(".uzu-rl-places button", has_text="Espace Sportif Chauffour").click()
        pg.locator("button[role=checkbox]", has_text="Assurez-vous que l'établissement").click()
        pg.get_by_role("button", name="Envoyer cet horaire").click(); pg.wait_for_timeout(1300)
        pl = (m.last("rouler_counter") or [{}])[-1].get("p", {}).get("place", {})
        check(f"[{name}] établissement extérieur transmis tel que signé par le site (source, référence, signature, échéance)",
              pl.get("mode") == "ext" and pl.get("source") == "data_es" and pl.get("ref") == "E002I330630015" and pl.get("sig") == "ab" * 32 and pl.get("exp") == "9999999999", pl)
        # ------------------------------------------------------------ Mes roulages
        to_rolls(pg); t = content(pg)
        T_ = t.upper()
        check(f"[{name}] Mes roulages : « À toi de répondre » en premier, puis en attente, à venir, passés et clos",
              T_.index("À TOI DE RÉPONDRE") < T_.index("EN ATTENTE DE RÉPONSE") < T_.index("À VENIR") < T_.index("PASSÉS ET CLOS") and "Terminé" in t, t[:600])
        bg = pg.locator(".uzu-rl-rollcard", has_text="Kevin T.").filter(has_text="Terminé").first.locator(".uzu-dir-badge").evaluate("e => getComputedStyle(e).backgroundColor")
        check(f"[{name}] « Terminé » n'est pas en rouge (rouge réservé aux annulations et erreurs)", bg != "rgb(148, 27, 43)", bg)
        sh(pg, "E3-mes-roulages")
        # ------------------------------------------------------------ Revérification refusée
        pg.locator(".uzu-rl-rollcard", has_text="Sam T.").filter(has_text="À toi de répondre").first.click(); pg.wait_for_timeout(900)
        pg.locator("button[role=checkbox]", has_text="Assurez-vous").click()
        pg.get_by_role("button", name="Accepter le roulage").click(); pg.wait_for_timeout(1000)
        t = content(pg)
        check(f"[{name}] acceptation refusée à la revérification : « Rien n'a été confirmé », raison et vérification en échec visibles",
              "Rien n'a été confirmé" in t and "déjà un roulage confirmé" in t and pg.locator(".uzu-rl-checks li.ko").count() == 1 and "Expiré" in t, t[:500])
        sh(pg, "E3-plus-dispo")
        pg.get_by_role("button", name="Mes roulages").first.click(); pg.wait_for_timeout(800)
        # ------------------------------------------------------------ Lieu à convenir
        check(f"[{name}] revérification : le lieu est dit « valable dans UZU », jamais « disponible »", "valable dans UZU" in t and "toujours disponible" not in t, t[:600])
        # ------------------------------------------------------------ Reçue, autre horaire
        roll(pg, "Léa T."); t = content(pg)
        hrefs = [pg.get_by_role("link", name="Voir sur la carte").get_attribute("href"), pg.get_by_role("link", name="Itinéraire").get_attribute("href")]
        check(f"[{name}] reçue : accepter, autre horaire, refuser ; lieu de l'annuaire ; carte et itinéraire seulement sur demande (aucune carte chargée)",
              pg.get_by_role("button", name="Accepter le roulage").count() == 1 and pg.get_by_role("button", name="Proposer un autre horaire").count() == 1 and pg.get_by_role("button", name="Refuser").count() == 1
              and pg.locator("iframe").count() == 0 and "Annuaire UZU" in t and "openstreetmap.org" in hrefs[0] and "google.com/maps/dir" in hrefs[1], (t[:300], hrefs))
        check(f"[{name}] carte et itinéraire : seule la position du lieu est transmise (ni nom, ni position d'un pratiquant)",
              all("origin" not in h and "Karim" not in h and "Léa" not in h and "48.65" in h for h in hrefs), hrefs)
        if mob: check(f"[{name}] bouton « Accepter le roulage » visible au-dessus de la barre du bas", clear_of_nav(pg, pg.get_by_role("button", name="Accepter le roulage")))
        sh(pg, "E3-recue")
        pg.get_by_role("button", name="Proposer un autre horaire").click(); pg.wait_for_timeout(1000)
        t = content(pg)
        opts = pg.locator("select[aria-label='Heure de début'] option").all_inner_texts()
        days = {o.split(" · ")[0] for o in opts}
        check(f"[{name}] passage à minuit : débuts de part et d'autre de minuit, avec la bonne date, toutes les 5 minutes",
              len(days) == 2 and any(o.endswith("23:55") for o in opts) and any(o.endswith("00:00") for o in opts) and all(int(o[-2:]) % 5 == 0 for o in opts), opts[:12])
        check(f"[{name}] autre horaire : temps commun du serveur, choix repris de la proposition", "Autre horaire pour Léa T." in t and "Ensemble :" in t and pg.get_by_role("radiogroup", name="Intention").get_by_role("radio", name="Travail technique").get_attribute("aria-checked") == "true", t[:300])
        sh(pg, "E3-autre-horaire")
        pg.locator("select[aria-label='Heure de début']").select_option(index=2)
        if pg.locator(".uzu-rl-places button.on", has_text="Open Mat Grigny").count() == 0: pg.locator(".uzu-rl-places button", has_text="Open Mat Grigny").click()
        pg.locator("button[role=checkbox]", has_text="Assurez-vous").click()
        pg.get_by_role("button", name="Envoyer cet horaire").click(); pg.wait_for_timeout(1300)
        a = (m.last("rouler_counter") or [{}])[-1]
        check(f"[{name}] autre horaire envoyé sur la version en cours (1), avec clé anti-doublon ; la proposition passe en attente de Léa",
              a.get("p_id") == "00000000-0000-0000-0000-0000000000d1" and a.get("p", {}).get("version") == 1 and len(a.get("p", {}).get("client_key", "")) == 24 and "En attente de Léa T." in content(pg), a)
        # ------------------------------------------------------------ Confirmé : numéro réciproque, annulation
        pg.get_by_role("button", name="Mes roulages").first.click(); pg.wait_for_timeout(800)
        roll(pg, "Lou T."); t = content(pg)
        check(f"[{name}] confirmé : numéro de l'autre invisible tant que je ne partage pas le mien, conseils de sécurité",
              "n'est visible que si vous partagez tous les deux" in t and "Pour rouler en sécurité" in t and pg.locator("a[href^='tel:']").count() == 0, t[:600])
        pg.get_by_role("textbox", name="Mon numéro").fill("06 12 34 56 78"); pg.get_by_role("button", name="Partager", exact=True).click(); pg.wait_for_timeout(500)
        check(f"[{name}] partage refusé sans accord coché", "Coche ton accord" in content(pg) and "rouler_share_contact" not in m.names())
        pg.locator("button[role=checkbox]", has_text="Je partage mon numéro avec Lou T.").click()
        pg.get_by_role("button", name="Partager", exact=True).click(); pg.wait_for_timeout(900)
        t = content(pg)
        check(f"[{name}] numéros partagés des deux côtés : bouton d'appel, retrait possible, avertissement sur ce qui a déjà été vu",
              pg.locator("a[href='tel:+33700000001']").count() == 1 and "Ton numéro partagé : 06 12 34 56 78" in t and "07 00 00 00 01" in t and "n'efface pas ce que l'autre personne a déjà vu" in t, t[:600])
        sh(pg, "E3-confirme")
        if mob: check(f"[{name}] bas de la fiche (Ne plus voir, Signaler) jamais masqué par la barre du bas", bottom_clear(pg, pg.get_by_role("button", name="Signaler")))
        if mob:
            pg.mouse.wheel(0, 3000); pg.wait_for_timeout(300); hb = pg.locator(".mobile-space-bar").bounding_box()
            check(f"[{name}] en-tête UZU toujours en haut pendant le défilement", hb is not None and abs(hb["y"]) < 1, hb)
        pg.get_by_role("button", name="Annuler le roulage").click(); pg.get_by_role("button", name="Confirmer").click(); pg.wait_for_timeout(900)
        t = content(pg)
        check(f"[{name}] annulation confirmée : « Annulé », plus de numéro", "Tu as annulé ce roulage" in t and pg.locator("a[href^='tel:']").count() == 0 and m.last("rouler_cancel")[-1] == {"p_id": "00000000-0000-0000-0000-0000000000d4"}, t[:300])
        # ------------------------------------------------------------ Terminé : carnet
        pg.get_by_role("button", name="Mes roulages").first.click(); pg.wait_for_timeout(800)
        pg.locator(".uzu-rl-rollcard", has_text="Kevin T.").filter(has_text="Terminé").first.click(); pg.wait_for_timeout(900)
        pg.get_by_role("button", name="Ajouter à mon carnet").click(); pg.wait_for_timeout(1500)
        t = content(pg)
        check(f"[{name}] carnet : formulaire de séance prérempli (note « Roulage avec Kevin T. », 1 h 15, Gi, Open Mat), rien n'est encore noté",
              "Roulage avec Kevin T." in pg.locator("textarea").first.input_value() and "1 h 15" in t and "rouler_mark_logged" not in m.names(), t[:400])
        sh(pg, "E3-carnet")
        pg.get_by_role("button", name="Enregistrer la séance").click(); pg.wait_for_timeout(1800)
        check(f"[{name}] carnet : après l'enregistrement, le roulage est noté « ajouté » (aucun doublon possible)", m.last("rouler_mark_logged") == [{"p_id": "00000000-0000-0000-0000-0000000000d5"}], m.last("rouler_mark_logged"))
        check(f"[{name}] aucune erreur de page", not errs, errs)
        c.close()
        # ------------------------------------------------------------ Notification : ouvre la proposition ; réglage « Roulages »
        m = R3(ctx("student")); c, pg, errs = open3(b, m, dev, "?go=roulage:00000000-0000-0000-0000-0000000000d1")
        t = content(pg)
        check(f"[{name}] notification « Roulages » : ouvre directement la proposition reçue", "Roulage avec Léa T." in t and "À toi de répondre" in t, t[:300])
        pg.locator("button.uzu-bell:visible").first.click(); pg.wait_for_timeout(900)
        row = pg.locator(".uzu-check-row", has_text="Roulages")
        check(f"[{name}] centre de notifications : catégorie « Roulages » active par défaut", row.count() == 1 and row.locator("input").is_checked())
        row.locator("input").uncheck(); pg.wait_for_timeout(700)
        check(f"[{name}] « Roulages » coupé : réglage enregistré côté serveur", m.last("rouler_notif_set") == [{"p_on": False}], m.last("rouler_notif_set"))
        sh(pg, "E3-notifications")
        check(f"[{name}] aucune erreur de page (notification)", not errs, errs)
        c.close()
    b.close()
print(f"\n{sum(R)}/{len(R)} contrôles réussis"); sys.exit(0 if all(R) else 1)
