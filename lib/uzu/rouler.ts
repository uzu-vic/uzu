"use client"
// « Où rouler ? » étapes 2 et 3 — partenaires et propositions de roulage (scripts uzu-14b et uzu-14c). Tout passe par
// des fonctions serveur : visibilité, majorité, blocage, quotas, versions et revérification sont contrôlés côté serveur.
import { uzu } from "./client"
import { apiUrl } from "./native"
import type { DirDisc } from "./directory"

export type Intensity = "technique" | "modere" | "intense"
export type Place = "club" | "open_mat" | "a_convenir"
export type Visibility = "hidden" | "clubs" | "uzu"
export type Belt = "blanche" | "bleue" | "violette" | "marron" | "noire"
export type When = "now" | "30" | "60" | "120" | "240" | "custom" | "slot"

export type RoulerProfile = {
  status: "active" | "paused"; visibility: Visibility; home_insee: string; home_commune: string | null; home_tz: string
  disciplines: DirDisc[]; intensities: Intensity[]; show_belt: boolean; show_club_id: string | null; years: number | null; adult_declared_at: string
}
// Créneau : début et fin en heure universelle (ISO), fuseau du lieu de roulage
export type MyAvailability = {
  id: string; insee: string; commune: string | null; tz: string; is_travel: boolean; starts_at: string; ends_at: string; minutes: number
  disciplines: DirDisc[]; intensities: Intensity[]; places: Place[]; note: string; state: "current" | "upcoming"; compatible: number
}
export type RoulerMe = { now: string; minor: boolean; name: string; belt: Belt | null; clubs: { id: string; name: string }[]; profile: RoulerProfile | null; availabilities: MyAvailability[] }
export type Partner = {
  handle: string; name: string; belt: Belt | null; years: number | null; club: string | null; commune: string; dep: string; band: string; tz: string; is_travel: boolean
  starts_at: string; ends_at: string; common_start: string; common_end: string; common_minutes: number
  disciplines: DirDisc[]; intensities: Intensity[]; places: Place[]; note: string; pending?: boolean; pending_id?: string | null
}
export type PartnerSearch = {
  need?: "activate" | "adult" | "paused" | "visible"; commune?: { insee: string; nom: string; dep: string; tz: string }; radius?: number
  when?: When; minutes?: number; required_minutes?: number; window?: { start: string; end: string; tz: string }; now?: string; results?: Partner[]
}
export type BlockedPartner = { key: string; name: string; at: string }
export type RoulerReport = { key: string; name: string; profile_status: "active" | "paused" | "deleted"; count: number; reporters: number; reasons: Record<string, number>; last_at: string; last_details: string }

type R<T> = { ok: true; data: T } | { ok: false; msg: string }
async function rpc<T>(name: string, args: Record<string, unknown> = {}): Promise<R<T>> {
  try {
    const { data, error } = await uzu().rpc(name, args)
    if (error) return { ok: false, msg: /function .* does not exist|Could not find the function|PGRST202|schema cache/i.test(error.message) ? "Les partenaires de roulage ne sont pas encore disponibles" : error.message || "Action refusée" }
    return { ok: true, data: data as T }
  } catch (e) { return { ok: false, msg: /failed to fetch|network/i.test((e as Error).message || "") ? "Pas de réseau : réessaie avec une connexion" : (e as Error).message || "Réseau indisponible" } }
}

