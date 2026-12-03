"use client"
// Application iPhone / Android (coquille Capacitor) : détection et fonctions natives.
// Dans un navigateur, rien ne change : chaque fonction retombe sur le comportement web.
// Les modules natifs sont chargés à la demande (import dynamique) : le site web ne les télécharge jamais.
import { Capacitor } from "@capacitor/core"

/** Adresse publique du site (liens d'invitation, partage, appels aux routes /api depuis l'application). */
export const SITE_URL = (process.env.NEXT_PUBLIC_SITE_URL || "https://uzu-gvf.vercel.app").replace(/\/$/, "")

/** Notifications natives configurées pour cette construction (Firebase pour Android, clé APNs pour iPhone). */
export const NATIVE_PUSH = process.env.NEXT_PUBLIC_NATIVE_PUSH === "1"
export const isNative = (): boolean => { try { return Capacitor.isNativePlatform() } catch { return false } }
export const platform = (): "ios" | "android" | "web" => { try { return Capacitor.getPlatform() as "ios" | "android" | "web" } catch { return "web" } }

/** Lien public vers le site (dans l'application, l'origine locale capacitor://localhost n'a pas de sens pour les autres). */
export const siteUrl = (path = "/"): string => (isNative() ? SITE_URL : window.location.origin) + (path.startsWith("/") ? path : "/" + path)
/** Route serveur du site (/api/...) : relative sur le web, absolue dans l'application. */
export const apiUrl = (path: string): string => (isNative() ? SITE_URL : "") + path

/** Ouvre une vue de l'application (même format que les notifications : « today », « roulage:<id> »…). */
export const emitGo = (go: string) => { try { window.dispatchEvent(new CustomEvent("uzu-go", { detail: go })) } catch { /* rien */ } }

/** Vibration courte (confirmation d'une action), sans effet hors de l'application. */
export async function tap(kind: "light" | "success" | "warning" = "light"): Promise<void> {
  if (!isNative()) return
  try {
    const { Haptics, ImpactStyle, NotificationType } = await import("@capacitor/haptics")
    if (kind === "light") await Haptics.impact({ style: ImpactStyle.Light })
    else await Haptics.notification({ type: kind === "success" ? NotificationType.Success : NotificationType.Warning })
  } catch { /* rien */ }
}

/** Partage natif (feuille de partage du téléphone), sinon partage du navigateur, sinon copie. */
export async function shareText(o: { title?: string; text: string; url?: string }): Promise<"shared" | "copied" | "none"> {
  if (isNative()) {
    try { const { Share } = await import("@capacitor/share"); await Share.share({ title: o.title, text: o.text, url: o.url, dialogTitle: o.title }); return "shared" } catch { /* annulé */ return "none" }
  }
  try { if (navigator.share) { await navigator.share({ title: o.title, text: o.text, url: o.url }); return "shared" } } catch { return "none" }
  try { await navigator.clipboard.writeText([o.text, o.url].filter(Boolean).join(" ")); return "copied" } catch { return "none" }
}

let started = false
/** Réglages de la coquille au démarrage : barre d'état, écran de lancement, bouton retour Android, liens. */
export async function startNative(): Promise<void> {
  if (started || !isNative()) return
  started = true
  document.documentElement.classList.add("uzu-native", "uzu-" + platform())
  try { const { StatusBar, Style } = await import("@capacitor/status-bar"); await StatusBar.setStyle({ style: Style.Light }); if (platform() === "android") await StatusBar.setBackgroundColor({ color: "#F5F2ED" }) } catch { /* rien */ }
  try {
    const { App } = await import("@capacitor/app")
    // Bouton retour Android : revient en arrière dans l'application, ne la ferme qu'à l'accueil
    await App.addListener("backButton", ({ canGoBack }) => {
      const ev = new CustomEvent("uzu-back", { cancelable: true })
      if (!window.dispatchEvent(ev)) return
      if (canGoBack) window.history.back(); else App.minimizeApp().catch(() => {})
    })
    // Lien universel (https://<site>/?go=… ou ?invite=…) ouvert dans l'application
    await App.addListener("appUrlOpen", ({ url }) => {
      try {
        const u = new URL(url), go = u.searchParams.get("go"), inv = u.searchParams.get("invite")
        if (inv) { window.location.href = "/?invite=" + encodeURIComponent(inv); return }
        if (go) emitGo(go)
      } catch { /* rien */ }
    })
  } catch { /* rien */ }
  try { const { SplashScreen } = await import("@capacitor/splash-screen"); await SplashScreen.hide() } catch { /* rien */ }
}

// ---------- Notifications natives (APNs sur iPhone, FCM sur Android) ----------
export type NativePushState = "ok" | "denied" | "prompt" | "unavailable"
export async function nativePushState(): Promise<NativePushState> {
  if (!isNative()) return "unavailable"
  try { const { PushNotifications } = await import("@capacitor/push-notifications"); const p = await PushNotifications.checkPermissions(); return p.receive === "granted" ? "ok" : p.receive === "denied" ? "denied" : "prompt" } catch { return "unavailable" }
}
let listening = false
/** Demande l'autorisation, récupère le jeton du téléphone et le confie à `save` (base UZU). */
export async function enableNativePush(save: (token: string, plat: "ios" | "android") => Promise<void>, ask = true): Promise<{ ok: true } | { ok: false; msg: string }> {
  if (!isNative()) return { ok: false, msg: "Réservé à l'application" }
  try {
    const { PushNotifications } = await import("@capacitor/push-notifications")
    let p = await PushNotifications.checkPermissions()
    if (p.receive !== "granted" && ask) p = await PushNotifications.requestPermissions()
    if (p.receive !== "granted") return { ok: false, msg: "Notifications refusées sur ce téléphone (Réglages › UZU › Notifications)" }
    if (!listening) {
      listening = true
      await PushNotifications.addListener("registration", t => { save(t.value, platform() as "ios" | "android").catch(() => {}) })
      await PushNotifications.addListener("registrationError", () => { /* rien : l'état reste « non activé » */ })
      // Notification touchée : on ouvre la vue indiquée (même champ « url » que les notifications web)
      await PushNotifications.addListener("pushNotificationActionPerformed", a => { const go = String((a.notification?.data as { url?: string } | undefined)?.url || ""); if (go) emitGo(go) })
    }
    await PushNotifications.register()
    return { ok: true }
  } catch (e) { return { ok: false, msg: "Activation impossible : " + String((e as Error)?.message || e).slice(0, 80) } }
}
export async function disableNativePush(): Promise<void> {
  if (!isNative()) return
  try { const { PushNotifications } = await import("@capacitor/push-notifications"); await PushNotifications.unregister() } catch { /* rien */ }
}
