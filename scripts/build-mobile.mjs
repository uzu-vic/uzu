// Construit la version embarquée de l'application iPhone / Android (dossier mobile/www), puis synchronise Capacitor.
// Usage : node scripts/build-mobile.mjs [--no-sync]
// Les routes serveur (app/api) restent sur le site : elles sont mises de côté pendant l'export, puis remises en place.
// Attention : Next réutilise aussi le dossier .next pendant l'export ; ne pas lancer en même temps qu'un « next start ».
// Variables publiques (jamais de secret) : NEXT_PUBLIC_SUPABASE_URL, NEXT_PUBLIC_SUPABASE_ANON_KEY, NEXT_PUBLIC_SITE_URL.
import { execSync } from "node:child_process"
import { cpSync, existsSync, renameSync, rmSync, mkdirSync, writeFileSync } from "node:fs"

const API = "app/api", ASIDE = ".mobile-api-aside", OUT = ".next-mobile", WWW = "mobile/www"  // OUT : distDir de next.config.mjs en mode mobile
const need = ["NEXT_PUBLIC_SUPABASE_URL", "NEXT_PUBLIC_SUPABASE_ANON_KEY", "NEXT_PUBLIC_SITE_URL"]
const miss = need.filter(k => !process.env[k])
if (miss.length) { console.error("Variables manquantes : " + miss.join(", ")); process.exit(1) }
if (!/^https:\/\//.test(process.env.NEXT_PUBLIC_SITE_URL)) { console.error("NEXT_PUBLIC_SITE_URL doit commencer par https://"); process.exit(1) }

if (existsSync(ASIDE)) { console.error(`${ASIDE} existe déjà : remets-le dans ${API} avant de relancer`); process.exit(1) }
renameSync(API, ASIDE)
let ok = false
try {
  rmSync(OUT, { recursive: true, force: true })
  execSync("npx next build", { stdio: "inherit", env: { ...process.env, UZU_MOBILE: "1" } })
  ok = true
} finally {
  renameSync(ASIDE, API)
}
if (!ok) process.exit(1)
rmSync(WWW, { recursive: true, force: true }); mkdirSync(WWW, { recursive: true })
cpSync(OUT, WWW, { recursive: true })
// Pas de service worker dans l'application : les notifications passent par APNs / FCM
rmSync(`${WWW}/sw.js`, { force: true }); rmSync(`${WWW}/legacy`, { recursive: true, force: true })
writeFileSync(`${WWW}/version.json`, JSON.stringify({ built: new Date().toISOString(), site: process.env.NEXT_PUBLIC_SITE_URL }))
console.log(`Version embarquée prête : ${WWW}`)
if (!process.argv.includes("--no-sync")) execSync("npx cap sync", { stdio: "inherit" })
