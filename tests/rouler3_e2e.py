# « Où rouler ? » étape 3 (propositions de roulage), sur base simulée, téléphone et ordinateur.
# Lancer après la construction simulée (voir tests/directory_e2e.py) et npx next start -p 3100.
# Parcours : proposer depuis la recherche (annuaire UZU puis établissement extérieur signé), avertissement obligatoire,
# Mes roulages, accepter (succès et revérification refusée), « à convenir » non confirmable, autre horaire versionné,
# refuser, numéro réciproque, annuler, carnet après la fin, notification qui ouvre la proposition, réglage « Roulages ».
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
        s.add("00000000-0000-0000-0000-0000000000d1", "Léa T.", "pending", "target", T + M(180), 90, UZU_PLACE, win=win, counters_left=2)
        s.add("00000000-0000-0000-0000-0000000000d2", "Sam T.", "pending", "target", T + M(240), 60, {**UZU_PLACE, "mode": "ext", "source": "data_es", "external": True, "name": "Gymnase du Test", "category": "gymnase", "slug": None}, win=win)
        s.add("00000000-0000-0000-0000-0000000000d3", "Ines T.", "pending", "target", T + M(200), 60, {"mode": "tbd"}, win=win, counters_left=3)
        s.add("00000000-0000-0000-0000-0000000000d4", "Lou T.", "confirmed", "author", T + M(1440), 60, UZU_PLACE)
        s.add("00000000-0000-0000-0000-0000000000d5", "Kevin T.", "done", "author", T - M(1500), 75, UZU_PLACE)
    def add(s, rid, other, state, role, start, minutes, place, win=None, counters_left=3, version=1):
        s.rolls[rid] = {"id": rid, "version": version, "state": state, "reason": None, "role": role, "opened_by_me": role == "author", "closed_by_me": False,
            "other": {"name": other, "belt": None, "years": None, "club": None}, "starts_at": iso(start), "ends_at": iso(start + M(minutes)), "tz": "Europe/Paris", "minutes": minutes,
            "min_minutes": 30, "discipline": "jjb_gi", "intensity": "technique", "intention": "technique", "counters": 3 - counters_left, "counters_left": counters_left, "place": place,
            "phone": {"mine": None, "other": None}, "logged": False, "created_at": iso(s.T), "confirmed_at": None, "closed_at": None, "_win": win}
        s.can(rid)
    def can(s, rid):
        r = s.rolls[rid]; st, tg = r["state"], r["role"] == "target"
        r["can"] = {**CAN0, "accept": st == "pending" and tg and r["place"]["mode"] != "tbd", "counter": st == "pending" and tg and r["counters_left"] > 0, "decline": st == "pending" and tg,
                    "withdraw": st == "pending" and not tg, "cancel": st == "confirmed", "share": st in ("confirmed", "done"), "log": st == "done" and not r["logged"]}
    def view(s, rid, full=False):
        r = {k: v for k, v in s.rolls[rid].items() if not k.startswith("_")}
        if full:
            r["checks"] = [{"k": k, "ok": True} for k in ("horaire", "securite", "creneau", "disponible", "lieu")] if r["state"] == "pending" else None
            r["window"] = s.rolls[rid]["_win"] if r["state"] == "pending" and r["role"] == "target" else None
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
                for x in L: x["pending"] = x["handle"] == "h-sam"
                return J({"commune": {"insee": "91286", "nom": "Grigny", "dep": "91", "tz": "Europe/Paris"}, "radius": 25, "when": "now", "minutes": p.get("minutes", 30), "required_minutes": p.get("minutes", 30),
                          "window": {"start": iso(s.T), "end": iso(s.T + M(p.get("minutes", 30))), "tz": "Europe/Paris"}, "now": iso(s.T), "results": L})
            if fn in ("rouler_rolls", "rouler_roll", "rouler_propose", "rouler_counter", "rouler_accept", "rouler_decline", "rouler_withdraw", "rouler_cancel",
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
                    s.add(rid, part["name"], "pending", "author", datetime.datetime.fromisoformat(p["start"].replace("Z", "+00:00")), p["minutes"], place)
                    return J({"ok": True, "roll": s.view(rid)})
                rid = a.get("p_id"); x = s.rolls.get(rid)
                if fn == "rouler_accept":
                    if rid == "00000000-0000-0000-0000-0000000000d2":
                        x["state"], x["reason"] = "expired", "busy"; s.can(rid)
                        return J({"ok": False, "reason": "busy", "checks": [{"k": k, "ok": k != "disponible"} for k in ("horaire", "securite", "creneau", "disponible", "lieu")], "roll": s.view(rid)})
                    if a["p_version"] != x["version"]: return E("La proposition a changé : recharge pour voir la dernière version")
                    x["state"], x["confirmed_at"] = "confirmed", iso(s.T); s.can(rid); return J({"ok": True, "roll": s.view(rid)})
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
def open3(b, m, vp, mob, url=""):
    c, pg, errs = open_page(b, m, sess("00000000-0000-0000-0000-0000000000b1", "karim@test.fr", "Karim Adherent"), vp, mob)
    pg.route("**/api/places/search", places_route(m))
    pg.route("https://www.openstreetmap.org/**", lambda route: route.fulfill(status=200, content_type="text/html", body="<html><body>carte</body></html>"))
    if url: pg.goto(BASE + url); pg.wait_for_timeout(2500)
    return c, pg, errs
def roll(pg, who): pg.locator(".uzu-rl-rollcard", has_text=who).first.click(); pg.wait_for_timeout(900)
def to_rolls(pg): pg.get_by_role("button", name="Mes roulages").first.click(); pg.wait_for_timeout(900)
SHOT3 = "/tmp/rouler3-shots/"; os.makedirs(SHOT3, exist_ok=True)

with sync_playwright() as p:
    b = p.chromium.launch(executable_path="/usr/bin/google-chrome")
    for name, vp in [("mob", {"width": 390, "height": 844}), ("desk", {"width": 1280, "height": 900})]:
        mob = name == "mob"; sh = lambda pg, f: pg.screenshot(path=SHOT3 + f + ("-mobile" if mob else "-ordinateur") + ".png", full_page=True)
        m = R3(ctx("student")); c, pg, errs = open3(b, m, vp, mob)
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
        check(f"[{name}] formulaire : temps commun affiché, débuts au quart d'heure, 7 durées dont celles hors temps commun grisées",
              "Temps commun" in t and len(opts) >= 2 and all(o.split("· ")[-1][-2:] in ("00", "15", "30", "45") for o in opts) and pg.get_by_role("radiogroup", name="Durée").get_by_role("radio").count() == 7, (t[:300], opts[:4]))
        check(f"[{name}] formulaire : intensité du partenaire (Modéré), 6 intentions, discipline commune (Gi)",
              "Modéré" in t and "Reprise progressive" in t and "Drilling" in t and pg.get_by_role("radiogroup", name="Intention").get_by_role("radio").count() == 6 and pg.get_by_role("radiogroup", name="Discipline").get_by_role("radio").count() == 1, t[-900:])
        pg.get_by_role("radiogroup", name="Intention").get_by_role("radio", name="Travail technique").click()
        pg.get_by_role("radio", name="1 h", exact=True).click()
        pg.locator(".uzu-rl-places button", has_text="Open Mat Grigny").click()
        pg.get_by_role("button", name="Envoyer la proposition").click(); pg.wait_for_timeout(600)
        check(f"[{name}] envoi refusé tant que l'avertissement sur le lieu n'est pas coché, rien n'est envoyé", "Coche l'avertissement" in content(pg) and "rouler_propose" not in m.names())
        pg.locator("button[role=checkbox]", has_text="Assurez-vous que l'établissement").click()
        check(f"[{name}] récapitulatif avant envoi", "Travail technique" in pg.locator(".uzu-rl-recap").inner_text() and "Open Mat Grigny" in pg.locator(".uzu-rl-recap").inner_text())
        sh(pg, "E3-proposer")
        pg.get_by_role("button", name="Envoyer la proposition").click(); pg.wait_for_timeout(1500)
        a = (m.last("rouler_propose") or [{}])[-1]; pp = a.get("p", {})
        check(f"[{name}] proposition envoyée : poignée, 60 min, Gi, modéré, travail technique, club de l'annuaire, avertissement, clé anti-doublon",
              a.get("p_handle") == "h-kevin" and pp.get("minutes") == 60 and pp.get("discipline") == "jjb_gi" and pp.get("intensity") == "modere" and pp.get("intention") == "technique" and pp.get("place") == {"mode": "uzu", "slug": "open-mat-grigny"}
              and pp.get("place_ack") is True and len(pp.get("client_key", "")) == 24 and pp.get("min_minutes") == 30 and pp.get("start", "").endswith("Z"), a)
        t = content(pg)
        check(f"[{name}] après envoi : la proposition s'ouvre, « En attente de Kevin T. », retrait possible, aucun identifiant de compte",
              "En attente de Kevin T." in t and pg.get_by_role("button", name="Retirer ma proposition").count() == 1 and not leaks(t), t[:300])
        sh(pg, "E3-envoyee")
        # ------------------------------------------------------------ Établissement extérieur signé
        pg.get_by_role("button", name="Mes roulages").first.click(); pg.wait_for_timeout(500)
        pg.get_by_role("button", name="Retour à la recherche").click(); pg.wait_for_timeout(900)
        pg.locator(".uzu-rl-card", has=pg.locator(".uzu-rl-name", has_text="Kevin T.")).get_by_role("button", name="Proposer un roulage").click(); pg.wait_for_timeout(900)
        pg.get_by_role("tab", name="Autre établissement").click()
        pg.get_by_role("textbox", name="Rechercher un établissement").fill("dojo"); pg.get_by_role("button", name="Chercher").click(); pg.wait_for_timeout(900)
        t = content(pg); pa = (m.last("places") or [{}])[-1]
        check(f"[{name}] recherche d'établissements : par le site avec la session, résultats « Hors annuaire UZU », catégorie, distance, sources citées",
              pa.get("q") == "dojo" and pa.get("insee") == "91286" and pa.get("auth") == "Bearer " and t.count("Hors annuaire UZU") == 2 and "Dojo / salle d'arts martiaux" in t and "2,4 km" in t and "OpenStreetMap" in t, (pa, t[-500:]))
        sh(pg, "E3-lieu-exterieur")
        pg.locator(".uzu-rl-places button", has_text="Espace Sportif Chauffour").click()
        pg.get_by_role("radiogroup", name="Intention").get_by_role("radio", name="Drilling").click()
        pg.locator("button[role=checkbox]", has_text="Assurez-vous que l'établissement").click()
        pg.get_by_role("button", name="Envoyer la proposition").click(); pg.wait_for_timeout(1300)
        pl = (m.last("rouler_propose") or [{}])[-1].get("p", {}).get("place", {})
        check(f"[{name}] établissement extérieur transmis tel que signé par le site (source, référence, signature, échéance)",
              pl.get("mode") == "ext" and pl.get("source") == "data_es" and pl.get("ref") == "E002I330630015" and pl.get("sig") == "ab" * 32 and pl.get("exp") == "9999999999", pl)
        # ------------------------------------------------------------ Mes roulages
        to_rolls(pg); t = content(pg)
        check(f"[{name}] Mes roulages : « À toi de répondre » en premier, en attente, à venir, passés",
              t.index("À toi de répondre") < t.index("En attente de réponse") < t.index("À venir") < t.index("Passés et clos") and "Terminé" in t, t[:600])
        sh(pg, "E3-mes-roulages")
        # ------------------------------------------------------------ Revérification refusée
        roll(pg, "Sam T."); pg.locator("button[role=checkbox]", has_text="Assurez-vous").click()
        pg.get_by_role("button", name="Accepter et confirmer").click(); pg.wait_for_timeout(1000)
        t = content(pg)
        check(f"[{name}] acceptation refusée à la revérification : « Rien n'a été confirmé », raison et vérification en échec visibles",
              "Rien n'a été confirmé" in t and "déjà un roulage confirmé" in t and pg.locator(".uzu-rl-checks li.ko").count() == 1 and "Expiré" in t, t[:500])
        sh(pg, "E3-plus-dispo")
        pg.get_by_role("button", name="Mes roulages").first.click(); pg.wait_for_timeout(800)
        # ------------------------------------------------------------ Lieu à convenir
        roll(pg, "Ines T."); t = content(pg)
        check(f"[{name}] « à convenir » : pas d'acceptation possible, « Choisir le lieu (autre horaire) » proposé",
              pg.get_by_role("button", name="Accepter et confirmer").count() == 0 and pg.get_by_role("button", name="Choisir le lieu (autre horaire)").count() == 1 and "lieu précis" in t, t[:400])
        pg.get_by_role("button", name="Mes roulages").first.click(); pg.wait_for_timeout(800)
        # ------------------------------------------------------------ Reçue, autre horaire
        roll(pg, "Léa T."); t = content(pg)
        check(f"[{name}] reçue : accepter, autre horaire, refuser ; lieu de l'annuaire avec carte et itinéraire ; « 2 autres horaires possibles »",
              pg.get_by_role("button", name="Accepter et confirmer").count() == 1 and pg.get_by_role("button", name="Proposer un autre horaire").count() == 1 and pg.get_by_role("button", name="Refuser").count() == 1
              and pg.locator("iframe.uzu-rl-map").count() == 1 and pg.get_by_role("link", name="Itinéraire").count() == 1 and "Annuaire UZU" in t and "2 autres horaires possibles" in t, t[:500])
        sh(pg, "E3-recue")
        pg.get_by_role("button", name="Proposer un autre horaire").click(); pg.wait_for_timeout(1000)
        t = content(pg)
        check(f"[{name}] autre horaire : temps commun du serveur, choix repris de la proposition", "Autre horaire pour Léa T." in t and "Temps commun" in t and pg.get_by_role("radiogroup", name="Intention").get_by_role("radio", name="Travail technique").get_attribute("aria-checked") == "true", t[:300])
        sh(pg, "E3-autre-horaire")
        pg.locator("select[aria-label='Heure de début']").select_option(index=2)
        pg.locator(".uzu-rl-places button", has_text="Open Mat Grigny").click()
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
              pg.locator("a[href='tel:+33700000001']").count() == 1 and "Retirer mon numéro" in t and "n'efface pas ce que l'autre personne a déjà vu" in t, t[:600])
        sh(pg, "E3-confirme")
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
        m = R3(ctx("student")); c, pg, errs = open3(b, m, vp, mob, "?go=roulage:00000000-0000-0000-0000-0000000000d1")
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
