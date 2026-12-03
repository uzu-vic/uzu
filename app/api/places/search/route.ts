// « Où rouler ? » : recherche d'établissements sportifs (Data ES + OpenStreetMap), résultats signés (voir lib/uzu/places-search.ts)
import { searchPlaces } from "@/lib/uzu/places-search"
import { appPreflight, withAppCors } from "@/lib/uzu/app-cors"
import { SUPABASE_ANON_KEY, SUPABASE_URL } from "@/lib/uzu/env"

export const dynamic = "force-dynamic"
export const POST = async (req: Request) => withAppCors(req, await searchPlaces(req, { supabaseUrl: SUPABASE_URL, anonKey: SUPABASE_ANON_KEY, secret: process.env.ROULER_PLACES_SECRET ?? "" }))
// Application iPhone / Android : vérification préalable du navigateur intégré
export const OPTIONS = (req: Request) => appPreflight(req)
