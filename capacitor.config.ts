// Application iPhone / Android d'UZU (coquille Capacitor autour de la version embarquée du site).
// Les pages sont dans l'application (mobile/www, construit par scripts/build-mobile.mjs) : démarrage immédiat,
// même hors connexion. Les données passent par Supabase ; les routes /api restent sur le site public.
// appId : identifiant définitif sur l'App Store et Google Play — à confirmer par Ali avant le premier envoi.
import type { CapacitorConfig } from "@capacitor/cli"

const config: CapacitorConfig = {
  appId: "fr.uzu.app",
  appName: "UZU",
  webDir: "mobile/www",
  android: { path: "mobile/android" },
  ios: { path: "mobile/ios", contentInset: "never" },
  backgroundColor: "#F5F2ED",
  plugins: {
    SplashScreen: { launchAutoHide: false, backgroundColor: "#F5F2ED", showSpinner: false },
    PushNotifications: { presentationOptions: ["badge", "sound", "alert"] },
    Keyboard: { resizeOnFullScreen: true },
  },
}

export default config
