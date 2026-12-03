// « Où rouler ? » D5 — recherche d'établissements : tests sans réseau (node tests/places_unit.mjs)
// Option : PSQL_DB=rl vérifie qu'une signature du site est reconnue par la base (rouler_place_sig), avec PostgreSQL local.
import { searchPlaces, fromDataEs, fromPhoton, canonical, hmacHex, clean, tidy, dataEsUrl, photonUrl, _reset } from "../lib/uzu/places-search.ts"
import { execFileSync } from "node:child_process"
import { writeFileSync } from "node:fs"

const R = []; const ok = (l, c, g = "") => { R.push(!!c); console.log((c ? "✔ " : "✖ ") + l + (c ? "" : " → " + JSON.stringify(g).slice(0, 300))) }
const SECRET = "ab".repeat(32), UID = "11111111-2222-3333-4444-555555555555"
const b64 = o => Buffer.from(JSON.stringify(o)).toString("base64url")
const TOKEN = `${b64({ alg: "HS256" })}.${b64({ sub: UID, role: "authenticated" })}.c2ln`
const env = { supabaseUrl: "https://ntypsrdwxrkanahhuixx.supabase.co", anonKey: "anon-key-de-test-xxxxxxxxxxxxxxxx", secret: SECRET }

// Réponses réelles relevées le 2/12/2026 (Bordeaux), raccourcies
const ES = { total_count: 3, results: [
  { equip_numero: "E002I330630015", inst_nom: "ESPACE SPORTIF CHAUFFOUR", equip_nom: "SALLE D'ARTS MARTIAUX", equip_type_name: "Dojo / Salle d'arts martiaux", inst_adresse: "15 Rue Chauffour", inst_cp: "33000", new_name: "Bordeaux", new_code: "33063", equip_coordonnees: { lon: -0.5903, lat: 44.83999 }, equip_url: null },
  { equip_numero: "E001I330630095", inst_nom: "Palais des sports", equip_nom: "Palais des sports", equip_type_name: "Salle multisports (gymnase)", inst_adresse: "Place de la Ferme Richemont", inst_cp: "33000", new_name: "Bordeaux", new_code: "33063", equip_coordonnees: { lon: -0.57258, lat: 44.83601 }, equip_url: "http://pas-https.example" },
  { equip_numero: "E009X", inst_nom: "Piscine", equip_nom: "Bassin", equip_type_name: "Bassin sportif de natation", new_code: "33063", equip_coordonnees: { lon: -0.57, lat: 44.83 } },
] }
const PH = { features: [
  { properties: { osm_type: "N", osm_id: 12746823272, osm_key: "leisure", osm_value: "fitness_centre", housenumber: "511", name: "Fitness Park", street: "Cours de la Libération", city: "Talence", postcode: "33400" }, geometry: { coordinates: [-0.5936249, 44.8031106] } },
  { properties: { osm_type: "N", osm_id: 1, osm_key: "amenity", osm_value: "restaurant", name: "Chez Paul" }, geometry: { coordinates: [-0.58, 44.84] } },
  { properties: { osm_type: "W", osm_id: 2, osm_key: "leisure", osm_value: "sports_centre" }, geometry: { coordinates: [-0.58, 44.84] } },
  { properties: { osm_type: "N", osm_id: 3, osm_key: "leisure", osm_value: "fitness_centre", name: "Loin d'ici" }, geometry: { coordinates: [2.35, 48.85] } },
] }
let calls = []
const fakeFetch = (mode = {}) => async (url, init = {}) => {
  calls.push({ url: String(url), headers: init.headers || {} })
  const u = String(url)
  if (u.includes("/rest/v1/geo_communes")) {
    if ((init.headers || {}).Authorization !== `Bearer ${TOKEN}` || mode.badToken) return new Response("{}", { status: 401 })
    return Response.json(u.includes("insee=eq.33063") ? [{ lat: 44.86, lon: -0.59 }] : [])
  }
  if (u.startsWith("https://equipements.sports.gouv.fr/")) return mode.esDown ? new Response("x", { status: 503 }) : Response.json(ES)
  if (u.startsWith("https://photon.komoot.io/")) return mode.osmDown ? Promise.reject(new Error("réseau")) : Response.json(PH)
  throw new Error("adresse inattendue " + u)
}
const req = (body, h = {}) => new Request("https://uzu-test.vercel.app/api/places/search", { method: "POST", body: JSON.stringify(body),
  headers: { origin: "https://uzu-test.vercel.app", host: "uzu-test.vercel.app", authorization: `Bearer ${TOKEN}`, "content-type": "application/json", ...h } })

