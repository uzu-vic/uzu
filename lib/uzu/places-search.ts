// « Où rouler ? » D5 : recherche d'établissements sportifs hors annuaire UZU, par le site (jamais du téléphone vers
// les fournisseurs). Deux sources ouvertes et gratuites, sans clé ni abonnement :
//   • Data ES, ministère des Sports (Licence Ouverte 2.0) : dojos, salles de combat, gymnases, salles de remise en forme
//     ouverts au public, France et outre-mer ;
//   • OpenStreetMap via Photon (ODbL, « © contributeurs OpenStreetMap ») : salles de fitness, enseignes, clubs.
// Seules des catégories sportives sont gardées. Chaque résultat est SIGNÉ (HMAC-SHA256, secret serveur partagé avec la
// base) et daté : la base n'enregistre qu'un lieu dont la signature est valide (rouler_place_resolve). Impossible d'y
// faire passer un domicile ou un texte libre.
// Garde-fous : même origine, personne connectée (jeton vérifié par la base), 30 recherches / 10 min par personne,
// résultats gardés 10 min en mémoire, délai court vers les fournisseurs, rien n'est journalisé.
// Module sans dépendance à Next : testé directement par tests/places_unit.mjs.

export type PlaceCat = "dojo" | "salle_combat" | "salle_multisport" | "gymnase" | "complexe" | "fitness"
export type Place = {
  source: "data_es" | "osm"; ref: string; name: string; category: PlaceCat; address: string; city: string; insee: string
  lat: string; lon: string; hours: string; url: string; exp: string; sig: string; km: number
}
type Env = { supabaseUrl: string; anonKey: string; secret: string }
type Fetch = typeof fetch

export const DATA_ES = "https://equipements.sports.gouv.fr/api/explore/v2.1/catalog/datasets/data-es/records"
export const PHOTON = "https://photon.komoot.io/api/"
// Types Data ES relevés le 2/12/2026 (il n'existe pas de type « MMA » : ces salles sont des salles de boxe, des dojos ou de cours collectifs)
export const DATA_ES_TYPES: Record<string, PlaceCat> = {
  "Dojo / Salle d'arts martiaux": "dojo", "Salle de boxe": "salle_combat", "Salle de lutte": "salle_combat",
  "Salle multisports (gymnase)": "gymnase", "Salle de gymnastique sportive": "salle_multisport",
  "Salle de musculation/cardiotraining": "fitness", "Salle de cours collectifs": "fitness", "Salle de culturisme": "fitness",
}
// OpenStreetMap : clubs et salles de JJB, grappling, MMA (centres sportifs, dojos), enseignes de fitness (ON AIR, Fitness Park, Basic-Fit…)
export const OSM_TAGS: Record<string, PlaceCat> = {
  "leisure:fitness_centre": "fitness", "amenity:gym": "fitness", "leisure:sports_centre": "complexe", "amenity:dojo": "dojo", "leisure:sports_hall": "gymnase",
}
const RADIUS_KM = 15, MAX = 25, TTL_MS = 10 * 60_000, SIG_S = 30 * 60, RATE_N = 30, RATE_MS = 10 * 60_000, TIMEOUT_MS = 4000
const JSON_H = { "Content-Type": "application/json", "Cache-Control": "no-store, private", "X-Content-Type-Options": "nosniff", "Referrer-Policy": "no-referrer" }
const deny = (status: number, msg: string) => new Response(JSON.stringify({ error: msg }), { status, headers: JSON_H })

