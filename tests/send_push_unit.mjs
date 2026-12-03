// UZU — fonction « send-push » : tests sans réseau (node tests/send_push_unit.mjs)
// Clés de test générées à chaque exécution ; signatures JWT vérifiées avec les clés publiques correspondantes.
import { makeHandler, signJwt, safeEqual, fcmMessage, apnsPayload, fcmGone, apnsGone, _reset } from "../supabase/functions/send-push/handler.ts"
import { generateKeyPairSync, createVerify, createPublicKey, verify as nodeVerify } from "node:crypto"

const R = []; const ok = (l, c, g = "") => { R.push(!!c); console.log((c ? "✔ " : "✖ ") + l + (c ? "" : " → " + JSON.stringify(g).slice(0, 300))) }
const rsa = generateKeyPairSync("rsa", { modulusLength: 2048, privateKeyEncoding: { type: "pkcs8", format: "pem" }, publicKeyEncoding: { type: "spki", format: "pem" } })
const ec = generateKeyPairSync("ec", { namedCurve: "P-256", privateKeyEncoding: { type: "pkcs8", format: "pem" }, publicKeyEncoding: { type: "spki", format: "pem" } })
const SECRET = "s".repeat(64), URL0 = "https://base.example"
const N = { id: 42, user_id: "11111111-2222-3333-4444-555555555555", kind: "roulage", title: "Nouvelle proposition de roulage", body: "sam. 6 déc. à 10:00", url: "roulage:aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee" }
const DEV = [{ token: "and-" + "A".repeat(150), platform: "android" }, { token: "f".repeat(64), platform: "ios" }]
const env = (o = {}) => ({ url: URL0, serviceKey: "service-key", secret: SECRET,
  fcm: { projectId: "uzu-test", clientEmail: "push@uzu-test.iam.gserviceaccount.com", privateKey: rsa.privateKey }, apns: { keyId: "ABC123DEFG", teamId: "TEAM123456", bundleId: "fr.uzu.app", privateKey: ec.privateKey, production: false }, ...o })
const b64d = s => Buffer.from(s.replace(/-/g, "+").replace(/_/g, "/"), "base64")

// Réseau simulé : base Supabase, Google OAuth, FCM, APNs
function net(o = {}) {
  const calls = []
  const f = async (url, init = {}) => {
    const u = String(url); calls.push({ url: u, init })
    const json = (s, b) => new Response(JSON.stringify(b), { status: s, headers: { "content-type": "application/json" } })
    if (u.startsWith(URL0 + "/rest/v1/notifications")) return json(200, o.notif === null ? [] : [o.notif || N])
    if (u.startsWith(URL0 + "/rest/v1/push_devices") && (init.method || "GET") === "GET") return json(200, o.devices || DEV)
    if (u.startsWith(URL0 + "/rest/v1/push_subscriptions") && (init.method || "GET") === "GET") return json(200, o.subs || [])
    if (u.startsWith(URL0 + "/rest/v1/")) return new Response(null, { status: 204 })
    if (u === "https://oauth2.googleapis.com/token") return json(200, { access_token: "ya29.test", expires_in: 3600 })
    if (u.startsWith("https://fcm.googleapis.com/")) return o.fcmStatus ? new Response(o.fcmBody || "", { status: o.fcmStatus }) : json(200, { name: "projects/uzu-test/messages/1" })
    if (u.startsWith("https://api.sandbox.push.apple.com/") || u.startsWith("https://api.push.apple.com/")) return o.apnsStatus ? new Response(o.apnsBody || "", { status: o.apnsStatus }) : new Response(null, { status: 200 })
    return new Response("inconnu", { status: 599 })
  }
  return { f, calls }
}
const req = (body, h = {}) => new Request("https://fn.example/send-push", { method: "POST", headers: { "content-type": "application/json", "x-uzu-secret": SECRET, ...h }, body: JSON.stringify(body) })
const run = async (o = {}, r = req({ id: 42 }), e = env()) => { _reset(); const n = net(o), logs = []; const res = await makeHandler(e, { fetch: n.f, now: () => 1_765_000_000_000, log: x => logs.push(x), webPush: o.webPush || null })(r); return { res, j: await res.json().catch(() => ({})), calls: n.calls, logs } }

// ---------- accès ----------
ok("comparaison de secret : égal", safeEqual("abc", "abc") && !safeEqual("abc", "abd") && !safeEqual("", "") && !safeEqual("abc", "abcd"))
ok("sans secret : refusé (401)", (await run({}, req({ id: 42 }, { "x-uzu-secret": "" }))).res.status === 401)
ok("mauvais secret : refusé (401)", (await run({}, req({ id: 42 }, { "x-uzu-secret": "x".repeat(64) }))).res.status === 401)
ok("méthode GET refusée", (await run({}, new Request("https://fn.example/send-push"))).res.status === 405)
ok("identifiant invalide refusé", (await run({}, req({ id: "42; drop table" }))).res.status === 400)
ok("notification inconnue : 404, rien d'envoyé", await (async () => { const r = await run({ notif: null }); return r.res.status === 404 && !r.calls.some(c => /fcm|apple/.test(c.url)) })())

