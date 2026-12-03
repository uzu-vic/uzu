-- =====================================================================================
-- UZU — uzu-15 (jetons de notification natifs) : CONTRÔLES — base locale ou base de TEST, tout est annulé à la fin
-- Résultat : une ligne ok / total / écarts.
-- =====================================================================================
create or replace function pg_temp.pd_as(p_uid uuid) returns void language plpgsql as $$
begin
  if p_uid is null then perform set_config('role', 'none', true); perform set_config('request.jwt.claim.sub', '', true); perform set_config('request.jwt.claims', '', true);
  else perform set_config('request.jwt.claim.sub', p_uid::text, true); perform set_config('request.jwt.claims', jsonb_build_object('sub', p_uid, 'role', 'authenticated')::text, true); perform set_config('role', 'authenticated', true); end if;
end $$;
create or replace function pg_temp.pd_err(p_uid uuid, p_sql text) returns text language plpgsql as $$
begin perform pg_temp.pd_as(p_uid); execute p_sql; perform pg_temp.pd_as(null); return null;
exception when others then perform pg_temp.pd_as(null); return coalesce(nullif(sqlerrm, ''), 'refusé'); end $$;
create or replace function pg_temp.pd_anon(p_sql text) returns text language plpgsql as $$
begin perform set_config('role', 'anon', true); execute p_sql; perform set_config('role', 'none', true); return null;
exception when others then perform set_config('role', 'none', true); return 'refusé'; end $$;

create or replace function pg_temp.pd_run() returns jsonb language plpgsql as $f$
declare a uuid; b uuid; r jsonb := '[]'; t1 text := repeat('a', 64); t2 text := 'fcm:' || repeat('B', 140); i int; n int; e text;
begin
  select id into a from auth.users order by id limit 1;
  select id into b from auth.users where id <> a order by id limit 1;
  if a is null or b is null then return jsonb_build_object('arret', 'deux comptes requis'); end if;
  begin
    -- (l'action est faite AVANT la vérification : l'ordre d'évaluation d'un « and » n'est pas garanti)
    e := pg_temp.pd_err(a, format('select public.push_device_save(%L, %L)', t1, 'ios'));
    r := r || jsonb_build_array(jsonb_build_object('t', '1 enregistrement du jeton iPhone par A', 'ok', e is null
         and exists (select 1 from public.push_devices where token = t1 and user_id = a and platform = 'ios')));
    e := pg_temp.pd_err(b, format('select public.push_device_save(%L, %L)', t1, 'ios'));
    r := r || jsonb_build_array(jsonb_build_object('t', '2 même téléphone, autre compte (B) : le jeton passe à B', 'ok', e is null
         and (select user_id from public.push_devices where token = t1) = b and (select count(*) from public.push_devices where token = t1) = 1));
    e := pg_temp.pd_err(a, format('select public.push_device_remove(%L)', t1));
    r := r || jsonb_build_array(jsonb_build_object('t', '3 A ne peut pas retirer le jeton de B', 'ok', e is null
         and exists (select 1 from public.push_devices where token = t1 and user_id = b)));
    e := pg_temp.pd_err(b, format('select public.push_device_remove(%L)', t1));
    r := r || jsonb_build_array(jsonb_build_object('t', '4 B retire son jeton', 'ok', e is null
         and not exists (select 1 from public.push_devices where token = t1)));
    r := r || jsonb_build_array(jsonb_build_object('t', '5 jeton Android (format FCM) accepté', 'ok', pg_temp.pd_err(a, format('select public.push_device_save(%L, %L)', t2, 'android')) is null));
    r := r || jsonb_build_array(jsonb_build_object('t', '6 jeton trop court refusé', 'ok', pg_temp.pd_err(a, 'select public.push_device_save(''abc'', ''ios'')') is not null));
    r := r || jsonb_build_array(jsonb_build_object('t', '7 caractères interdits refusés', 'ok', pg_temp.pd_err(a, format('select public.push_device_save(%L, %L)', repeat('a', 40) || ''' or 1=1', 'ios')) is not null));
    r := r || jsonb_build_array(jsonb_build_object('t', '8 plateforme inconnue refusée', 'ok', pg_temp.pd_err(a, format('select public.push_device_save(%L, %L)', repeat('c', 64), 'web')) is not null));
    for i in 1..7 loop perform pg_temp.pd_err(a, format('select public.push_device_save(%L, %L)', repeat(chr(100 + i), 64), 'ios')); end loop;
    select count(*) into n from public.push_devices where user_id = a;
    r := r || jsonb_build_array(jsonb_build_object('t', '9 au plus 5 téléphones par compte', 'ok', n = 5));
    r := r || jsonb_build_array(jsonb_build_object('t', '10 lecture directe de la table refusée', 'ok', pg_temp.pd_err(a, 'select count(*) from public.push_devices') is not null));
    r := r || jsonb_build_array(jsonb_build_object('t', '11 écriture directe refusée', 'ok', pg_temp.pd_err(a, format('insert into public.push_devices (token, user_id, platform) values (%L, %L, %L)', repeat('z', 64), a, 'ios')) is not null));
    r := r || jsonb_build_array(jsonb_build_object('t', '12 visiteur non connecté refusé', 'ok', pg_temp.pd_anon(format('select public.push_device_save(%L, %L)', repeat('y', 64), 'ios')) is not null));
    r := r || jsonb_build_array(jsonb_build_object('t', '13 suppression du compte : jetons effacés (clé étrangère en cascade)', 'ok',
         exists (select 1 from pg_constraint where conrelid = 'public.push_devices'::regclass and contype = 'f' and confdeltype = 'c')));
    r := r || jsonb_build_array(jsonb_build_object('t', '14 déclencheur d''envoi tient compte des téléphones natifs', 'ok',
         pg_get_functiondef('public.uzu_push_dispatch'::regproc) ~ 'push_devices' and pg_get_functiondef('public.uzu_push_dispatch'::regproc) ~ 'push_subscriptions'));
    raise exception using message = 'pd_annulation';
  exception when others then if sqlerrm <> 'pd_annulation' then r := r || jsonb_build_array(jsonb_build_object('t', 'erreur', 'ok', false, 'msg', sqlerrm)); end if;
  end;
  return r;
end $f$;

select count(*) filter (where (x->>'ok')::boolean) as ok, count(*) as total,
       coalesce(string_agg(x->>'t', ' ; ') filter (where not (x->>'ok')::boolean), 'aucun') as ecarts
  from jsonb_array_elements(pg_temp.pd_run()) x;
