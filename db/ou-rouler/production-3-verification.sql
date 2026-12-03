-- =====================================================================================
-- UZU — « Où rouler ? » (étapes 0 à 3) : VÉRIFICATION APRÈS INSTALLATION — LECTURE SEULE
-- Utilisable sur la base de test comme sur la production : ne crée, ne modifie et n'efface rien.
-- Aucun identifiant de compte, aucune adresse, aucun secret n'est affiché.
-- Résultat attendu : une ligne par contrôle, colonne « ok » à true partout.
-- Note : dir_disc, dir_slugify et dir_band sont de simples fonctions de mise en forme de texte, sans accès aux données ;
-- le contrôle 7 ne porte donc que sur les fonctions serveur (security definer), qui lisent ou écrivent des données.
-- =====================================================================================
with
tabs as (
  select c.oid, c.relname, c.relrowsecurity
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public' and c.relkind = 'r'
    and (c.relname like 'rouler\_%' or c.relname like 'dir\_%' or c.relname = 'geo_communes')
    and c.relname <> 'rouler_rollback_grants'
),
fns as (
  select p.oid, p.proname, p.prosecdef
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and (p.proname like 'rouler\_%' or p.proname like 'dir\_%' or p.proname like 'geo\_%')
),
internes as (  -- outils internes : jamais appelables depuis le navigateur
  select oid from fns where proname in ('rouler_window','rouler_check_terms','rouler_place_resolve','rouler_close','rouler_notify',
    'rouler_expire','rouler_name','rouler_is_minor','rouler_belt','rouler_belt_rank','rouler_disc_ok','rouler_local_ts','rouler_tz',
    'rouler_text_array','rouler_place_sig','rouler_profile_gone','rouler_proposal_gone','dir_require_moderator','dir_mod_log','dir_clean_welcome')
),
c(ordre, controle, valeur, ok) as (
  select 1, 'Communes chargées (34 875 attendues)', (select count(*) from public.geo_communes)::text,
         (select count(*) from public.geo_communes) = 34875
  union all select 2, 'Distance Grigny–Vitry (≈ 14 km)', public.geo_distance_km('91286','94081')::text,
         public.geo_distance_km('91286','94081') between 10 and 18
  union all select 3, 'Tables du module (geo, dir_, rouler_)', (select count(*) from tabs)::text, (select count(*) from tabs) >= 18
  union all select 4, 'Tables sans protection par ligne (RLS)', coalesce((select string_agg(relname, ', ') from tabs where not relrowsecurity), 'aucune'),
         not exists (select 1 from tabs where not relrowsecurity)
  union all select 5, 'Droits directs pour les visiteurs (anon)', coalesce((select string_agg(relname, ', ') from tabs
           where has_table_privilege('anon', oid, 'select') or has_table_privilege('anon', oid, 'insert')
              or has_table_privilege('anon', oid, 'update') or has_table_privilege('anon', oid, 'delete')), 'aucun'),
         not exists (select 1 from tabs where has_table_privilege('anon', oid, 'select') or has_table_privilege('anon', oid, 'insert')
              or has_table_privilege('anon', oid, 'update') or has_table_privilege('anon', oid, 'delete'))
  union all select 6, 'Droits directs pour les comptes connectés (hors lecture des communes)', coalesce((select string_agg(relname, ', ') from tabs
           where (relname <> 'geo_communes' and has_table_privilege('authenticated', oid, 'select'))
              or has_table_privilege('authenticated', oid, 'insert') or has_table_privilege('authenticated', oid, 'update')
              or has_table_privilege('authenticated', oid, 'delete')), 'aucun'),
         not exists (select 1 from tabs where (relname <> 'geo_communes' and has_table_privilege('authenticated', oid, 'select'))
              or has_table_privilege('authenticated', oid, 'insert') or has_table_privilege('authenticated', oid, 'update')
              or has_table_privilege('authenticated', oid, 'delete'))
  union all select 7, 'Fonctions serveur ouvertes aux visiteurs (anon)', coalesce((select string_agg(proname, ', ') from fns where prosecdef and has_function_privilege('anon', oid, 'execute')), 'aucune'),
         not exists (select 1 from fns where prosecdef and has_function_privilege('anon', oid, 'execute'))
  union all select 8, 'Outils internes ouverts aux comptes connectés', coalesce((select string_agg(f.proname, ', ') from fns f join internes i using (oid)
           where has_function_privilege('authenticated', f.oid, 'execute')), 'aucun'),
         not exists (select 1 from fns f join internes i using (oid) where has_function_privilege('authenticated', f.oid, 'execute'))
  union all select 9, 'Fonctions rouler_ appelables par les comptes connectés', (select count(*) from fns where proname like 'rouler\_%'
           and has_function_privilege('authenticated', oid, 'execute'))::text,
         (select count(*) from fns where proname like 'rouler\_%' and has_function_privilege('authenticated', oid, 'execute')) >= 25
  union all select 10, 'Contrainte « jamais deux roulages confirmés qui se chevauchent »',
         (select count(*) from pg_constraint where conrelid = 'public.rouler_bookings'::regclass and contype = 'x')::text,
         exists (select 1 from pg_constraint where conrelid = 'public.rouler_bookings'::regclass and contype = 'x')
  union all select 11, 'Proposition active unique par paire (index)',
         coalesce((select string_agg(indexrelid::regclass::text, ', ') from pg_index where indrelid = 'public.rouler_proposals'::regclass and indisunique and indpred is not null), 'absent'),
         exists (select 1 from pg_index where indrelid = 'public.rouler_proposals'::regclass and indisunique and indpred is not null)
  union all select 12, 'Tâche de rangement rouler-expire (toutes les 5 min, active)',
         coalesce((select schedule || case when active then ' active' else ' suspendue' end from cron.job where jobname = 'rouler-expire'), 'absente'),
         exists (select 1 from cron.job where jobname = 'rouler-expire' and active and schedule = '*/5 * * * *')
  union all select 13, 'Secret de signature des lieux (64 caractères hexadécimaux)',
         (select count(*) from vault.decrypted_secrets where name = 'rouler_places_secret' and decrypted_secret ~ '^[0-9a-f]{64}$')::text,
         exists (select 1 from vault.decrypted_secrets where name = 'rouler_places_secret' and decrypted_secret ~ '^[0-9a-f]{64}$')
  union all select 14, 'Référents désignés (information : 0 tant qu''Ali n''en a pas nommé)',
         (select count(*) from public.dir_moderators where active)::text, true
  union all select 15, 'Fiches de l''annuaire publiées (information)',
         (select count(*) from public.dir_clubs where status = 'published')::text, true
  union all select 16, 'Profils de roulage, propositions, roulages (information)',
         (select count(*) from public.rouler_profiles)::text || ' / ' || (select count(*) from public.rouler_proposals)::text || ' / ' || (select count(*) from public.rouler_bookings)::text, true
  union all select 17, 'Mémo de retour arrière vide (aucune désactivation en cours)',
         case when to_regclass('public.rouler_rollback_grants') is null then 'absent (aucune désactivation faite)'
              else (xpath('/row/n/text()', query_to_xml('select count(*) as n from public.rouler_rollback_grants', false, true, '')))[1]::text end,
         to_regclass('public.rouler_rollback_grants') is null
           or (xpath('/row/n/text()', query_to_xml('select count(*) as n from public.rouler_rollback_grants', false, true, '')))[1]::text = '0'
)
select ordre, controle, valeur, ok from c order by ordre;
