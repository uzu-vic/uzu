// Application iPhone / Android (Capacitor) : ses pages sont servies depuis le téléphone, avec une origine locale
// (iPhone : capacitor://localhost, Android : https://localhost). Les routes /api du site acceptent ces deux origines,
// et elles seules, en plus du site lui-même. Les contrôles propres à chaque route (jeton de session, quotas) restent entiers.
// Module sans dépendance à Next : testé par tests/places_unit.mjs.
export const APP_ORIGINS = ["capacitor://localhost", "https://localhost"]
export const isAppOrigin = (o: string | null | undefined): boolean => !!o && APP_ORIGINS.includes(o)

/** Ajoute l'autorisation CORS à une réponse destinée à l'application (sans effet pour le site lui-même). */
export function withAppCors(req: Request, res: Response): Response {
  const o = req.headers.get("origin")
  if (!isAppOrigin(o)) return res
  const h = new Headers(res.headers); h.set("Access-Control-Allow-Origin", o as string); h.append("Vary", "Origin")
  return new Response(res.body, { status: res.status, headers: h })
}
/** Réponse à la vérification préalable (OPTIONS) du navigateur de l'application. */
export function appPreflight(req: Request, methods = "POST"): Response {
  const o = req.headers.get("origin")
  if (!isAppOrigin(o)) return new Response(null, { status: 403 })
  return new Response(null, { status: 204, headers: { "Access-Control-Allow-Origin": o as string, "Access-Control-Allow-Methods": methods + ", OPTIONS", "Access-Control-Allow-Headers": "Authorization, Content-Type", "Access-Control-Max-Age": "600", Vary: "Origin" } })
}
