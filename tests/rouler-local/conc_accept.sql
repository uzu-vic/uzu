-- Une connexion = une acceptation, avec une pause AVANT la validation pour que l'autre arrive en même temps
begin;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000c0c3', true), set_config('role', 'authenticated', true);
select 'R:' || ((public.rouler_accept(:'pid'::uuid, 1, true))->>'ok') || '/' || coalesce((public.rouler_roll(:'pid'::uuid))->>'reason', '-') as resultat;
reset role;
select pg_sleep(:pause);
commit;
