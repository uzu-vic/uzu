-- =========================================================================================
-- « Où rouler ? » (étapes 2 et 3) — RETOUR ARRIÈRE SANS PERTE : désactivation
--   • retire aux comptes connectés le droit d'appeler les fonctions rouler_* : l'écran affiche alors
--     « Les partenaires de roulage ne sont pas encore disponibles », sans erreur de page ;
--   • suspend la tâche planifiée rouler-expire ;
--   • ne supprime AUCUNE donnée (profils, créneaux, propositions, historique restent en place, fermés).
-- Réversible avec retour-arriere-reactivation.sql. Le reste d'UZU n'est pas touché (annuaire compris).
-- =========================================================================================
begin;
create table if not exists public.rouler_rollback_grants (fn regprocedure primary key, saved_at timestamptz not null default now());
alter table public.rouler_rollback_grants enable row level security;
revoke all on public.rouler_rollback_grants from anon, authenticated;
-- Mémorise les fonctions ouvertes aux comptes connectés, puis retire le droit
insert into public.rouler_rollback_grants (fn)
select p.oid::regprocedure from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and p.proname like 'rouler\_%' and has_function_privilege('authenticated', p.oid, 'execute')
on conflict do nothing;
do $$ declare f regprocedure; begin
  for f in select fn from public.rouler_rollback_grants loop
    execute format('revoke execute on function %s from authenticated, public', f);
  end loop;
  -- Tâche planifiée suspendue (pg_cron de Supabase : alter_job ; ailleurs : retirée, recréée à la réactivation)
  if to_regclass('cron.job') is not null and exists (select 1 from cron.job where jobname = 'rouler-expire') then
    if to_regprocedure('cron.alter_job(bigint,text,text,text,text,boolean)') is not null then
      perform cron.alter_job((select jobid from cron.job where jobname = 'rouler-expire'), active => false);
    else perform cron.unschedule('rouler-expire'); end if;
  end if;
end $$;
commit;
select (select count(*) from public.rouler_rollback_grants) as fonctions_fermees,
       (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
         where n.nspname = 'public' and p.proname like 'rouler\_%' and has_function_privilege('authenticated', p.oid, 'execute')) as encore_ouvertes,
       (select count(*) from cron.job where jobname = 'rouler-expire') as tache_rangement;