// ---------- signatures ----------
{
  const t = await signJwt({}, { iss: "a@b", aud: "x", iat: 1, exp: 2 }, rsa.privateKey, "RS256"), [h, c, s] = t.split(".")
  const v = createVerify("RSA-SHA256"); v.update(`${h}.${c}`)
  ok("JWT RS256 (Google) : signature valide", v.verify(rsa.publicKey, b64d(s)) && JSON.parse(b64d(h)).alg === "RS256")
}
{
  const t = await signJwt({ kid: "ABC123DEFG" }, { iss: "TEAM123456", iat: 1 }, ec.privateKey, "ES256"), [h, c, s] = t.split(".")
  const valid = nodeVerify("sha256", Buffer.from(`${h}.${c}`), { key: createPublicKey(ec.publicKey), dsaEncoding: "ieee-p1363" }, b64d(s))
  ok("JWT ES256 (Apple) : signature valide au format JOSE, kid présent", valid && b64d(s).length === 64 && JSON.parse(b64d(h)).kid === "ABC123DEFG")
}
ok("clé PEM avec « \\n » échappés (variable d'environnement) acceptée", (await signJwt({}, { a: 1 }, ec.privateKey.replace(/\n/g, "\\n"), "ES256")).split(".").length === 3)

// ---------- envoi ----------
{
  const r = await run()
  const fcm = r.calls.find(c => c.url.includes("fcm.googleapis.com")), apns = r.calls.find(c => c.url.includes("push.apple.com"))
  const fb = JSON.parse(fcm.init.body), ab = JSON.parse(apns.init.body)
  ok("Android et iPhone envoyés (200)", r.res.status === 200 && r.j.android === 1 && r.j.ios === 1 && r.j.failed === 0, r.j)
  ok("FCM : projet, jeton d'accès Google, priorité haute", fcm.url.endsWith("/projects/uzu-test/messages:send") && fcm.init.headers.Authorization === "Bearer ya29.test" && fb.message.android.priority === "high")
  ok("FCM : vue à ouvrir transmise (data.url)", fb.message.data.url === N.url && fb.message.notification.title === N.title)
  ok("APNs : bac à sable en test, sujet = identifiant de l'application", apns.url.startsWith("https://api.sandbox.push.apple.com/3/device/") && apns.init.headers["apns-topic"] === "fr.uzu.app" && apns.init.headers["apns-push-type"] === "alert")
  ok("APNs : vue à ouvrir transmise (url) et son", ab.url === N.url && ab.aps.sound === "default" && ab.aps.alert.body === N.body)
  ok("journal : compteurs seulement (ni jeton, ni texte, ni personne)", r.logs.length === 1 && !JSON.stringify(r.logs).match(/AAAA|ffff|proposition|11111111/))
  ok("réponse : compteurs seulement", !JSON.stringify(r.j).match(/AAAA|ffff|proposition|11111111/))
}
{
  const r = await run({}, req({ id: 42 }), env({ apns: { ...env().apns, production: true } }))
  ok("APNs : serveur de production quand APNS_PRODUCTION=1", r.calls.some(c => c.url.startsWith("https://api.push.apple.com/3/device/")))
}
{
  const r = await run({ devices: [DEV[0], { ...DEV[0], token: "and-" + "B".repeat(150) }] })
  ok("jeton Google demandé une seule fois pour plusieurs téléphones", r.calls.filter(c => c.url.includes("oauth2")).length === 1 && r.j.android === 2)
}
{
  const r = await run({ fcmStatus: 404, fcmBody: '{"error":{"status":"NOT_FOUND","details":[{"errorCode":"UNREGISTERED"}]}}' })
  const del = r.calls.find(c => c.init.method === "DELETE")
  ok("Android désinstallé (UNREGISTERED) : jeton retiré de la base", r.j.removed === 1 && del && del.url.includes("push_devices?token=eq."))
}
{
  const r = await run({ apnsStatus: 410, apnsBody: '{"reason":"Unregistered"}' })
  ok("iPhone désinstallé (410) : jeton retiré de la base", r.j.removed === 1 && r.calls.some(c => c.init.method === "DELETE" && c.url.includes("push_devices")))
}
{
  const r = await run({ apnsStatus: 500, apnsBody: "boom", fcmStatus: 503 })
  ok("panne passagère : jeton conservé, échec compté", r.j.removed === 0 && r.j.failed === 2 && !r.calls.some(c => c.init.method === "DELETE"))
}
{
  const r = await run({}, req({ id: 42 }), env({ fcm: null, apns: null }))
  ok("sans configuration Firebase ni APNs : rien n'est appelé, échecs comptés", r.j.failed === 2 && !r.calls.some(c => /fcm|apple|oauth/.test(c.url)))
}
{
  const sent = []
  const r = await run({ subs: [{ endpoint: "https://push.example/a", p256dh: "p", auth: "a" }, { endpoint: "https://push.example/b", p256dh: "p", auth: "a" }], devices: [],
    webPush: async (s, p) => { sent.push(JSON.parse(p)); return { status: s.endpoint.endsWith("b") ? 410 : 201 } } })
  ok("notifications web : envoyée, abonnement expiré retiré", r.j.web === 1 && r.j.removed === 1 && sent[0].url === N.url && r.calls.some(c => c.init.method === "DELETE" && c.url.includes("push_subscriptions?endpoint=eq.")))
}
ok("FCM : 400 sans rapport avec le jeton ne retire rien", !fcmGone(400, '{"error":{"status":"INVALID_ARGUMENT","message":"Invalid JSON payload"}}') && fcmGone(400, "INVALID_ARGUMENT The registration token is not a valid FCM registration token"))
ok("APNs : BadDeviceToken retire, TooManyRequests non", apnsGone(400, '{"reason":"BadDeviceToken"}') && !apnsGone(429, '{"reason":"TooManyRequests"}'))
ok("messages construits sans champ vide dangereux", fcmMessage({ ...N, body: null, url: null }, "t").message.notification.body === "" && apnsPayload({ ...N, title: "" }).aps.alert.title === "UZU")

console.log(`\n${R.filter(Boolean).length}/${R.length} contrôles réussis`); process.exit(R.every(Boolean) ? 0 : 1)
