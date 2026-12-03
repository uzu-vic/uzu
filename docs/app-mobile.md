# UZU — application iPhone et Android

Branche : `feature/app-mobile`. Rien n'est publié ni payé à ce stade.

## Principe

L'application est une coquille native (Capacitor 9) autour de la **version embarquée** du site :
les pages sont dans l'application (démarrage immédiat, écran de connexion même sans réseau),
les données passent par Supabase comme sur le site, et les trois routes serveur du site
(`/api/places/search`, `/api/cm/*`) restent sur le site public, appelées à son adresse.

| Élément | Fichier |
|---|---|
| Configuration Capacitor (identifiant, nom, écran de lancement) | `capacitor.config.ts` |
| Construction de la version embarquée | `scripts/build-mobile.mjs` → `mobile/www` (non versionné) |
| Projets natifs | `mobile/android`, `mobile/ios` (Swift Package Manager, iOS 16 minimum) |
| Icônes et écrans de lancement (source) | `mobile/assets` (tourbillon bordeaux sur ivoire) |
| Fonctions natives côté application | `lib/uzu/native.ts` |
| Origines de l'application acceptées par les routes /api | `lib/uzu/app-cors.ts` |
| Jetons de notification natifs (base) | `db/uzu-15-push-natif.sql` (+ contrôles) |
| Envoi des notifications (web, Android, iPhone) | `supabase/functions/send-push` (testé : `tests/send_push_unit.mjs`) |
| Compilation automatique (Android : APK de test ; iPhone : simulateur) | `.github/workflows/mobile.yml` |

## Ce qui change dans l'application (et pas sur le site)

- Notifications natives : APNs (iPhone) et FCM (Android) au lieu des notifications web ; une notification touchée ouvre la bonne vue.
- Bouton retour Android, barre d'état, écran de lancement, vibration légère, feuille de partage native.
- Liens d'invitation et de partage : adresse publique du site (jamais l'adresse locale de l'application).
- Vidéos de cours (Class Media) : lues depuis la mémoire du téléphone (jeton en en-tête), sans cookie de site.
- Pas de service worker ; portrait uniquement ; iPhone seulement (pas d'iPad) ; sauvegarde Android désactivée (jeton de session jamais copié).

## Construire

```bash
NEXT_PUBLIC_SUPABASE_URL=… NEXT_PUBLIC_SUPABASE_ANON_KEY=… NEXT_PUBLIC_SITE_URL=https://… \
  node scripts/build-mobile.mjs        # puis Android Studio (mobile/android) ou Xcode (mobile/ios/App)
```

Capacitor 9 demande Node 24. Ne pas lancer pendant un `next start` (Next réutilise `.next`).

Compilation automatique : Android en 10 minutes environ ; les machines macOS gratuites de GitHub sont parfois saturées
(la compilation iPhone est alors annulée sans erreur du projet : relancer depuis l'onglet Actions).

## À faire par Ali (dans l'ordre)

1. **Variables du dépôt GitHub** (Settings › Secrets and variables › Actions › Variables) : `MOBILE_SUPABASE_ANON_KEY`
   = clé publiable de la base de **test** ; `MOBILE_SITE_URL` = adresse de la préversion. L'APK de test se télécharge
   ensuite dans l'onglet Actions (artefact « uzu-android-test »).
2. **Identifiant définitif** de l'application (aujourd'hui `fr.uzu.app`) : il ne peut plus changer après le premier envoi.
3. **Comptes développeur à ton nom** : Apple (99 $ par an), Google Play (25 $ une fois ; test fermé de 12 testeurs
   pendant 14 jours pour un compte personnel). Transfert vers la SASU ensuite.
4. **Firebase** (gratuit, formule Spark) : projet « UZU App » (`uzu-app-44c1f`) et application Android `fr.uzu.app` créés le 3/12.
   Ali dépose le contenu de `google-services.json` dans le secret GitHub `GOOGLE_SERVICES_JSON` (jamais dans le dépôt),
   et la clé du compte de service (Paramètres du projet › Comptes de service) dans le secret `FCM_SERVICE_ACCOUNT` de la fonction `send-push`.
5. **Clé APNs** (compte Apple) : fichier `.p8`, Key ID, Team ID → secrets de la fonction d'envoi (jamais dans le dépôt).

## Mise en service (base de test, puis production avec accord)

1. `db/uzu-15-push-natif.sql`, puis `db/uzu-15-push-natif-controles.sql` (14 contrôles).
2. Fonction `send-push` déployée avec ses secrets (voir l'en-tête de `index.ts`) ; `uzu_meta.push_url` pointe vers elle.
3. Class Media : ajouter `capacitor://localhost,https://localhost` à `CLASS_MEDIA_ALLOWED_ORIGINS` (photos et vidéos dans l'application).

## Reste à développer

- Liens universels (ouvrir un lien UZU directement dans l'application) : nécessitent le nom de domaine définitif.
- Fiches des stores : captures, textes, questionnaires de confidentialité.