// Libellés validés le 2/12/2026 (valeurs techniques de l'étape 2 conservées)
export const INT_LBL: Record<Intensity, string> = { technique: "Technique / léger", modere: "Modéré", intense: "Préparation compétition" }
export const PLACE_LBL: Record<Place, string> = { club: "Dans un club", open_mat: "Open mat", a_convenir: "À convenir" }
export const VIS_LBL: Record<Visibility, string> = { hidden: "Personne", clubs: "Mes clubs", uzu: "Tout UZU" }
export const BELTS: Belt[] = ["blanche", "bleue", "violette", "marron", "noire"]
export const BELT_LBL: Record<Belt, string> = { blanche: "Blanche", bleue: "Bleue", violette: "Violette", marron: "Marron", noire: "Noire" }
export const REASONS: [string, string][] = [["inapproprie", "Comportement inapproprié"], ["harcelement", "Harcèlement"], ["faux", "Faux profil"], ["mineur", "Mineur"], ["autre", "Autre"]]
export const WHEN_LBL: Record<Exclude<When, "slot">, string> = { now: "Maintenant", "30": "Dans 30 min", "60": "Dans 1 h", "120": "Dans 2 h", "240": "Dans 4 h", custom: "Autre moment" }
export const WHEN_OFFSET: Record<string, number> = { now: 0, "30": 30, "60": 60, "120": 120, "240": 240 }
export const SLOT_MINUTES = [60, 90, 120, 180]
export const COMMON_MINUTES = [30, 60, 90, 120]

// Réponse vide ou inattendue (module absent, serveur ancien) : traitée comme « pas encore disponible », jamais comme un plantage
const meOk = (r: R<RoulerMe>): R<RoulerMe> => r.ok && (!r.data || typeof r.data !== "object" || !Array.isArray(r.data.availabilities)) ? { ok: false, msg: "Les partenaires de roulage ne sont pas encore disponibles" } : r
export const roulerMe = async () => meOk(await rpc<RoulerMe>("rouler_me"))
export const roulerActivate = async (p: Record<string, unknown>) => meOk(await rpc<RoulerMe>("rouler_activate", { p }))
export const roulerSaveProfile = async (p: Record<string, unknown>) => meOk(await rpc<RoulerMe>("rouler_save_profile", { p }))
export const roulerSetVisibility = async (v: Visibility) => meOk(await rpc<RoulerMe>("rouler_set_visibility", { p_visibility: v }))
export const roulerDeleteProfile = () => rpc<boolean>("rouler_delete_profile")
export const roulerSaveAvailability = async (p: Record<string, unknown>) => meOk(await rpc<RoulerMe>("rouler_save_availability", { p }))
export const roulerEndAvailability = async (id: string) => meOk(await rpc<RoulerMe>("rouler_end_availability", { p_id: id }))
export const roulerExtendAvailability = async (id: string) => meOk(await rpc<RoulerMe>("rouler_extend_availability", { p_id: id }))
export const roulerSearch = (p: { insee?: string | null; radius: number; when: When; minutes: number; slot?: string | null; date?: string; time?: string; disc?: DirDisc | null; intensity?: Intensity | null; belt_min?: Belt | null; belt_max?: Belt | null }) =>
  rpc<PartnerSearch>("rouler_search", { p: Object.fromEntries(Object.entries(p).filter(([, v]) => v !== null && v !== undefined && v !== "")) })
export const roulerBlock = (handle: string) => rpc<boolean>("rouler_block", { p_handle: handle })
const arr = <T,>(r: R<T[]>): R<T[]> => r.ok ? { ok: true, data: Array.isArray(r.data) ? r.data : [] } : r
export const roulerMyBlocks = async () => arr(await rpc<BlockedPartner[]>("rouler_my_blocks"))
export const roulerUnblock = (key: string) => rpc<boolean>("rouler_unblock", { p_key: key })
export const roulerReport = (handle: string, reason: string, details: string) => rpc<boolean>("rouler_report", { p_handle: handle, p_reason: reason, p_details: details.trim().slice(0, 500) })
export const roulerAdminReports = async (status: string | null) => arr(await rpc<RoulerReport[]>("rouler_admin_reports", { p_status: status }))
export const roulerAdminResolve = (key: string, decision: "keep" | "restore" | "dismiss") => rpc<boolean>("rouler_admin_resolve", { p_key: key, p_decision: decision })