// ---------- Conversion ----------
const a = fromDataEs(ES.results[0])
ok("Data ES : dojo converti (nom lisible, adresse, commune, INSEE, coordonnées à 5 décimales)", a && a.category === "dojo" && a.name === "Espace Sportif Chauffour · Salle d'Arts Martiaux"
  && a.address === "15 Rue Chauffour, 33000" && a.insee === "33063" && a.lat === "44.83999" && a.ref === "E002I330630015", a)
ok("Data ES : nom identique non répété, adresse non https ignorée", fromDataEs(ES.results[1]).name === "Palais des sports" && fromDataEs(ES.results[1]).url === "")
ok("Data ES : catégorie non sportive pour le roulage (piscine) écartée", fromDataEs(ES.results[2]) === null)
const o = fromPhoton(PH.features[0])
ok("OpenStreetMap : salle de fitness convertie, lien vers la fiche OSM", o && o.category === "fitness" && o.ref === "N12746823272" && o.address === "511 Cours de la Libération, 33400"
  && o.url === "https://www.openstreetmap.org/node/12746823272", o)
ok("OpenStreetMap : restaurant et lieu sans nom écartés", fromPhoton(PH.features[1]) === null && fromPhoton(PH.features[2]) === null)
ok("nettoyage : « | » et caractères de contrôle retirés (pas d'injection dans le texte signé)", clean("a|b\nc\u0000d", 50) === "a b c d" && tidy("DOJO MUNICIPAL DE LA PLAINE") === "Dojo Municipal de la Plaine" && tidy("Dojo du Lac") === "Dojo du Lac")
ok("requête Data ES : rayon, types sportifs, ouverts au public, tri par distance, guillemets neutralisés",
  decodeURIComponent(dataEsUrl(44.86, -0.59, 'ju"do')).includes("within_distance(equip_coordonnees, geom'POINT(-0.59 44.86)', 15km)")
  && decodeURIComponent(dataEsUrl(44.86, -0.59, "")).includes('equip_ouv_public_bool = "true"') && decodeURIComponent(dataEsUrl(44.86, -0.59, 'ju"do')).includes('search("ju do")')
  && dataEsUrl(1, 2, "").includes("order_by="))
ok("requête Photon : seulement les étiquettes sportives", photonUrl(44.86, -0.59, "fitness").includes("osm_tag=leisure%3Afitness_centre") && !photonUrl(1, 2, "x").includes("restaurant"))

// ---------- Route ----------
_reset(); calls = []
let r = await searchPlaces(req({ insee: "33063", q: "fitness" }), env, fakeFetch())
let j = await r.json()
ok("recherche : 200, trois établissements (dojo, gymnase, fitness), plus proches d'abord, lieu à 900 km écarté", r.status === 200 && j.places.length === 3
  && j.places.every((p, i, l) => i === 0 || l[i - 1].km <= p.km) && !j.places.some(p => p.name === "Loin d'ici"), j)
ok("chaque résultat est signé et daté (30 min) ; attribution des sources", j.places.every(p => /^[0-9a-f]{64}$/.test(p.sig) && +p.exp > Date.now() / 1000 + 1700)
  && j.attribution.includes("OpenStreetMap") && j.sources.data_es && j.sources.osm)
ok("signature = HMAC du texte canonique (vérifiable par la base)", await hmacHex(canonical(j.places[0]), SECRET) === j.places[0].sig)
ok("le jeton de session est vérifié par la base (appel Supabase avec le jeton) ; aucun jeton vers les fournisseurs",
  calls.some(c => c.url.includes("/rest/v1/geo_communes") && c.headers.Authorization === `Bearer ${TOKEN}`)
  && calls.filter(c => !c.url.includes("supabase.co")).every(c => !JSON.stringify(c).includes(TOKEN)))
