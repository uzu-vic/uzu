-- UZU — « Où rouler ? » étape 2 : correctif « Durée minimale ensemble » (2/12/2026), base de TEST uniquement.
-- Reprend à l'identique rouler_me et rouler_search de db/uzu-14b-rouler.sql (même branche). Aucune table ni donnée modifiée.
begin;
do $g$ declare v_url text; begin
  select decrypted_secret into v_url from vault.decrypted_secrets where name = 'class_media_function_url';
  if v_url is null or v_url not like '%ntypsrdwxrkanahhuixx%' then raise exception 'Arrêt : cette base n''est pas la base de test'; end if;
end $g$;
create or replace function public.rouler_me() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_uid uuid := public.uzu_require_auth(); p public.rouler_profiles;
begin
  select * into p from public.rouler_profiles where user_id = v_uid;
  return jsonb_build_object(
    'now', now(),
    'minor', public.rouler_is_minor(v_uid),
    'name', public.rouler_name(v_uid),
    'belt', public.rouler_belt(v_uid),
    'clubs', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name) order by c.name)
                         from public.academy_members m join public.clubs c on c.id = m.academy_id
                        where m.user_id = v_uid and m.status = 'active'), '[]'::jsonb),
    'profile', case when p.user_id is null then null else jsonb_build_object(
        'status', p.status, 'visibility', p.visibility, 'home_insee', p.home_insee,
        'home_commune', (select nom || ' (' || departement || ')' from public.geo_communes where insee = p.home_insee),
        'home_tz', public.rouler_tz(p.home_insee),
        'disciplines', to_jsonb(p.disciplines), 'intensities', to_jsonb(p.intensities),
        'show_belt', p.show_belt, 'show_club_id', p.show_club_id, 'years', p.years,
        'adult_declared_at', p.adult_declared_at) end,
    'availabilities', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'insee', a.insee,
        'commune', g.nom || ' (' || g.departement || ')', 'tz', a.tz, 'is_travel', a.is_travel,
        'starts_at', a.starts_at, 'ends_at', a.ends_at, 'minutes', (extract(epoch from (a.ends_at - a.starts_at)) / 60)::int,
        'disciplines', to_jsonb(a.disciplines), 'intensities', to_jsonb(a.intensities), 'places', to_jsonb(a.places), 'note', a.note,
        'state', case when a.starts_at > now() then 'upcoming' else 'current' end,
        'compatible', case when p.status = 'active' and p.visibility <> 'hidden' and not public.rouler_is_minor(v_uid) then
           (select count(distinct m.item->>'name') from public.rouler_matches(v_uid, p.visibility, g.lat, g.lon, 25, greatest(a.starts_at, now()), a.ends_at,
              interval '30 minutes') m) else 0 end) order by a.starts_at)
      from public.rouler_availabilities a join public.geo_communes g on g.insee = a.insee
     where a.user_id = v_uid and a.status = 'active' and a.ends_at > now()), '[]'::jsonb));
end $$;