// ---------- Nettoyage et signature (même texte signé que la base : rouler_place_sig) ----------
/** Texte sûr : sans « | », sans caractères de contrôle, espaces réduits, longueur bornée. */
export function clean(s: unknown, max: number): string {
  return String(s ?? "").replace(/[\u0000-\u001f\u007f|]/g, " ").replace(/\s+/g, " ").trim().slice(0, max)
}
/** « ESPACE SPORTIF CHAUFFOUR » → « Espace Sportif Chauffour » (texte tout en capitales seulement). */
export function tidy(s: string): string {
  if (!s || s !== s.toUpperCase() || !/[A-ZÀ-Ý]{3}/.test(s)) return s
  const small = new Set(["de", "du", "des", "la", "le", "les", "et", "à", "au", "aux", "en", "sur"])
  return s.toLowerCase().split(" ").map((w, i) => {
    if (i > 0 && small.has(w)) return w
    const m = /^([dl]['’])(.+)$/.exec(w)
    const cap = (x: string) => x.replace(/(^|-)([a-zà-ÿ])/g, (_, a: string, b: string) => a + b.toUpperCase())
    return m ? (i > 0 ? m[1] : m[1].toUpperCase()) + cap(m[2]) : cap(w)
  }).join(" ")
}
export function canonical(p: Omit<Place, "sig" | "km">): string {
  return [p.source, p.ref, p.name, p.category, p.address, p.city, p.insee, p.lat, p.lon, p.hours, p.url, p.exp].join("|")
}
export async function hmacHex(text: string, secret: string): Promise<string> {
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"])
  const sig = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(text))
  return Array.from(new Uint8Array(sig), b => b.toString(16).padStart(2, "0")).join("")
}
export function km(lat1: number, lon1: number, lat2: number, lon2: number): number {
  const r = (d: number) => (d * Math.PI) / 180
  const a = Math.sin(r(lat2 - lat1) / 2) ** 2 + Math.cos(r(lat1)) * Math.cos(r(lat2)) * Math.sin(r(lon2 - lon1) / 2) ** 2
  return Math.round(6371 * 2 * Math.asin(Math.sqrt(a)) * 10) / 10
}
const httpsUrl = (u: unknown) => { const s = clean(u, 300); return /^https:\/\/[^\s]{3,}$/.test(s) ? s : "" }

// ---------- Conversion des réponses des fournisseurs ----------
type Base = Omit<Place, "exp" | "sig" | "km">
export function fromDataEs(r: Record<string, unknown>): Base | null {
  const cat = DATA_ES_TYPES[String(r.equip_type_name || "")]
  const c = r.equip_coordonnees as { lat?: number; lon?: number } | null
  const ref = clean(r.equip_numero, 120)
  if (!cat || !c || typeof c.lat !== "number" || typeof c.lon !== "number" || !ref) return null
  const inst = tidy(clean(r.inst_nom, 80)), eq = tidy(clean(r.equip_nom, 80))
  const name = clean(inst && eq && inst.toLowerCase() !== eq.toLowerCase() ? `${inst} · ${eq}` : inst || eq, 120)
  if (name.length < 2) return null
  return { source: "data_es", ref, name, category: cat, address: clean([tidy(clean(r.inst_adresse, 160)), clean(r.inst_cp, 10)].filter(Boolean).join(", "), 200),
    city: clean(r.new_name, 80), insee: /^[0-9AB]{5}$/.test(String(r.new_code || "")) ? String(r.new_code) : "",
    lat: c.lat.toFixed(5), lon: c.lon.toFixed(5), hours: "", url: httpsUrl(r.equip_url) }
}
export function fromPhoton(f: { properties?: Record<string, unknown>; geometry?: { coordinates?: number[] } }): Base | null {
  const p = f.properties || {}, xy = f.geometry?.coordinates || []
  const cat = OSM_TAGS[`${p.osm_key}:${p.osm_value}`]
  const id = String(p.osm_id || ""), t = String(p.osm_type || "")
  if (!cat || !/^\d{1,15}$/.test(id) || !/^[NWR]$/.test(t) || typeof xy[0] !== "number" || typeof xy[1] !== "number") return null
  const name = clean(p.name, 120)
  if (name.length < 2) return null   // un lieu sans nom n'est pas proposé
  const kind = t === "N" ? "node" : t === "W" ? "way" : "relation"
  return { source: "osm", ref: t + id, name, category: cat,
    address: clean([[p.housenumber, p.street].filter(Boolean).join(" "), p.postcode].filter(Boolean).join(", "), 200),
    city: clean(p.city || p.locality || p.district, 80), insee: "", lat: xy[1].toFixed(5), lon: xy[0].toFixed(5), hours: "",
    url: `https://www.openstreetmap.org/${kind}/${id}` }
}

async function getJson(f: Fetch, url: string, init: RequestInit = {}): Promise<unknown> {
  const ctl = new AbortController(), tm = setTimeout(() => ctl.abort(), TIMEOUT_MS)
  try { const r = await f(url, { ...init, signal: ctl.signal, cache: "no-store", redirect: "error" }); if (!r.ok) throw new Error("http " + r.status); return await r.json() }
  finally { clearTimeout(tm) }
}
export function dataEsUrl(lat: number, lon: number, q: string): string {
  const types = Object.keys(DATA_ES_TYPES).map(t => `"${t.replace(/"/g, "")}"`).join(",")
  const term = q.replace(/["\\]/g, " ").trim()
  const where = `within_distance(equip_coordonnees, geom'POINT(${lon} ${lat})', ${RADIUS_KM}km) and equip_type_name in (${types}) and equip_ouv_public_bool = "true"`
    + (term ? ` and search("${term}")` : "")
  return `${DATA_ES}?limit=40&select=equip_numero,inst_nom,equip_nom,equip_type_name,inst_adresse,inst_cp,new_name,new_code,equip_coordonnees,equip_url`
    + `&where=${encodeURIComponent(where)}&order_by=${encodeURIComponent(`distance(equip_coordonnees, geom'POINT(${lon} ${lat})')`)}`
}
export function photonUrl(lat: number, lon: number, q: string): string {
  return `${PHOTON}?q=${encodeURIComponent(q)}&lat=${lat}&lon=${lon}&limit=15&lang=fr&` + Object.keys(OSM_TAGS).map(t => "osm_tag=" + encodeURIComponent(t)).join("&")
}

// ---------- Limites et mémoire (par instance du site) ----------
const hits = new Map<string, number[]>()
const cache = new Map<string, { at: number; v: { list: Base[]; data_es: boolean; osm: boolean } }>()
export function _reset() { hits.clear(); cache.clear() }
function allow(uid: string, now: number): boolean {
  const l = (hits.get(uid) || []).filter(t => now - t < RATE_MS)
  if (l.length >= RATE_N) { hits.set(uid, l); return false }
  l.push(now); hits.set(uid, l)
  if (hits.size > 5000) for (const [k, v] of hits) if (!v.some(t => now - t < RATE_MS)) hits.delete(k)
  return true
}
export function sameOrigin(req: Request): boolean {
  const o = req.headers.get("origin"); if (!o) return false
  if (o === "capacitor://localhost" || o === "https://localhost") return true  // application iPhone / Android : mêmes origines que APP_ORIGINS (app-cors.ts)
  try { const u = new URL(req.url), h = req.headers.get("x-forwarded-host") || req.headers.get("host") || u.host; return new URL(o).host === h } catch { return false }
}
function jwtSub(token: string): string {
  try { const p = JSON.parse(Buffer.from(token.split(".")[1].replace(/-/g, "+").replace(/_/g, "/"), "base64").toString("utf8")); return typeof p.sub === "string" ? p.sub : "" } catch { return "" }
}

/** POST /api/places/search { insee, q } avec « Authorization: Bearer <jeton de session> » */
export async function searchPlaces(req: Request, env: Env, f: Fetch = fetch, now: () => number = Date.now): Promise<Response> {
  if (req.method !== "POST") return deny(405, "Méthode refusée")
  if (!sameOrigin(req)) return deny(403, "Accès refusé")
  if (!/^[0-9a-f]{32,}$/i.test(env.secret || "")) return deny(503, "Recherche d'établissements indisponible")
  const token = (req.headers.get("authorization") || "").replace(/^Bearer\s+/i, "")
  const uid = jwtSub(token)
  if (!/^[\w-]+\.[\w-]+\.[\w-]+$/.test(token) || !/^[0-9a-f-]{36}$/.test(uid)) return deny(401, "Connexion requise")
  let b: { insee?: unknown; q?: unknown }
  try { b = await req.json() } catch { return deny(400, "Demande invalide") }
  const insee = String(b.insee || ""), q = clean(b.q, 60)
  if (!/^[0-9AB]{5}$/.test(insee)) return deny(400, "Commune inconnue")
  if (!allow(uid, now())) return deny(429, "Trop de recherches : réessaie dans quelques minutes")
  // La base vérifie le jeton (refus si absent, faux ou expiré) et donne le centre de la commune
  let c: { lat: number; lon: number } | undefined
  try {
    const rows = await getJson(f, `${env.supabaseUrl}/rest/v1/geo_communes?insee=eq.${insee}&select=lat,lon`, { headers: { apikey: env.anonKey, Authorization: `Bearer ${token}` } }) as { lat: number; lon: number }[]
    c = Array.isArray(rows) ? rows[0] : undefined
  } catch { return deny(401, "Connexion requise") }
  if (!c) return deny(400, "Commune inconnue")
  const key = `${insee}|${q.toLowerCase()}`
  let v = cache.get(key)?.at && now() - (cache.get(key) as { at: number }).at < TTL_MS ? cache.get(key)!.v : undefined
  if (!v) {
    const [es, osm] = await Promise.allSettled([
      getJson(f, dataEsUrl(c.lat, c.lon, q)),
      q.length >= 2 ? getJson(f, photonUrl(c.lat, c.lon, q), { headers: { "User-Agent": "UZU (uzu-ebx8.vercel.app)" } }) : Promise.resolve({ features: [] }),
    ])
    const list: Base[] = []
    if (es.status === "fulfilled") for (const r of ((es.value as { results?: Record<string, unknown>[] }).results || [])) { const p = fromDataEs(r); if (p) list.push(p) }
    if (osm.status === "fulfilled") for (const ft of ((osm.value as { features?: [] }).features || [])) { const p = fromPhoton(ft); if (p) list.push(p) }
    v = { list, data_es: es.status === "fulfilled", osm: osm.status === "fulfilled" }
    if (v.data_es || v.osm) { cache.set(key, { at: now(), v }); if (cache.size > 500) cache.delete(cache.keys().next().value as string) }
  }
  // Doublons (même nom à moins de 150 m) écartés, plus proches d'abord, au plus 25 dans 15 km
  const exp = String(Math.floor(now() / 1000) + SIG_S)
  const seen: { n: string; lat: number; lon: number }[] = []
  const out: Place[] = []
  for (const p of v.list.map(p => ({ ...p, km: km(c!.lat, c!.lon, +p.lat, +p.lon) })).filter(p => p.km <= RADIUS_KM).sort((a, b) => a.km - b.km)) {
    const n = p.name.toLowerCase()
    if (seen.some(s => s.n === n && km(s.lat, s.lon, +p.lat, +p.lon) < 0.15)) continue
    seen.push({ n, lat: +p.lat, lon: +p.lon })
    const base = { ...p, exp }; delete (base as { km?: number }).km
    out.push({ ...base, km: p.km, sig: await hmacHex(canonical(base), env.secret) })
    if (out.length >= MAX) break
  }
  return new Response(JSON.stringify({ places: out, sources: { data_es: v.data_es, osm: v.osm },
    attribution: "Data ES — ministère des Sports (Licence Ouverte 2.0) · © contributeurs OpenStreetMap (ODbL)" }), { status: 200, headers: JSON_H })
}