// ---------------------------------------------------------------- Étape 3 : propositions de roulage
export type RollDisc = "jjb_gi" | "grappling_nogi" | "both"
export type Intention = "decouverte" | "technique" | "drilling" | "reprise" | "libre" | "competition"
export type RollState = "pending" | "confirmed" | "declined" | "withdrawn" | "expired" | "cancelled" | "done"
export type PlaceCat = "club" | "dojo" | "salle_combat" | "salle_multisport" | "gymnase" | "complexe" | "fitness"
export type RollPlace = { mode: "tbd" } | {
  mode: "uzu" | "ext"; source: "uzu" | "data_es" | "osm"; name: string; category: PlaceCat; address: string; city: string; lat: number | null; lon: number | null
  hours: string; url: string; external: boolean; slug: string | null; listed: boolean; km: number | null
}
export type RollCheck = { k: "horaire" | "securite" | "creneau" | "disponible" | "lieu"; ok: boolean }
export type RollWindow = { start: string; end: string; tz: string; disciplines: DirDisc[]; intensities: Intensity[] }
export type Roll = {
  id: string; version: number; state: RollState; reason: string | null; role: "author" | "target"; opened_by_me: boolean; closed_by_me: boolean
  other: { name: string; belt: Belt | null; years: number | null; club: string | null }
  starts_at: string; ends_at: string; tz: string; minutes: number; min_minutes: number; discipline: RollDisc; intensity: Intensity; intention: Intention
  counters: number; counters_left: number; place: RollPlace
  can: { accept: boolean; counter: boolean; decline: boolean; withdraw: boolean; amend?: boolean; cancel: boolean; share: boolean; log: boolean }; amends_left?: number
  phone: { mine: string | null; other: string | null }; logged: boolean; created_at: string; confirmed_at: string | null; closed_at: string | null
  checks?: RollCheck[] | null; window?: RollWindow | null
}
export type Rolls = { now: string; items: Roll[]; to_answer: number; upcoming: number }
// Lieu choisi : club de l'annuaire, établissement extérieur signé par le site, ou « à convenir »
export type ExtPlace = { source: "data_es" | "osm"; ref: string; name: string; category: PlaceCat; address: string; city: string; insee: string; lat: string; lon: string; hours: string; url: string; exp: string; sig: string; km: number }
export type PlacePick = { mode: "tbd" } | { mode: "uzu"; slug: string; name: string; commune: string; band: string } | ({ mode: "ext" } & ExtPlace)
export type Terms = { start: string; minutes: number; discipline: RollDisc; intensity: Intensity; intention: Intention; place: PlacePick }

export const INTENT_LBL: Record<Intention, string> = { decouverte: "Découverte", technique: "Travail technique", drilling: "Drilling", reprise: "Reprise progressive", libre: "Roulage libre", competition: "Préparation compétition" }
export const RDISC_LBL: Record<RollDisc, string> = { jjb_gi: "Gi", grappling_nogi: "No-Gi", both: "Gi et No-Gi" }
// Nomenclature affichée (validée) : une proposition retirée par son auteur s'affiche « Annulé »
export const STATE_LBL: Record<RollState, string> = { pending: "En attente", confirmed: "Confirmé", declined: "Refusé", withdrawn: "Annulé", expired: "Expiré", cancelled: "Annulé", done: "Terminé" }
export const CAT_LBL: Record<PlaceCat, string> = { club: "Club ou open mat", dojo: "Dojo / salle d'arts martiaux", salle_combat: "Salle de sports de combat", salle_multisport: "Salle de gymnastique",
  gymnase: "Gymnase / salle multisports", complexe: "Centre sportif", fitness: "Salle de fitness / musculation" }
// « lieu » : validité du lieu dans UZU (annuaire), jamais la disponibilité réelle des installations, qu'UZU ne connaît pas
export const CHECK_LBL: Record<RollCheck["k"], string> = { horaire: "L'horaire n'a pas encore commencé", securite: "Vous pouvez toujours rouler ensemble", creneau: "Les disponibilités couvrent toujours l'horaire",
  disponible: "Aucun autre roulage confirmé à ce moment", lieu: "Le lieu choisi est toujours valable dans UZU" }
