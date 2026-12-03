-- « Où rouler ? » — RÉACTIVATION après retour-arriere-desactivation.sql : rend exactement les droits retirés et relance le rangement.
begin;
do $$ declare f regprocedure; begin
  if to_regclass('public.rouler_rollback_grants') is null then raise exception 'Aucune désactivation à annuler'; end if;
  for f in select fn from public.rouler_rollback_grants loop
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  if to_regclass('cron.job') is not null then
    if exists (select 1 from cron.job where jobname = 'rouler-expire') and to_regprocedure('cron.alter_job(bigint,text,text,text,text,boolean)') is not null then
      perform cron.alter_job((select jobid from cron.job where jobname = 'rouler-expire'), active => true);
    elsif not exists (select 1 from cron.job where jobname = 'rouler-expire') then
      perform cron.schedule('rouler-expire', '*/5 * * * *', 'select public.rouler_expire()');
    end if;
  end if;
  delete from public.rouler_rollback_grants;
end $$;
commit;
select (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
         where n.nspname = 'public' and p.proname like 'rouler\_%' and has_function_privilege('authenticated', p.oid, 'execute')) as fonctions_ouvertes,
       (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
         where n.nspname = 'public' and p.proname like 'rouler\_%' and has_function_privilege('anon', p.oid, 'execute')) as fonctions_pour_anon,
       (select count(*) from cron.job where jobname = 'rouler-expire') as tache_rangement;
