// UZU — envoi des notifications sur les téléphones (fonction serveur « send-push »).
// Appelée par le déclencheur uzu_push_dispatch (table notifications) avec { id } et l'en-tête x-uzu-secret.
// Envoie la notification à chaque téléphone de la personne :
//   • navigateur / application web installée : notification web (VAPID), si le module web est fourni ;
//   • application Android : Firebase Cloud Messaging (API HTTP v1, compte de service) ;
//   • application iPhone : APNs (clé .p8, jeton JWT ES256).
// Un jeton refusé définitivement (téléphone désinstallé, jeton expiré) est retiré de la base.
// Journal : uniquement des compteurs ; jamais de jeton, de titre, de texte ni d'identifiant de personne.
// Module sans dépendance à Deno : testé par tests/send_push_unit.mjs (fetch et horloge injectés).

export type Env = {
  url: string; serviceKey: string; secret: string
  fcm?: { projectId: string; clientEmail: string; privateKey: string; tokenUri?: string } | null
  apns?: { keyId: string; teamId: string; bundleId: string; privateKey: string; production: boolean } | null
}
export type WebPush = (sub: { endpoint: string; p256dh: string; auth: string }, payload: string) => Promise<{ status: number }>
type Fetch = typeof fetch
export type Deps = { fetch: Fetch; now: () => number; webPush?: WebPush | null; log?: (o: Record<string, unknown>) => void }
type Notif = { id: number | string; user_id: string; kind: string; title: string; body: string | null; url: string | null }
type Device = { token: string; platform: "ios" | "android" }

const J = { "Content-Type": "application/json" }
const res = (status: number, o: Record<string, unknown>) => new Response(JSON.stringify(o), { status, headers: J })

// ---------- outils ----------
export function safeEqual(a: string, b: string): boolean {
  if (typeof a !== "string" || typeof b !== "string" || a.length !== b.length || !a.length) return false
  let d = 0; for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i)
  return d === 0
}
const b64url = (buf: ArrayBuffer | Uint8Array) => {
  const u = buf instanceof Uint8Array ? buf : new Uint8Array(buf); let s = ""
  for (let i = 0; i < u.length; i++) s += String.fromCharCode(u[i])
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "")
}
const b64urlJson = (o: unknown) => b64url(new TextEncoder().encode(JSON.stringify(o)))
function pemToDer(pem: string): ArrayBuffer {
  const b = atob(pem.replace(/\\n/g, "\n").replace(/-----[^-]+-----/g, "").replace(/\s+/g, ""))
  const u = new Uint8Array(b.length); for (let i = 0; i < b.length; i++) u[i] = b.charCodeAt(i)
  return u.buffer
}
/** JWT signé : RS256 (Google) ou ES256 (Apple). WebCrypto donne directement la signature ECDSA au format JOSE (r‖s). */
export async function signJwt(header: Record<string, unknown>, claims: Record<string, unknown>, pem: string, alg: "RS256" | "ES256"): Promise<string> {
  const key = await crypto.subtle.importKey("pkcs8", pemToDer(pem),
    alg === "RS256" ? { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" } : { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"])
  const input = `${b64urlJson({ ...header, alg, typ: "JWT" })}.${b64urlJson(claims)}`
  const sig = await crypto.subtle.sign(alg === "RS256" ? { name: "RSASSA-PKCS1-v1_5" } : { name: "ECDSA", hash: "SHA-256" }, key, new TextEncoder().encode(input))
  return `${input}.${b64url(sig)}`
}

// ---------- jetons d'accès (gardés en mémoire 50 minutes) ----------
let fcmCache: { token: string; until: number } | null = null
let apnsCache: { jwt: string; until: number } | null = null
export function _reset() { fcmCache = null; apnsCache = null }

async function fcmAccess(env: NonNullable<Env["fcm"]>, d: Deps): Promise<string> {
  const now = d.now()
  if (fcmCache && fcmCache.until > now) return fcmCache.token
  const iat = Math.floor(now / 1000), aud = env.tokenUri || "https://oauth2.googleapis.com/token"
  const assertion = await signJwt({}, { iss: env.clientEmail, scope: "https://www.googleapis.com/auth/firebase.messaging", aud, iat, exp: iat + 3600 }, env.privateKey, "RS256")
  const r = await d.fetch(aud, { method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion }).toString() })
  if (!r.ok) throw new Error("fcm-auth " + r.status)
  const j = await r.json() as { access_token?: string }
  if (!j.access_token) throw new Error("fcm-auth vide")
  fcmCache = { token: j.access_token, until: now + 50 * 60_000 }
  return j.access_token
}
async function apnsJwt(env: NonNullable<Env["apns"]>, d: Deps): Promise<string> {
  const now = d.now()
  if (apnsCache && apnsCache.until > now) return apnsCache.jwt
  const jwt = await signJwt({ kid: env.keyId }, { iss: env.teamId, iat: Math.floor(now / 1000) }, env.privateKey, "ES256")
  apnsCache = { jwt, until: now + 50 * 60_000 }
  return jwt
}