create or replace function public.rouler_search(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := public.uzu_require_auth(); me public.rouler_profiles; o public.geo_communes; s public.rouler_availabilities;
  v_when text := coalesce(p->>'when', 'now'); v_min int; v_r int; v_w0 timestamptz; v_w1 timestamptz; v_wend timestamptz; v_req interval;
  v_now timestamptz := date_trunc('minute', now()); v_insee text := nullif(p->>'insee', '');
  v_disc text := nullif(p->>'disc', ''); v_int text := nullif(p->>'intensity', '');
  bmin int := public.rouler_belt_rank(nullif(p->>'belt_min', '')); bmax int := public.rouler_belt_rank(nullif(p->>'belt_max', '')); v jsonb;
begin
  select * into me from public.rouler_profiles where user_id = v_uid;
  if me.user_id is null then return jsonb_build_object('need', 'activate'); end if;
  if public.rouler_is_minor(v_uid) then return jsonb_build_object('need', 'adult'); end if;
  if me.status = 'paused' then return jsonb_build_object('need', 'paused'); end if;
  if me.visibility = 'hidden' then return jsonb_build_object('need', 'visible'); end if;
  begin v_min := coalesce((p->>'minutes')::int, 30); exception when others then v_min := null; end;
  if v_min is null or v_min not in (30, 60, 90, 120) then raise exception 'Durée minimale ensemble : 30 min, 1 h, 1 h 30 ou 2 h'; end if;
  begin v_r := least(greatest(coalesce((p->>'radius')::int, 25), 5), 100); exception when others then v_r := 25; end;
  if v_when = 'slot' then
    begin select * into s from public.rouler_availabilities where id = (p->>'slot')::uuid and user_id = v_uid and status = 'active' and ends_at > now();
    exception when others then s := null; end;
    if s.id is null then raise exception 'Créneau introuvable ou terminé'; end if;
    v_insee := coalesce(v_insee, s.insee);
  end if;
  select * into o from public.geo_communes where insee = v_insee;
  if o.insee is null then raise exception 'Commune inconnue'; end if;
  if v_disc is not null and not public.rouler_disc_ok(array[v_disc]) then raise exception 'Discipline inconnue'; end if;
  if v_int is not null and v_int not in ('technique','modere','intense') then raise exception 'Type de roulage inconnu'; end if;
  if (nullif(p->>'belt_min', '') is not null and bmin is null) or (nullif(p->>'belt_max', '') is not null and bmax is null) then raise exception 'Ceinture inconnue'; end if;
  if v_when = 'now' then v_w0 := now();
  elsif v_when in ('30', '60', '120', '240') then v_w0 := v_now + make_interval(mins => v_when::int);
  elsif v_when = 'custom' then
    v_w0 := public.rouler_local_ts(p->>'date', p->>'time', public.rouler_tz(o.insee));
    if v_w0 < v_now - interval '1 minute' then v_w0 := now(); end if;
    if v_w0 > now() + interval '31 days' then raise exception 'Recherche dans les 30 prochains jours au plus'; end if;
  elsif v_when = 'slot' then v_w0 := greatest(s.starts_at, now());
  else raise exception 'Moment inconnu';
  end if;
  v_req := make_interval(mins => v_min);
  if v_when = 'slot' then
    v_w1 := s.ends_at; v_wend := s.ends_at;
    if v_req > v_w1 - v_w0 then
      raise exception 'Durée minimale ensemble plus longue que le temps restant sur ton créneau (% min) : choisis une durée plus courte',
        floor(extract(epoch from (v_w1 - v_w0)) / 60)::int;
    end if;
  else
    v_w1 := v_w0 + interval '1 day'; v_wend := v_w0 + v_req;   -- commun réel jusqu'à la fin du créneau du partenaire
  end if;
  if (select count(*) from public.rouler_search_log where user_id = v_uid and at > now() - interval '1 hour') >= 30 then
    raise exception 'Trop de recherches en une heure : réessaie un peu plus tard';
  end if;
  insert into public.rouler_search_log (user_id) values (v_uid);
  select coalesce(jsonb_agg(z.item order by z.dist, z.common_min desc), '[]'::jsonb) into v
    from (select * from public.rouler_matches(v_uid, me.visibility, o.lat, o.lon, v_r, v_w0, v_w1, v_req, v_disc, v_int, bmin, bmax) m
           where v_when = 'slot' or (m.item->>'starts_at')::timestamptz <= v_w0
           order by dist, common_min desc limit 50) z;
  return jsonb_build_object('commune', jsonb_build_object('insee', o.insee, 'nom', o.nom, 'dep', o.departement, 'tz', public.rouler_tz(o.insee)),
    'radius', v_r, 'when', v_when, 'minutes', v_min, 'required_minutes', (extract(epoch from v_req) / 60)::int,
    'window', jsonb_build_object('start', v_w0, 'end', v_wend, 'tz', public.rouler_tz(o.insee)), 'now', now(), 'results', v);
end $$;

commit;
select md5(string_agg(pg_get_functiondef(p.oid), '' order by p.proname, pg_get_function_identity_arguments(p.oid))) as empreinte_fonctions,
       count(*) as fonctions,
       (select count(*) from pg_proc p2 join pg_namespace n2 on n2.oid = p2.pronamespace where n2.nspname = 'public' and p2.proname like 'rouler\_%' and has_function_privilege('anon', p2.oid, 'execute')) as pour_anon
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname like 'rouler\_%';