calls = []
r = await searchPlaces(req({ insee: "33063", q: "fitness" }), env, fakeFetch())
ok("même recherche dans les 10 min : servie de mémoire, aucun appel aux fournisseurs", r.status === 200 && !calls.some(c => !c.url.includes("supabase.co")))
r = await searchPlaces(req({ insee: "33063", q: "" }), env, fakeFetch())
j = await r.json()
ok("sans texte : Data ES seul (Photon exige un texte)", r.status === 200 && j.places.length === 2 && j.places.every(p => p.source === "data_es"), j)
_reset()
r = await searchPlaces(req({ insee: "33063", q: "dojo" }), env, fakeFetch({ esDown: true, osmDown: true }))
j = await r.json()
ok("fournisseurs indisponibles : réponse vide et claire (annuaire UZU et « à convenir » restent possibles)", r.status === 200 && j.places.length === 0 && !j.sources.data_es && !j.sources.osm, j)

// ---------- Refus ----------
ok("autre site refusé", (await searchPlaces(req({ insee: "33063" }, { origin: "https://pirate.example" }), env, fakeFetch())).status === 403)
_reset()
ok("application iPhone (capacitor://localhost) acceptée", (await searchPlaces(req({ insee: "33063", q: "dojo" }, { origin: "capacitor://localhost" }), env, fakeFetch())).status === 200)
_reset()
ok("application Android (https://localhost) acceptée", (await searchPlaces(req({ insee: "33063", q: "dojo" }, { origin: "https://localhost" }), env, fakeFetch())).status === 200)
ok("faux « localhost » d'un autre schéma refusé", (await searchPlaces(req({ insee: "33063" }, { origin: "http://localhost" }), env, fakeFetch())).status === 403)
ok("sans connexion refusé", (await searchPlaces(req({ insee: "33063" }, { authorization: "" }), env, fakeFetch())).status === 401)
ok("jeton refusé par la base → refusé", (await searchPlaces(req({ insee: "33063" }), env, fakeFetch({ badToken: true }))).status === 401)
ok("commune invalide ou inconnue refusée", (await searchPlaces(req({ insee: "x" }), env, fakeFetch())).status === 400
  && (await searchPlaces(req({ insee: "99999" }), env, fakeFetch())).status === 400)
ok("secret absent : recherche indisponible (503), rien n'est signé", (await searchPlaces(req({ insee: "33063" }), { ...env, secret: "" }, fakeFetch())).status === 503)
ok("GET refusé", (await searchPlaces(new Request("https://uzu-test.vercel.app/api/places/search"), env, fakeFetch())).status === 405)
_reset()
let st = []
for (let i = 0; i < 31; i++) st.push((await searchPlaces(req({ insee: "33063", q: "x" + i }), env, fakeFetch())).status)
ok("limite : 30 recherches par 10 minutes et par personne, la 31e refusée (429)", st.slice(0, 30).every(s => s === 200) && st[30] === 429, st)

// ---------- Base de données : la signature du site est reconnue ----------
if (process.env.PSQL_DB) {
  _reset()
  j = await (await searchPlaces(req({ insee: "33063", q: "fitness" }), env, fakeFetch())).json()
  const p = j.places[0]
  writeFileSync("/tmp/places_sig.json", JSON.stringify({ ...p, mode: "ext" }))
  const sql = `select public.rouler_place_sig(pg_read_file('/tmp/places_sig.json')::jsonb, '${SECRET}') = (pg_read_file('/tmp/places_sig.json')::jsonb->>'sig')`
  const out = execFileSync("su", ["postgres", "-c", `psql -d ${process.env.PSQL_DB} -Atc "${sql}"`]).toString().trim()
  ok("la base (rouler_place_sig) reconnaît la signature produite par le site, accents compris", out === "t", out)
  writeFileSync("/tmp/places_sig.json", JSON.stringify({ ...p, name: p.name + " bis", mode: "ext" }))
  const out2 = execFileSync("su", ["postgres", "-c", `psql -d ${process.env.PSQL_DB} -Atc "${sql}"`]).toString().trim()
  ok("nom modifié après signature : refusé par la base", out2 === "f", out2)
}

const n = R.filter(Boolean).length
console.log(`\n${n}/${R.length} contrôles réussis`)
process.exit(n === R.length ? 0 : 1)
