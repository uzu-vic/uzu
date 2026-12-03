-- =====================================================================================
-- UZU — « Où rouler ? » (étapes 0 à 3) : CONTRÔLE PRÉALABLE DE LA PRODUCTION — LECTURE SEULE
-- À exécuter avant toute installation. Ne crée, ne modifie et n'efface rien ; n'affiche aucun secret.
-- Attendu le jour J : aucune brique « Où rouler ? » présente (première installation), btree_gist
-- disponible, pg_cron actif, coffre présent, pas encore de secret des lieux, tables d'UZU utilisées
-- par le module présentes (profils, clubs, membres, blocages, notifications).
-- =====================================================================================
select
  (select count(*) from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relkind = 'r' and (c.relname like 'rouler\_%' or c.relname like 'dir\_%' or c.relname = 'geo_communes')) as tables_module_deja_la,
  (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and (p.proname like 'rouler\_%' or p.proname like 'dir\_%' or p.proname like 'geo\_%')) as fonctions_module_deja_la,
  exists (select 1 from pg_available_extensions where name = 'btree_gist') as btree_gist_disponible,
  exists (select 1 from pg_extension where extname = 'pg_cron') as pg_cron_actif,
  (select count(*) from cron.job where jobname = 'rouler-expire') as tache_rouler_deja_la,
  exists (select 1 from pg_namespace where nspname = 'vault') as coffre_present,
  (select count(*) from vault.secrets where name = 'rouler_places_secret') as secret_lieux_deja_la,
  to_regclass('public.profiles') is not null and to_regclass('public.clubs') is not null
    and to_regclass('public.academy_members') is not null and to_regclass('public.user_blocks') is not null as tables_uzu_requises,
  to_regprocedure('public.uzu_require_auth()') is not null as fonction_auth_uzu,
  (select count(*) from auth.users) as comptes;
