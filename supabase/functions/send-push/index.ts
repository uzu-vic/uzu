// UZU — fonction serveur « send-push » : point d'entrée (Supabase Edge Function). Logique : handler.ts.
// Déploiement : base de TEST d'abord — supabase functions deploy send-push --no-verify-jwt --project-ref ntypsrdwxrkanahhuixx
// (l'appel vient de la base, authentifié par l'en-tête x-uzu-secret, égal à uzu_meta.push_secret).
// Secrets de la fonction (jamais dans le dépôt) :
//   PUSH_SECRET                              = valeur de uzu_meta.push_secret
//   VAPID_PUBLIC_KEY, VAPID_PRIVATE_KEY      notifications web (facultatif)
//   FCM_SERVICE_ACCOUNT                      fichier JSON du compte de service Firebase (Android)
//   APNS_KEY, APNS_KEY_ID, APNS_TEAM_ID      clé .p8 d'Apple (iPhone) ; APNS_BUNDLE_ID (fr.uzu.app) ; APNS_PRODUCTION=1 pour l'App Store
import webpush from "npm:web-push@3.6.7"
import { makeHandler, type Env, type WebPush } from "./handler.ts"

const get = (k: string) => (Deno.env.get(k) ?? "").trim()
let fcm: Env["fcm"] = null
try {
  const sa = get("FCM_SERVICE_ACCOUNT")
  if (sa) { const j = JSON.parse(sa); fcm = { projectId: j.project_id, clientEmail: j.client_email, privateKey: j.private_key, tokenUri: j.token_uri } }
} catch { console.log(JSON.stringify({ a: "boot", fcm: "illisible" })) }
const apns: Env["apns"] = get("APNS_KEY") && get("APNS_KEY_ID") && get("APNS_TEAM_ID")
  ? { privateKey: get("APNS_KEY"), keyId: get("APNS_KEY_ID"), teamId: get("APNS_TEAM_ID"), bundleId: get("APNS_BUNDLE_ID") || "fr.uzu.app", production: get("APNS_PRODUCTION") === "1" }
  : null

let webPush: WebPush | null = null
if (get("VAPID_PUBLIC_KEY") && get("VAPID_PRIVATE_KEY")) {
  webpush.setVapidDetails(get("VAPID_SUBJECT") || "mailto:contact@uzu-app.fr", get("VAPID_PUBLIC_KEY"), get("VAPID_PRIVATE_KEY"))
  webPush = async (s, payload) => {
    try { const r = await webpush.sendNotification({ endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } }, payload, { TTL: 3600 }); return { status: r.statusCode } }
    catch (e) { return { status: Number((e as { statusCode?: number }).statusCode) || 500 } }
  }
}

const env: Env = {
  url: get("SUPABASE_URL"), serviceKey: get("SUPABASE_SERVICE_ROLE_KEY") || get("SUPABASE_SECRET_KEY"), secret: get("PUSH_SECRET"), fcm, apns,
}
console.log(JSON.stringify({ a: "boot", web: !!webPush, android: !!fcm, ios: !!apns, ok: !!(env.url && env.serviceKey && env.secret) }))
Deno.serve(makeHandler(env, { fetch, now: Date.now, webPush, log: o => console.log(JSON.stringify(o)) }))