// ---------- messages ----------
export function fcmMessage(n: Notif, token: string) {
  return { message: { token, notification: { title: n.title || "UZU", body: n.body || "" },
    data: { url: n.url || "", id: String(n.id), kind: n.kind || "" },
    android: { priority: "high", notification: { tag: n.url || undefined, color: "#941B2B" } } } }
}
export function apnsPayload(n: Notif) {
  return { aps: { alert: { title: n.title || "UZU", body: n.body || "" }, sound: "default", "thread-id": n.kind || "uzu" }, url: n.url || "", id: String(n.id) }
}
/** Réponse qui signifie « ce jeton ne servira plus jamais » : on le retire de la base. */
export function fcmGone(status: number, body: string): boolean { return status === 404 || /UNREGISTERED|registration-token-not-registered/.test(body) || (status === 400 && /INVALID_ARGUMENT/.test(body) && /token/i.test(body)) }
export function apnsGone(status: number, body: string): boolean { return status === 410 || (status === 400 && /BadDeviceToken|DeviceTokenNotForTopic/.test(body)) }

// ---------- point d'entrée ----------
export function makeHandler(env: Env, d: Deps) {
  const log = d.log || (() => {})
  const rest = (path: string, init: RequestInit = {}) => d.fetch(`${env.url}/rest/v1/${path}`, { ...init, headers: { apikey: env.serviceKey, Authorization: `Bearer ${env.serviceKey}`, ...J, ...(init.headers || {}) } })
  return async (req: Request): Promise<Response> => {
    if (req.method !== "POST") return res(405, { error: "method" })
    if (!env.secret || !safeEqual(req.headers.get("x-uzu-secret") || "", env.secret)) return res(401, { error: "secret" })
    let id = ""
    try { const b = await req.json() as { id?: unknown }; id = String(b.id ?? "") } catch { return res(400, { error: "body" }) }
    if (!/^[0-9a-f-]{1,40}$/i.test(id)) return res(400, { error: "id" })
    const nr = await rest(`notifications?id=eq.${encodeURIComponent(id)}&select=id,user_id,kind,title,body,url`)
    const n = ((await nr.json().catch(() => [])) as Notif[])[0]
    if (!n) return res(404, { error: "notification" })
    const uid = encodeURIComponent(n.user_id)
    const [subs, devs] = await Promise.all([
      d.webPush ? rest(`push_subscriptions?user_id=eq.${uid}&select=endpoint,p256dh,auth`).then(r => r.json()).catch(() => []) : Promise.resolve([]),
      rest(`push_devices?user_id=eq.${uid}&select=token,platform`).then(r => r.json()).catch(() => []),
    ]) as [{ endpoint: string; p256dh: string; auth: string }[], Device[]]
    const out = { web: 0, android: 0, ios: 0, failed: 0, removed: 0 }
    const drop = async (table: "push_devices" | "push_subscriptions", col: string, val: string) => {
      try { await rest(`${table}?${col}=eq.${encodeURIComponent(val)}`, { method: "DELETE" }); out.removed++ } catch { /* rien */ }
    }
    // Notifications web
    for (const s of Array.isArray(subs) ? subs : []) {
      try {
        const r = await d.webPush!(s, JSON.stringify({ title: n.title || "UZU", body: n.body || "", url: n.url || "", id: n.id, tag: n.url || undefined }))
        if (r.status === 404 || r.status === 410) await drop("push_subscriptions", "endpoint", s.endpoint)
        else if (r.status >= 200 && r.status < 300) out.web++; else out.failed++
      } catch { out.failed++ }
    }
    // Téléphones natifs
    for (const dv of Array.isArray(devs) ? devs : []) {
      try {
        if (dv.platform === "android") {
          if (!env.fcm) { out.failed++; continue }
          const tok = await fcmAccess(env.fcm, d)
          const r = await d.fetch(`https://fcm.googleapis.com/v1/projects/${encodeURIComponent(env.fcm.projectId)}/messages:send`, {
            method: "POST", headers: { ...J, Authorization: `Bearer ${tok}` }, body: JSON.stringify(fcmMessage(n, dv.token)) })
          const body = r.ok ? "" : await r.text().catch(() => "")
          if (r.ok) out.android++; else if (fcmGone(r.status, body)) await drop("push_devices", "token", dv.token); else out.failed++
        } else if (dv.platform === "ios") {
          if (!env.apns) { out.failed++; continue }
          const jwt = await apnsJwt(env.apns, d)
          const host = env.apns.production ? "https://api.push.apple.com" : "https://api.sandbox.push.apple.com"
          const r = await d.fetch(`${host}/3/device/${encodeURIComponent(dv.token)}`, {
            method: "POST", headers: { ...J, authorization: `bearer ${jwt}`, "apns-topic": env.apns.bundleId, "apns-push-type": "alert", "apns-priority": "10" },
            body: JSON.stringify(apnsPayload(n)) })
          const body = r.ok ? "" : await r.text().catch(() => "")
          if (r.ok) out.ios++; else if (apnsGone(r.status, body)) await drop("push_devices", "token", dv.token); else out.failed++
        }
      } catch { out.failed++ }
    }
    log({ a: "send", ...out })
    return res(200, { ok: true, ...out })
  }
}