export const EXPIRE_LBL: Record<string, string> = { timeout: "Personne n'a répondu avant le début.", slot: "Le créneau ne couvre plus cet horaire.", busy: "L'un de vous a déjà un roulage confirmé sur ce moment.",
  safety: "La mise en relation n'est plus possible.", place: "Le lieu n'est plus disponible.", profile: "Le profil de roulage a été désactivé.", account: "Le compte a été supprimé." }
export const ROLL_MINUTES = [30, 45, 60, 75, 90, 105, 120]
export const PLACE_WARNING = "Assurez-vous que l'établissement autorise cette pratique, dispose d'un espace adapté et que vous bénéficiez des droits d'accès nécessaires. UZU facilite la mise en relation entre pratiquants, mais ne réserve pas les installations sportives."

const placeArg = (p: PlacePick) => p.mode === "tbd" ? { mode: "tbd" } : p.mode === "uzu" ? { mode: "uzu", slug: p.slug }
  : { mode: "ext", source: p.source, ref: p.ref, name: p.name, category: p.category, address: p.address, city: p.city, insee: p.insee, lat: p.lat, lon: p.lon, hours: p.hours, url: p.url, exp: p.exp, sig: p.sig }
const termsArg = (t: Terms, minMinutes: number) => ({ start: t.start, minutes: t.minutes, min_minutes: minMinutes, discipline: t.discipline, intensity: t.intensity, intention: t.intention, place: placeArg(t.place), place_ack: true })
export const newKey = () => { const a = new Uint8Array(12); crypto.getRandomValues(a); return Array.from(a, b => b.toString(16).padStart(2, "0")).join("") }
type RollOk = { ok: boolean; roll: Roll; reason?: string; checks?: RollCheck[] }
export const roulerPropose = (handle: string, t: Terms, minMinutes: number, key: string) => rpc<RollOk>("rouler_propose", { p_handle: handle, p: { ...termsArg(t, minMinutes), client_key: key } })
export const roulerAmend = (id: string, version: number, t: Terms, key: string) => rpc<RollOk>("rouler_amend", { p_id: id, p: { ...termsArg(t, 30), version, client_key: key } })
export const roulerCounter = (id: string, version: number, t: Terms, key: string) => rpc<RollOk>("rouler_counter", { p_id: id, p: { ...termsArg(t, 30), version, client_key: key } })
export const roulerAccept = (id: string, version: number) => rpc<RollOk>("rouler_accept", { p_id: id, p_version: version, p_place_ack: true })
export const roulerDecline = (id: string, version: number) => rpc<RollOk>("rouler_decline", { p_id: id, p_version: version })
export const roulerWithdraw = (id: string, version: number) => rpc<RollOk>("rouler_withdraw", { p_id: id, p_version: version })
export const roulerCancel = (id: string) => rpc<RollOk>("rouler_cancel", { p_id: id })
export const roulerRolls = async (): Promise<R<Rolls>> => { const r = await rpc<Rolls>("rouler_rolls"); return r.ok && (!r.data || !Array.isArray(r.data.items)) ? { ok: false, msg: "Les propositions de roulage ne sont pas encore disponibles" } : r }
export const roulerRoll = (id: string) => rpc<Roll>("rouler_roll", { p_id: id })
export const roulerShareContact = (id: string, phone: string) => rpc<RollOk>("rouler_share_contact", { p_id: id, p_phone: phone })
export const roulerUnshareContact = (id: string) => rpc<RollOk>("rouler_unshare_contact", { p_id: id })
export const roulerMarkLogged = (id: string) => rpc<{ date: string; minutes: number; type: string; note: string }>("rouler_mark_logged", { p_id: id })
export const roulerNotifGet = () => rpc<{ available: boolean; on: boolean }>("rouler_notif_get")
export const roulerNotifSet = (on: boolean) => rpc<{ available: boolean; on: boolean }>("rouler_notif_set", { p_on: on })

/** Établissements sportifs hors annuaire UZU (Data ES + OpenStreetMap), par le site : résultats signés. */
export async function searchExtPlaces(insee: string, q: string): Promise<R<{ places: ExtPlace[]; sources: { data_es: boolean; osm: boolean }; attribution: string }>> {
  try {
    const { data } = await uzu().auth.getSession()
    const token = data.session?.access_token
    if (!token) return { ok: false, msg: "Connexion requise" }
    const r = await fetch(apiUrl("/api/places/search"), { method: "POST", headers: { "Content-Type": "application/json", Authorization: `Bearer ${token}` }, body: JSON.stringify({ insee, q: q.trim().slice(0, 60) }), cache: "no-store" })
    const j = await r.json().catch(() => ({}))
    if (!r.ok) return { ok: false, msg: (j as { error?: string }).error || "Recherche d'établissements indisponible" }
    return { ok: true, data: { places: Array.isArray(j.places) ? j.places : [], sources: j.sources || { data_es: false, osm: false }, attribution: String(j.attribution || "") } }
  } catch { return { ok: false, msg: "Pas de réseau : réessaie avec une connexion" } }
}
/** Débuts possibles : toutes les 5 minutes (heure du lieu) dans le temps commun, plus son début réel s'il est à venir (ex. 18:07).
 *  Jamais au-delà du temps commun : la dernière heure laisse toujours la durée minimale. */
export function startOptions(winStart: string, winEnd: string, tz: string, minMinutes = 30): string[] {
  const a = Date.parse(winStart), b = Date.parse(winEnd), now = serverNow().getTime(), out: number[] = []
  if (a > now + 60000 && b - a >= minMinutes * 60000) out.push(a)
  // Premier multiple de 5 minutes (heure locale) après le début ; les fuseaux de France ont des décalages entiers en heures
  const m = Number(fmtTime(new Date(a), tz).split(":")[1]), first = a - (m % 5) * 60000 - (a % 60000) + (m % 5 || a % 60000 ? 5 * 60000 : 0)
  for (let t = first; t + minMinutes * 60000 <= b; t += 5 * 60000) if (t > now + 60000 && !out.includes(t)) out.push(t)
  return out.sort((x, y) => x - y).map(t => new Date(t).toISOString())
}
export const telHref = (p: string) => "tel:" + p.replace(/[^+0-9]/g, "")
/** « +33612345678 » → « 06 12 34 56 78 » ; autres pays : « +44 7… » groupé par deux */
export const fmtPhone = (p: string) => /^\+33[1-9]\d{8}$/.test(p) ? ("0" + p.slice(3)).replace(/(\d{2})(?=\d)/g, "$1 ") : p.replace(/^(\+\d{2})(\d+)$/, (_, a: string, b: string) => `${a} ${b.replace(/(\d{2})(?=\d)/g, "$1 ")}`)
export const routeHref = (pl: RollPlace) => pl.mode === "tbd" ? "" : pl.lat != null && pl.lon != null
  ? `https://www.google.com/maps/dir/?api=1&destination=${pl.lat},${pl.lon}` : `https://www.google.com/maps/dir/?api=1&destination=${encodeURIComponent([pl.name, pl.address, pl.city].filter(Boolean).join(", "))}`
// Carte externe, ouverte seulement sur demande : seule la position du LIEU est transmise, jamais celle d'un pratiquant
export const mapHref = (pl: RollPlace) => pl.mode === "tbd" ? "" : pl.lat != null && pl.lon != null
  ? `https://www.openstreetmap.org/?mlat=${pl.lat}&mlon=${pl.lon}#map=17/${pl.lat}/${pl.lon}` : `https://www.openstreetmap.org/search?query=${encodeURIComponent([pl.name, pl.address, pl.city].filter(Boolean).join(", "))}`

// ---------------------------------------------------------------- Heures
// Toutes les heures s'affichent à l'heure du lieu de roulage (fuseau renvoyé par le serveur).
// L'écart entre l'horloge du téléphone et celle du serveur est corrigé pour les aperçus des raccourcis.
const PARIS = "Europe/Paris"
const TZ_NAME: Record<string, string> = { "America/Guadeloupe": "Guadeloupe", "America/Martinique": "Martinique", "America/Cayenne": "Guyane", "Indian/Reunion": "La Réunion", "Indian/Mayotte": "Mayotte", "America/Miquelon": "Saint-Pierre-et-Miquelon" }
export const tzOfDep = (dep: string | null | undefined) => ({ "971": "America/Guadeloupe", "972": "America/Martinique", "973": "America/Cayenne", "974": "Indian/Reunion", "975": "America/Miquelon", "976": "Indian/Mayotte" } as Record<string, string>)[dep || ""] || PARIS
export const tzName = (tz: string) => TZ_NAME[tz] || null
let skew = 0
export const syncClock = (serverIso: string | null | undefined) => { const t = serverIso ? Date.parse(serverIso) : NaN; if (!isNaN(t)) skew = t - Date.now() }
export const serverNow = () => new Date(Date.now() + skew)
const part = (d: Date, tz: string, o: Intl.DateTimeFormatOptions) => new Intl.DateTimeFormat("fr-FR", { ...o, timeZone: tz }).format(d)
export const fmtTime = (iso: string | Date, tz: string) => part(typeof iso === "string" ? new Date(iso) : iso, tz, { hour: "2-digit", minute: "2-digit" })
export const localDate = (d: Date, tz: string) => { const f = new Intl.DateTimeFormat("en-CA", { timeZone: tz, year: "numeric", month: "2-digit", day: "2-digit" }).format(d); return f }
export const dayLabel = (iso: string | Date, tz: string) => {
  const d = typeof iso === "string" ? new Date(iso) : iso, n = serverNow()
  const ld = localDate(d, tz), today = localDate(n, tz), tomorrow = localDate(new Date(n.getTime() + 864e5), tz)
  if (ld === today) return "Aujourd'hui"
  if (ld === tomorrow) return "Demain"
  return part(d, tz, { weekday: "short", day: "numeric", month: "short" })
}
export const fmtMinutes = (m: number) => m < 60 ? `${m} min` : `${Math.floor(m / 60)} h${m % 60 ? " " + String(m % 60).padStart(2, "0") : ""}`
export const rangeLine = (a: string, b: string, tz: string) => `${dayLabel(a, tz)} ${fmtTime(a, tz)} → ${fmtTime(b, tz)}`
// Équivalent à Paris, seulement si le lieu n'est pas à l'heure de Paris
export const parisNote = (a: string, b: string, tz: string) => tz === PARIS || fmtTime(a, tz) === fmtTime(a, PARIS) ? "" : `soit ${fmtTime(a, PARIS)} → ${fmtTime(b, PARIS)} à Paris`
export const inMinutes = (iso: string) => Math.round((Date.parse(iso) - serverNow().getTime()) / 60000)
export const untilLine = (iso: string) => { const m = inMinutes(iso); return m <= 0 ? "maintenant" : m < 60 ? `${m} min` : fmtMinutes(Math.round(m / 5) * 5) }
// Aperçu d'un raccourci : heure de début si l'on publie maintenant (minute entière, comme le serveur)
export const shortcutStart = (offset: number) => { const n = serverNow(); n.setSeconds(0, 0); return new Date(n.getTime() + offset * 60000) }
export const quarterTimes = () => Array.from({ length: 96 }, (_, i) => `${String(Math.floor(i / 4)).padStart(2, "0")}:${String((i % 4) * 15).padStart(2, "0")}`)
export const addDaysIso = (iso: string, n: number) => { const [y, m, d] = iso.split("-").map(Number); const t = new Date(Date.UTC(y, m - 1, d + n)); return t.toISOString().slice(0, 10) }
// Prochain quart d'heure (+1 h) à l'heure du lieu, pour pré-remplir « Autre moment »
export const nextQuarter = (tz: string) => {
  const d = new Date(serverNow().getTime() + 60 * 60000)
  const hm = fmtTime(d, tz).split(":").map(Number); let q = Math.ceil(hm[1] / 15) * 15, h = hm[0], date = localDate(d, tz)
  if (q === 60) { q = 0; h += 1 } if (h === 24) { h = 0; date = addDaysIso(date, 1) }
  return { date, time: `${String(h).padStart(2, "0")}:${String(q).padStart(2, "0")}` }
}
