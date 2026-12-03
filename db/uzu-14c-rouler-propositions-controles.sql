-- =====================================================================================
-- UZU — « Où rouler ? » étape 3, propositions de roulage (uzu-14c) : CONTRÔLES sur la base de TEST, sans compte réel
-- À coller en entier dans l'éditeur SQL de la base de TEST (ntypsrdwxrkanahhuixx), APRÈS uzu-14c.
--   1. crée des personnes FICTIVES (cas Karim et Léa, autre club, même club, mineur, masqué, Réunion…) ;
--   2. vérifie D1 à D7 : proposition, bornes, autre horaire et versions, acceptation revérifiée, chevauchement refusé
--      par la base, temps restant, lieux signés, numéro réciproque, notifications, carnet, quotas, blocage,
--      expiration, suppression de profil et de compte, absence de tout identifiant de compte ;
--   3. ANNULE TOUT à la fin et vérifie que l'existant est identique avant et après.
-- Refuse de tourner hors de la base de test.
-- =====================================================================================

create or replace function pg_temp.rc_as(p_uid uuid) returns void language plpgsql as $$
begin
  if p_uid is null then
    perform set_config('role', 'none', true); perform set_config('request.jwt.claim.sub', '', true); perform set_config('request.jwt.claims', '', true);
  else
    perform set_config('request.jwt.claim.sub', p_uid::text, true);
    perform set_config('request.jwt.claims', jsonb_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
    perform set_config('role', 'authenticated', true);
  end if;
end $$;
create or replace function pg_temp.rc_anon() returns void language plpgsql as $$
begin perform set_config('request.jwt.claim.sub', '', true); perform set_config('request.jwt.claims', '{"role":"anon"}', true); perform set_config('role', 'anon', true); end $$;
create or replace function pg_temp.rc_j(p_uid uuid, p_sql text) returns jsonb language plpgsql as $$
declare v jsonb; begin perform pg_temp.rc_as(p_uid); execute p_sql into v; perform pg_temp.rc_as(null); return v; end $$;
create or replace function pg_temp.rc_err(p_uid uuid, p_sql text) returns text language plpgsql as $$
begin perform pg_temp.rc_as(p_uid); execute p_sql; perform pg_temp.rc_as(null); return null;
exception when others then perform pg_temp.rc_as(null); return coalesce(nullif(sqlerrm, ''), 'refusé'); end $$;
create or replace function pg_temp.rc_anon_err(p_sql text) returns text language plpgsql as $$
begin perform pg_temp.rc_anon(); execute p_sql; perform pg_temp.rc_as(null); return null;
exception when others then perform pg_temp.rc_as(null); return coalesce(nullif(sqlerrm, ''), 'refusé'); end $$;
create or replace function pg_temp.rc_l(p_n text, p_test text, p_ok boolean, p_detail text default '') returns jsonb language sql as $$
  select jsonb_build_array(jsonb_build_object('n', p_n, 'test', p_test, 'ok', coalesce(p_ok, false), 'detail', case when coalesce(p_ok, false) then '' else left(coalesce(p_detail, ''), 240) end))
$$;
-- Appels courts
create or replace function pg_temp.rc_prop(p_uid uuid, p_handle uuid, p jsonb) returns jsonb language sql as $$
  select pg_temp.rc_j(p_uid, format('select public.rouler_propose(%L::uuid, %L::jsonb)', p_handle, p))
$$;
create or replace function pg_temp.rc_prop_err(p_uid uuid, p_handle uuid, p jsonb) returns text language sql as $$
  select pg_temp.rc_err(p_uid, format('select public.rouler_propose(%L::uuid, %L::jsonb)', p_handle, p))
$$;
create or replace function pg_temp.rc_roll(p_uid uuid, p_id uuid) returns jsonb language sql as $$
  select pg_temp.rc_j(p_uid, format('select public.rouler_roll(%L::uuid)', p_id))
$$;
create or replace function pg_temp.rc_notifs(p_uid uuid, p_type text) returns int language sql as $$
  select count(*)::int from public.notifications where user_id = p_uid and kind = 'roulage' and dedupe like '%:' || p_type || ':%'
$$;
create or replace function pg_temp.rc_names(p_uid uuid, p jsonb) returns text language plpgsql as $$
declare j jsonb := pg_temp.rc_j(p_uid, format('select public.rouler_search(%L::jsonb)', p));
begin
  if j ? 'need' then return 'need:' || (j->>'need'); end if;
  return coalesce((select string_agg(x->>'name' || '=' || (x->>'common_minutes'), ',' order by x->>'name') from jsonb_array_elements(j->'results') x), '');
end $$;
create or replace function pg_temp.rc_snap() returns text language sql as $$
  select md5(coalesce((select string_agg(id::text || name, '|' order by id) from public.clubs), '')
          || coalesce((select string_agg(academy_id::text || user_id::text || role || status, '|' order by academy_id, user_id) from public.academy_members), '')
          || coalesce((select string_agg(user_id::text || coalesce(display_name, ''), '|' order by user_id) from public.profiles), '')
          || coalesce((select string_agg(blocker_id::text || blocked_id::text, '|' order by blocker_id, blocked_id) from public.user_blocks), '')
          || coalesce((select string_agg(path || md5(data::text), '|' order by path) from public.docs), '')
          || coalesce((select string_agg(slug || status, '|' order by slug) from public.dir_clubs), '')
          || (select count(*)::text from public.notifications) || (select count(*)::text from public.rouler_profiles)
          || (select count(*)::text from public.rouler_availabilities) || (select count(*)::text from public.rouler_reports)
          || (select count(*)::text from public.rouler_proposals) || (select count(*)::text from public.rouler_places)
          || (select count(*)::text from public.rouler_contact_shares) || (select count(*)::text from public.rouler_bookings)
          || (select md5(row(s.*)::text) from public.rouler_settings s))
$$;

create or replace function pg_temp.rc_controle() returns table (num text, test text, resultat text, detail text)
language plpgsql as $f$
declare
  v_res jsonb := '[]'; v_url text; v_tag text := left(replace(gen_random_uuid()::text, '-', ''), 8); v_before text := pg_temp.rc_snap();
  OA uuid := gen_random_uuid(); OB uuid := gen_random_uuid();
  K uuid := gen_random_uuid(); L uuid := gen_random_uuid(); A2 uuid := gen_random_uuid(); MI uuid := gen_random_uuid();
  H uuid := gen_random_uuid(); X3 uuid := gen_random_uuid(); M1 uuid := gen_random_uuid(); M2 uuid := gen_random_uuid();
  RE uuid := gen_random_uuid(); Z uuid := gen_random_uuid(); Q uuid := gen_random_uuid(); N0 uuid := gen_random_uuid();
  T1 uuid := gen_random_uuid(); T2 uuid := gen_random_uuid(); T3 uuid := gen_random_uuid(); T4 uuid := gen_random_uuid();
  T5 uuid := gen_random_uuid(); T6 uuid := gen_random_uuid(); W1 uuid := gen_random_uuid(); W2 uuid := gen_random_uuid(); hw1 uuid; hw2 uuid;
  CA uuid; CB uuid; SEC uuid; j jsonb; j2 jsonb; e text; n int; t text; v_slug text := 'rc-open-mat-' || v_tag; v_slug2 text := 'rc-dojo-' || v_tag;
  hk uuid; hl uuid; hx uuid; hmi uuid; hh uuid; ha2 uuid; hre uuid; hz uuid; hq uuid; ht uuid;
  pid uuid; pid2 uuid; pid3 uuid; pid4 uuid; v_secret text; v_ext jsonb;
  D text := to_char((now() + interval '2 days') at time zone 'Europe/Paris', 'YYYY-MM-DD');
  DR text := to_char((now() + interval '2 days') at time zone 'Indian/Reunion', 'YYYY-MM-DD');
  act jsonb := '{"adult":true,"consent":true,"safety":true,"visibility":"uzu","disciplines":["jjb_gi","grappling_nogi"],"intensities":["technique","modere","intense"]}';
  base jsonb;
begin
  select decrypted_secret into v_url from vault.decrypted_secrets where name = 'class_media_function_url';
  if v_url is null or v_url not like '%ntypsrdwxrkanahhuixx%' then
    return query select '!'::text, 'Arrêt : cette base n''est pas reconnue comme la base de test. Rien n''a été fait.'::text, '✖'::text, ''::text; return;
  end if;
  if to_regclass('public.rouler_proposals') is null then
    return query select '!'::text, 'Arrêt : uzu-14c doit être installé.'::text, '✖'::text, ''::text; return;
  end if;

  begin   -- ======== tout ce bloc est annulé à la fin ========
  insert into auth.users (id, email, raw_user_meta_data)
  select u, 'rc-test-' || v_tag || '-' || s || '@uzu.invalid', jsonb_build_object('name', nm)
  from (values (OA, 'respa', 'Resp A'), (OB, 'respb', 'Resp B'), (K, 'karim', 'Karim Lyon'), (L, 'lea', 'Lea Bordeaux'),
               (A2, 'a2', 'Adam Memeclub'), (MI, 'mineur', 'Theo Mineur'), (H, 'masque', 'Hugo Masque'), (X3, 'x3', 'Xavier Trois'),
               (M1, 'm1', 'Mehdi Un'), (M2, 'm2', 'Marc Deux'), (RE, 'reunion', 'Rose Reunion'), (Z, 'z', 'Zoe Solo'), (Q, 'q', 'Quentin Quota'),
               (N0, 'aucun', 'Sans Profil'), (T1, 't1', 'Tina Un'), (T2, 't2', 'Tom Deux'), (T3, 't3', 'Tess Trois'), (T4, 't4', 'Tim Quatre'),
               (T5, 't5', 'Ted Cinq'), (T6, 't6', 'Tia Six'), (W1, 'w1', 'Wassim Nuit'), (W2, 'w2', 'Wendy Nuit')) t(u, s, nm);
  perform pg_temp.rc_j(OA, format('select to_jsonb(public.create_new_club(%L, %L))', 'RC club A ' || v_tag, upper('RCA-' || v_tag)));
  perform pg_temp.rc_j(OB, format('select to_jsonb(public.create_new_club(%L, %L))', 'RC club B ' || v_tag, upper('RCB-' || v_tag)));
  select academy_id into CA from public.academy_members where user_id = OA;
  select academy_id into CB from public.academy_members where user_id = OB;
  insert into public.academy_sections (academy_id, name, minors) values (CA, 'RC enfants', true) returning id into SEC;
  insert into public.academy_members (academy_id, user_id, role, display_name, section_id) values
    (CA, K, 'student', 'Karim L.', null), (CA, A2, 'student', 'Adam M.', null), (CA, MI, 'student', 'Theo M.', SEC), (CA, H, 'student', 'Hugo M.', null),
    (CB, L, 'student', 'Lea B.', null), (CB, X3, 'student', 'Xavier T.', null), (CB, M1, 'student', 'Mehdi U.', null), (CB, M2, 'student', 'Marc D.', null);
  -- Profils : tous « Tout UZU » sauf Adam (mes clubs) et Hugo (invisible) ; Karim habite Lyon, les autres Bordeaux
  perform pg_temp.rc_j(K, format('select public.rouler_activate(%L::jsonb)', act || '{"home_insee":"69123"}'));
  perform pg_temp.rc_j(L, format('select public.rouler_activate(%L::jsonb)', act || '{"home_insee":"33063","show_belt":true}'));
  perform pg_temp.rc_j(A2, format('select public.rouler_activate(%L::jsonb)', act || '{"home_insee":"33063","visibility":"clubs"}'));
  perform pg_temp.rc_j(H, format('select public.rouler_activate(%L::jsonb)', act || '{"home_insee":"33063","visibility":"hidden"}'));
  insert into public.rouler_profiles (user_id, visibility, home_insee, disciplines, intensities, adult_declared_at, consent_at, safety_ack_at)
  select u, 'uzu', '33063', '{jjb_gi,grappling_nogi}', '{technique,modere,intense}', now(), now(), now() from unnest(array[MI, X3, M1, M2, Z, Q, T1, T2, T3, T4, T5, T6, W1, W2]) u;
  insert into public.rouler_profiles (user_id, visibility, home_insee, disciplines, intensities, adult_declared_at, consent_at, safety_ack_at)
  values (RE, 'uzu', '97411', '{jjb_gi}', '{technique}', now(), now(), now());
  -- Créneaux (heure de Bordeaux, dans 2 jours) : Karim en déplacement 10:00 → 12:00, Léa 09:30 → 11:30
  insert into public.rouler_availabilities (user_id, insee, tz, is_travel, starts_at, ends_at, disciplines, intensities, places)
  values (K, '33063', 'Europe/Paris', true, public.rouler_local_ts(D, '10:00', 'Europe/Paris'), public.rouler_local_ts(D, '12:00', 'Europe/Paris'), '{jjb_gi,grappling_nogi}', '{technique,modere}', '{club,open_mat}')
  returning id into hk;
  insert into public.rouler_availabilities (user_id, insee, tz, starts_at, ends_at, disciplines, intensities, places)
  values (L, '33063', 'Europe/Paris', public.rouler_local_ts(D, '09:30', 'Europe/Paris'), public.rouler_local_ts(D, '11:30', 'Europe/Paris'), '{jjb_gi}', '{technique,modere}', '{club}')
  returning id into hl;
  insert into public.rouler_availabilities (user_id, insee, tz, starts_at, ends_at, disciplines, intensities, places)
  values (X3, '33063', 'Europe/Paris', public.rouler_local_ts(D, '18:07', 'Europe/Paris'), public.rouler_local_ts(D, '19:37', 'Europe/Paris'), '{jjb_gi,grappling_nogi}', '{technique,modere,intense}', '{club}')
  returning id into hx;
  insert into public.rouler_availabilities (user_id, insee, tz, starts_at, ends_at, disciplines, intensities, places)
  values (MI, '33063', 'Europe/Paris', public.rouler_local_ts(D, '10:00', 'Europe/Paris'), public.rouler_local_ts(D, '12:00', 'Europe/Paris'), '{jjb_gi}', '{technique}', '{club}') returning id into hmi;
  insert into public.rouler_availabilities (user_id, insee, tz, starts_at, ends_at, disciplines, intensities, places)
  values (H, '33063', 'Europe/Paris', public.rouler_local_ts(D, '10:00', 'Europe/Paris'), public.rouler_local_ts(D, '12:00', 'Europe/Paris'), '{jjb_gi}', '{technique}', '{club}') returning id into hh;
  insert into public.rouler_availabilities (user_id, insee, tz, starts_at, ends_at, disciplines, intensities, places)
  values (A2, '33063', 'Europe/Paris', public.rouler_local_ts(D, '10:00', 'Europe/Paris'), public.rouler_local_ts(D, '12:00', 'Europe/Paris'), '{jjb_gi}', '{technique}', '{club}') returning id into ha2;
  insert into public.rouler_availabilities (user_id, insee, tz, starts_at, ends_at, disciplines, intensities, places)
  values (RE, '97411', 'Indian/Reunion', public.rouler_local_ts(DR, '10:00', 'Indian/Reunion'), public.rouler_local_ts(DR, '12:00', 'Indian/Reunion'), '{jjb_gi}', '{technique}', '{club}') returning id into hre;
  insert into public.rouler_availabilities (user_id, insee, tz, starts_at, ends_at, disciplines, intensities, places)
  values (Z, '33063', 'Europe/Paris', public.rouler_local_ts(D, '14:00', 'Europe/Paris'), public.rouler_local_ts(D, '16:00', 'Europe/Paris'), '{jjb_gi}', '{technique}', '{club}') returning id into hz;
  insert into public.rouler_availabilities (user_id, insee, tz, starts_at, ends_at, disciplines, intensities, places)
  select u, '33063', 'Europe/Paris', public.rouler_local_ts(D, '14:00', 'Europe/Paris'), public.rouler_local_ts(D, '16:00', 'Europe/Paris'), '{jjb_gi}', '{technique}', '{club}'
    from unnest(array[T1, T2, T3, T4, T5, T6]) u;
  insert into public.dir_clubs (slug, name, insee, address, disciplines, origin, status)
  values (v_slug, 'RC Open Mat Bordeaux', '33063', '10 rue du Test', '{jjb_gi}', 'uzu_staff', 'published'),
         (v_slug2, 'RC Dojo Bordeaux', '33063', '2 place du Test', '{jjb_gi}', 'uzu_staff', 'published');
  base := jsonb_build_object('minutes', 90, 'discipline', 'jjb_gi', 'intensity', 'technique', 'intention', 'technique',
                             'place', jsonb_build_object('mode', 'uzu', 'slug', v_slug), 'place_ack', true);
  v_res := v_res || pg_temp.rc_l('0', 'mise en place fictive : 2 clubs, 20 personnes, Karim (Lyon, en déplacement) et Léa (Bordeaux), lieux de l''annuaire',
    CA is not null and CB is not null and hk is not null and hl is not null);

  -- ---------- Fermeture ----------
  v_res := v_res || pg_temp.rc_l('1', 'les 7 nouvelles tables sont fermées au navigateur (connecté ou non)',
    pg_temp.rc_err(K, 'select count(*) from public.rouler_proposals') is not null and pg_temp.rc_err(K, 'select count(*) from public.rouler_bookings') is not null
    and pg_temp.rc_err(K, 'select count(*) from public.rouler_contact_shares') is not null and pg_temp.rc_err(K, 'select count(*) from public.rouler_places') is not null
    and pg_temp.rc_err(K, 'select count(*) from public.rouler_proposal_events') is not null and pg_temp.rc_err(K, 'select count(*) from public.rouler_settings') is not null
    and pg_temp.rc_err(K, 'select count(*) from public.rouler_notify_off') is not null and pg_temp.rc_anon_err('select count(*) from public.rouler_proposals') is not null);
  v_res := v_res || pg_temp.rc_l('2', 'visiteur non connecté : aucune action (proposer, Mes roulages, accepter)',
    pg_temp.rc_anon_err(format('select public.rouler_propose(%L::uuid, %L::jsonb)', hl, base)) is not null
    and pg_temp.rc_anon_err('select public.rouler_rolls()') is not null
    and pg_temp.rc_anon_err(format('select public.rouler_accept(%L::uuid, 1, true)', gen_random_uuid())) is not null);
  v_res := v_res || pg_temp.rc_l('3', 'outils internes non appelables (clôture, notification, vue, lieu, horaire, rangement, revérification)',
    pg_temp.rc_err(K, format('select public.rouler_close(%L::uuid, ''expired'', null, null)', gen_random_uuid())) is not null
    and pg_temp.rc_err(K, 'select public.rouler_place_resolve(''{"mode":"tbd"}''::jsonb)') is not null
    and pg_temp.rc_err(K, 'select public.rouler_expire()') is not null
    and pg_temp.rc_err(K, format('select public.rouler_pair_ok(%L::uuid, %L::uuid)', K, L)) is not null
    and pg_temp.rc_err(K, 'select public.rouler_places_secret()') is not null
    and pg_temp.rc_err(K, format('select public.rouler_busy(%L::uuid)', L)) is not null);

  -- ---------- Recherche : la poignée du partenaire ----------
  t := pg_temp.rc_names(K, jsonb_build_object('when', 'slot', 'slot', hk));
  v_res := v_res || pg_temp.rc_l('4', 'recherche depuis le créneau de Karim : Léa (autre club, Tout UZU) avec 1 h 30 en commun ; mineur et invisible absents',
    t like '%Lea B.=90%' and t not like '%Theo%' and t not like '%Hugo%', t);

  -- ---------- Bornes de l'horaire et de la durée ----------
  v_res := v_res || pg_temp.rc_l('5', 'durées refusées : 20 min, 2 h 15, 50 min (pas au quart d''heure) ; durée sous la durée minimale ensemble',
    pg_temp.rc_prop_err(K, hl, base || jsonb_build_object('start', public.rouler_local_ts(D, '10:00', 'Europe/Paris'), 'minutes', 20)) ilike '%durée%'
    and pg_temp.rc_prop_err(K, hl, base || jsonb_build_object('start', public.rouler_local_ts(D, '10:00', 'Europe/Paris'), 'minutes', 135)) ilike '%durée%'
    and pg_temp.rc_prop_err(K, hl, base || jsonb_build_object('start', public.rouler_local_ts(D, '10:00', 'Europe/Paris'), 'minutes', 50)) ilike '%durée%'
    and pg_temp.rc_prop_err(K, hl, base || jsonb_build_object('start', public.rouler_local_ts(D, '10:00', 'Europe/Paris'), 'minutes', 60, 'min_minutes', 90)) ilike '%minimale%');
  e := pg_temp.rc_prop_err(K, hl, base || jsonb_build_object('start', public.rouler_local_ts(D, '10:30', 'Europe/Paris'), 'minutes', 75));
  v_res := v_res || pg_temp.rc_l('6', 'horaire qui dépasse la fin du temps commun (11:30) d''un quart d''heure : refusé ; début avant le temps commun refusé',
    e ilike '%temps commun%'
    and pg_temp.rc_prop_err(K, hl, base || jsonb_build_object('start', public.rouler_local_ts(D, '09:45', 'Europe/Paris'), 'minutes', 60)) ilike '%temps commun%', e);
  v_res := v_res || pg_temp.rc_l('7', 'début hors pas de 5 minutes (10:07) refusé ; heure passée refusée ; avertissement sur le lieu obligatoire',
    pg_temp.rc_prop_err(K, hl, base || jsonb_build_object('start', public.rouler_local_ts(D, '10:07', 'Europe/Paris'), 'minutes', 30)) ilike '%5 minutes%'
    and pg_temp.rc_prop_err(K, hl, base || jsonb_build_object('start', date_trunc('minute', now() - interval '1 hour'))) is not null
    and pg_temp.rc_prop_err(K, hl, (base - 'place_ack') || jsonb_build_object('start', public.rouler_local_ts(D, '10:00', 'Europe/Paris'))) ilike '%avertissement%');
  v_res := v_res || pg_temp.rc_l('8', 'discipline hors des deux créneaux (No-Gi, les deux) refusée ; intensité hors créneau, intention inconnue refusées',
    pg_temp.rc_prop_err(K, hl, base || jsonb_build_object('start', public.rouler_local_ts(D, '10:00', 'Europe/Paris'), 'discipline', 'grappling_nogi')) ilike '%discipline%'
    and pg_temp.rc_prop_err(K, hl, base || jsonb_build_object('start', public.rouler_local_ts(D, '10:00', 'Europe/Paris'), 'discipline', 'both')) ilike '%discipline%'
    and pg_temp.rc_prop_err(K, hl, base || jsonb_build_object('start', public.rouler_local_ts(D, '10:00', 'Europe/Paris'), 'intensity', 'intense')) ilike '%intensité%'
    and pg_temp.rc_prop_err(K, hl, base || jsonb_build_object('start', public.rouler_local_ts(D, '10:00', 'Europe/Paris'), 'intention', 'bagarre')) ilike '%intention%');
  e := pg_temp.rc_prop_err(K, hl, base || jsonb_build_object('start', public.rouler_local_ts(D, '10:00', 'Europe/Paris'), 'place', '{"mode":"texte","name":"chez moi"}'::jsonb));
  t := pg_temp.rc_prop_err(K, hl, base || jsonb_build_object('start', public.rouler_local_ts(D, '10:00', 'Europe/Paris'), 'place', '{"mode":"ext","source":"osm","ref":"1","name":"Chez moi","category":"dojo","exp":"9999999999"}'::jsonb));
  v_res := v_res || pg_temp.rc_l('9', 'lieu en texte libre refusé (mode inconnu, lieu extérieur sans signature, club de l''annuaire inconnu)',
    e ilike '%lieu%' and t is not null
    and pg_temp.rc_prop_err(K, hl, base || jsonb_build_object('start', public.rouler_local_ts(D, '10:00', 'Europe/Paris'), 'place', '{"mode":"uzu","slug":"club-inexistant-xyz"}'::jsonb)) ilike '%annuaire%',
    coalesce(e, 'null') || ' / ' || coalesce(t, 'null'));
  v_res := v_res || pg_temp.rc_l('10', 'aucune proposition possible vers un mineur, un profil invisible, soi-même, une poignée inconnue (même réponse partout)',
    pg_temp.rc_prop_err(K, hmi, base || jsonb_build_object('start', public.rouler_local_ts(D, '10:00', 'Europe/Paris'))) ilike '%introuvable%'
    and pg_temp.rc_prop_err(K, hh, base || jsonb_build_object('start', public.rouler_local_ts(D, '10:00', 'Europe/Paris'))) ilike '%introuvable%'
    and pg_temp.rc_prop_err(K, hk, base || jsonb_build_object('start', public.rouler_local_ts(D, '10:00', 'Europe/Paris'))) ilike '%introuvable%'
    and pg_temp.rc_prop_err(K, gen_random_uuid(), base || jsonb_build_object('start', public.rouler_local_ts(D, '10:00', 'Europe/Paris'))) ilike '%introuvable%');
  v_res := v_res || pg_temp.rc_l('11', 'un mineur ou une personne sans profil ne peut pas proposer',
    pg_temp.rc_prop_err(MI, hl, base || jsonb_build_object('start', public.rouler_local_ts(D, '10:00', 'Europe/Paris'))) ilike '%mineurs%'
    and pg_temp.rc_prop_err(N0, hl, base || jsonb_build_object('start', public.rouler_local_ts(D, '10:00', 'Europe/Paris'))) ilike '%active%');

  -- ---------- Proposition (D1 : envoyer vaut accord de l'auteur) ----------
  j := pg_temp.rc_prop(K, hl, base || jsonb_build_object('start', public.rouler_local_ts(D, '10:00', 'Europe/Paris'), 'client_key', 'cle-karim-' || v_tag));
  pid := (j->'roll'->>'id')::uuid;
  v_res := v_res || pg_temp.rc_l('12', 'Karim propose 10:00 → 11:30, Gi, technique, à l''open mat de l''annuaire : en attente, version 1, rien de réservé',
    j->>'ok' = 'true' and j->'roll'->>'state' = 'pending' and (j->'roll'->>'version')::int = 1 and j->'roll'->>'role' = 'author'
    and (j->'roll'->>'minutes')::int = 90 and j->'roll'->'place'->>'name' = 'RC Open Mat Bordeaux' and j->'roll'->'place'->>'external' = 'false'
    and not exists (select 1 from public.rouler_bookings where proposal_id = pid), j::text);
  j2 := pg_temp.rc_prop(K, hl, base || jsonb_build_object('start', public.rouler_local_ts(D, '10:00', 'Europe/Paris'), 'client_key', 'cle-karim-' || v_tag));
  v_res := v_res || pg_temp.rc_l('13', 'même envoi reçu deux fois (même clé) : même proposition, aucun doublon', j2->'roll'->>'id' = pid::text
    and (select count(*) from public.rouler_proposals where opener = K) = 1, j2::text);
  e := pg_temp.rc_prop_err(K, hl, base || jsonb_build_object('start', public.rouler_local_ts(D, '10:15', 'Europe/Paris'), 'minutes', 60));
  v_res := v_res || pg_temp.rc_l('14', 'une seule proposition en attente par paire', e ilike '%déjà en cours%', e);
  select * into j from (select jsonb_agg(to_jsonb(x)) from public.notifications x where x.user_id = L and x.kind = 'roulage') q;
  v_res := v_res || pg_temp.rc_l('15', 'Léa reçoit une notification « Roulages » qui ouvre la proposition ; ni nom, ni lieu, ni numéro dedans ; Karim n''en reçoit pas',
    jsonb_array_length(j) = 1 and j->0->>'url' = 'roulage:' || pid and j->0->>'title' = 'Nouvelle proposition de roulage'
    and (j->0->>'body') not ilike '%karim%' and (j->0->>'body') not ilike '%open mat%' and pg_temp.rc_notifs(K, 'recu') = 0, j::text);
  j := pg_temp.rc_roll(L, pid);
  v_res := v_res || pg_temp.rc_l('16', 'vue de Léa : à elle de répondre (accepter, autre horaire, refuser), pas de retrait ; prénom et initiale de Karim seulement',
    j->>'role' = 'target' and (j->'can'->>'accept')::boolean and (j->'can'->>'counter')::boolean and (j->'can'->>'decline')::boolean
    and not (j->'can'->>'withdraw')::boolean and j->'other'->>'name' = 'Karim L.' and jsonb_array_length(j->'checks') = 5, j::text);
  j := pg_temp.rc_j(L, 'select public.rouler_rolls()');
  v_res := v_res || pg_temp.rc_l('17', 'aucun identifiant de compte dans « Mes roulages » ni dans la recherche',
    position(K::text in j::text) = 0 and position(L::text in j::text) = 0 and (j->>'to_answer')::int = 1
    and position(L::text in pg_temp.rc_j(K, format('select public.rouler_search(%L::jsonb)', jsonb_build_object('when', 'slot', 'slot', hk)))::text) = 0, left(j::text, 200));
  v_res := v_res || pg_temp.rc_l('18', 'rôles respectés : Léa ne peut pas retirer, Karim ne peut ni accepter ni proposer un autre horaire sur sa propre proposition',
    pg_temp.rc_err(L, format('select public.rouler_withdraw(%L::uuid)', pid)) ilike '%dernière proposition%'
    and pg_temp.rc_err(K, format('select public.rouler_accept(%L::uuid, 1, true)', pid)) ilike '%autre personne%'
    and pg_temp.rc_err(K, format('select public.rouler_counter(%L::uuid, %L::jsonb)', pid, base || jsonb_build_object('version', 1, 'start', public.rouler_local_ts(D, '10:30', 'Europe/Paris'), 'minutes', 60))) ilike '%autre personne%');

  j := pg_temp.rc_roll(L, pid);
  v_res := v_res || pg_temp.rc_l('16b', 'temps commun pour « autre horaire » ou « modifier » : 10:00 → 11:30 heure du lieu, Gi seulement, donné aux deux personnes',
    to_char((j->'window'->>'start')::timestamptz at time zone 'Europe/Paris', 'HH24:MI') = '10:00' and to_char((j->'window'->>'end')::timestamptz at time zone 'Europe/Paris', 'HH24:MI') = '11:30' and j->'window'->'disciplines' = '["jjb_gi"]'::jsonb and pg_temp.rc_roll(K, pid)->'window' = j->'window', (j->'window')::text);

  -- ---------- Autres horaires (D2) ----------
  j := pg_temp.rc_j(L, format('select public.rouler_counter(%L::uuid, %L::jsonb)', pid, base || jsonb_build_object('version', 1, 'start', public.rouler_local_ts(D, '10:30', 'Europe/Paris'), 'minutes', 60, 'client_key', 'cle-lea-1-' || v_tag)));
  v_res := v_res || pg_temp.rc_l('19', 'Léa propose 10:30 → 11:30 : version 2, rôles inversés, 1 aller-retour sur 3, Karim prévenu',
    j->'roll'->>'state' = 'pending' and (j->'roll'->>'version')::int = 2 and j->'roll'->>'role' = 'author' and (j->'roll'->>'counters')::int = 1
    and pg_temp.rc_notifs(K, 'contre') = 1, j::text);
  j := pg_temp.rc_j(L, format('select public.rouler_counter(%L::uuid, %L::jsonb)', pid, base || jsonb_build_object('version', 1, 'start', public.rouler_local_ts(D, '10:30', 'Europe/Paris'), 'minutes', 60, 'client_key', 'cle-lea-1-' || v_tag)));
  v_res := v_res || pg_temp.rc_l('20', 'même autre horaire reçu deux fois : rien ne change (toujours version 2)', (j->'roll'->>'version')::int = 2
    and (select version from public.rouler_proposals where id = pid) = 2, j::text);
  e := pg_temp.rc_err(K, format('select public.rouler_accept(%L::uuid, 1, true)', pid));
  v_res := v_res || pg_temp.rc_l('21', 'Karim ne peut pas accepter l''ancienne version 1', e ilike '%a changé%', e);
  j := pg_temp.rc_j(K, format('select public.rouler_counter(%L::uuid, %L::jsonb)', pid, base || jsonb_build_object('version', 2, 'start', public.rouler_local_ts(D, '10:30', 'Europe/Paris'), 'minutes', 60, 'place', '{"mode":"tbd"}'::jsonb)));
  e := pg_temp.rc_err(L, format('select public.rouler_accept(%L::uuid, 3, true)', pid));
  v_res := v_res || pg_temp.rc_l('22', 'version 3 « à convenir » : pas de confirmation possible sans lieu précis (D5)',
    (j->'roll'->>'version')::int = 3 and j->'roll'->'place'->>'mode' = 'tbd' and e ilike '%lieu%' and not (pg_temp.rc_roll(L, pid)->'can'->>'accept')::boolean, coalesce(e, j::text));
  e := pg_temp.rc_err(L, format('select public.rouler_counter(%L::uuid, %L::jsonb)', pid, base || jsonb_build_object('version', 3, 'start', public.rouler_local_ts(D, '10:30', 'Europe/Paris'), 'minutes', 60, 'place', '{"mode":"tbd"}'::jsonb)));
  j := pg_temp.rc_j(L, format('select public.rouler_counter(%L::uuid, %L::jsonb)', pid, base || jsonb_build_object('version', 3, 'start', public.rouler_local_ts(D, '10:30', 'Europe/Paris'), 'minutes', 60)));
  v_res := v_res || pg_temp.rc_l('23', 'dernier autre horaire possible : lieu précis obligatoire ; version 4 avec l''open mat',
    e ilike '%lieu précis%' and (j->'roll'->>'version')::int = 4 and (j->'roll'->>'counters')::int = 3, coalesce(e, '') || j::text);
  e := pg_temp.rc_err(K, format('select public.rouler_counter(%L::uuid, %L::jsonb)', pid, base || jsonb_build_object('version', 4, 'start', public.rouler_local_ts(D, '10:30', 'Europe/Paris'), 'minutes', 60)));
  v_res := v_res || pg_temp.rc_l('24', 'quatrième autre horaire refusé', e ilike '%limite%', e);

  -- ---------- Acceptation (D1) ----------
  e := pg_temp.rc_err(K, format('select public.rouler_accept(%L::uuid, 4, false)', pid));
  v_res := v_res || pg_temp.rc_l('25', 'acceptation sans avertissement sur le lieu refusée', e ilike '%avertissement%', e);
  j := pg_temp.rc_j(K, format('select public.rouler_accept(%L::uuid, 4, true)', pid));
  v_res := v_res || pg_temp.rc_l('26', 'Karim accepte la version 4 : revérification complète réussie, roulage confirmé, temps réservé pour les deux, Léa prévenue',
    j->>'ok' = 'true' and j->'roll'->>'state' = 'confirmed' and (select bool_and((x->>'ok')::boolean) from jsonb_array_elements(j->'checks') x)
    and (select count(*) from public.rouler_bookings where proposal_id = pid) = 2 and pg_temp.rc_notifs(L, 'confirme') = 1, j::text);
  j := pg_temp.rc_j(K, format('select public.rouler_accept(%L::uuid, 4, true)', pid));
  v_res := v_res || pg_temp.rc_l('27', 'même acceptation reçue deux fois : même réponse, aucune double réservation',
    j->>'ok' = 'true' and (select count(*) from public.rouler_bookings where proposal_id = pid) = 2 and pg_temp.rc_notifs(L, 'confirme') = 1, j::text);
  v_res := v_res || pg_temp.rc_l('28', 'après confirmation : plus de refus, de retrait ni d''autre horaire',
    pg_temp.rc_err(L, format('select public.rouler_decline(%L::uuid)', pid)) is not null and pg_temp.rc_err(L, format('select public.rouler_withdraw(%L::uuid)', pid)) is not null
    and pg_temp.rc_err(L, format('select public.rouler_counter(%L::uuid, %L::jsonb)', pid, base || jsonb_build_object('version', 4))) is not null);

  -- ---------- Temps restant (D4) ----------
  t := pg_temp.rc_names(K, jsonb_build_object('when', 'slot', 'slot', hk));
  v_res := v_res || pg_temp.rc_l('29', 'temps restant : Léa reste proposée sur le morceau continu 10:00 → 10:30 (30 min), jamais 30 + 30 additionnés',
    t like '%Lea B.=30%', t);
  t := pg_temp.rc_names(K, jsonb_build_object('when', 'slot', 'slot', hk, 'minutes', 60));
  v_res := v_res || pg_temp.rc_l('30', 'avec 1 h ensemble demandée, Léa n''apparaît plus', t not like '%Lea%', t);
  insert into public.rouler_availabilities (user_id, insee, tz, starts_at, ends_at, disciplines, intensities, places)
  values (M1, '33063', 'Europe/Paris', public.rouler_local_ts(D, '10:00', 'Europe/Paris'), public.rouler_local_ts(D, '12:00', 'Europe/Paris'), '{jjb_gi}', '{technique}', '{club}');
  e := pg_temp.rc_prop_err(M1, hk, base || jsonb_build_object('start', public.rouler_local_ts(D, '10:45', 'Europe/Paris'), 'minutes', 30));
  j := pg_temp.rc_prop(M1, hk, base || jsonb_build_object('start', public.rouler_local_ts(D, '11:30', 'Europe/Paris'), 'minutes', 30));
  v_res := v_res || pg_temp.rc_l('31', 'Karim déjà confirmé 10:30 → 11:30 : proposition à 10:45 refusée, à 11:30 (borne réelle du temps libre) acceptée',
    e ilike '%confirmé%' and j->>'ok' = 'true', coalesce(e, '') || j::text);
  pid2 := (j->'roll'->>'id')::uuid;
  e := null;
  begin
    insert into public.rouler_bookings (proposal_id, user_id, during) values (pid2, K, tstzrange(public.rouler_local_ts(D, '11:00', 'Europe/Paris'), public.rouler_local_ts(D, '11:45', 'Europe/Paris')));
  exception when exclusion_violation then e := 'exclusion';
  end;
  v_res := v_res || pg_temp.rc_l('32', 'garantie de la base : une période qui chevauche un roulage confirmé de la même personne est refusée (contrainte d''exclusion)', e = 'exclusion', coalesce(e, 'acceptée !'));

  -- ---------- Deux acceptations qui se chevauchent ----------
  insert into public.rouler_availabilities (user_id, insee, tz, starts_at, ends_at, disciplines, intensities, places)
  select u, '33063', 'Europe/Paris', public.rouler_local_ts(D, '18:00', 'Europe/Paris'), public.rouler_local_ts(D, '20:00', 'Europe/Paris'), '{jjb_gi}', '{technique}', '{club}'
    from unnest(array[M1, M2]) u;
  j := pg_temp.rc_prop(M1, hx, base || jsonb_build_object('start', public.rouler_local_ts(D, '18:07', 'Europe/Paris'), 'minutes', 60));
  pid3 := (j->'roll'->>'id')::uuid;
  j2 := pg_temp.rc_prop(M2, hx, base || jsonb_build_object('start', public.rouler_local_ts(D, '18:30', 'Europe/Paris'), 'minutes', 60));
  pid4 := (j2->'roll'->>'id')::uuid;
  v_res := v_res || pg_temp.rc_l('33', 'début sur la borne réelle du temps commun (18:07) accepté ; deux propositions à Xavier sur des horaires qui se chevauchent',
    pid3 is not null and pid4 is not null, j::text || j2::text);
  j := pg_temp.rc_j(X3, format('select public.rouler_accept(%L::uuid, 1, true)', pid3));
  j2 := pg_temp.rc_j(X3, format('select public.rouler_accept(%L::uuid, 1, true)', pid4));
  v_res := v_res || pg_temp.rc_l('34', 'deux acceptations qui se chevauchent pour la même personne : une seule confirmée, l''autre expire et les deux sont prévenus',
    j->>'ok' = 'true' and j2->>'ok' = 'false' and j2->>'reason' = 'busy' and j2->'roll'->>'state' = 'expired'
    and (select status from public.rouler_proposals where id = pid4) = 'expired' and pg_temp.rc_notifs(M2, 'expire') = 1 and pg_temp.rc_notifs(X3, 'expire') = 1
    and exists (select 1 from jsonb_array_elements(j2->'checks') x where x->>'k' = 'disponible' and x->>'ok' = 'false'), j2::text);

  -- ---------- Numéro de téléphone (D3) ----------
  v_res := v_res || pg_temp.rc_l('35', 'partage du numéro impossible avant confirmation, numéro invalide refusé',
    pg_temp.rc_err(M1, format('select public.rouler_share_contact(%L::uuid, ''0612345678'')', pid2)) ilike '%confirmé%'
    and pg_temp.rc_err(L, format('select public.rouler_share_contact(%L::uuid, ''12'')', pid)) ilike '%invalide%');
  perform pg_temp.rc_j(L, format('select public.rouler_share_contact(%L::uuid, ''06 12 34 56 78'')', pid));
  j := pg_temp.rc_roll(K, pid); j2 := pg_temp.rc_roll(L, pid);
  v_res := v_res || pg_temp.rc_l('36', 'Léa seule a partagé : Karim ne voit pas son numéro (réciprocité), Léa voit le sien',
    j->'phone'->'other' = 'null'::jsonb and j2->'phone'->>'mine' = '+33612345678' and j2->'phone'->'other' = 'null'::jsonb, j::text);
  perform pg_temp.rc_j(K, format('select public.rouler_share_contact(%L::uuid, ''+33 7 00 00 00 01'')', pid));
  j := pg_temp.rc_roll(K, pid);
  v_res := v_res || pg_temp.rc_l('37', 'les deux ont partagé : chacun voit le numéro de l''autre ; la notification ne contient aucun numéro',
    j->'phone'->>'other' = '+33612345678' and pg_temp.rc_roll(L, pid)->'phone'->>'other' = '+33700000001' and pg_temp.rc_notifs(K, 'numero') = 1
    and not exists (select 1 from public.notifications where user_id in (K, L) and (body ~ '[0-9]{2} ?[0-9]{2} ?[0-9]{2} ?[0-9]{2}' or body like '%+33%')), j::text);
  perform pg_temp.rc_j(L, format('select public.rouler_unshare_contact(%L::uuid)', pid));
  v_res := v_res || pg_temp.rc_l('38', 'Léa retire son numéro : Karim ne le voit plus', pg_temp.rc_roll(K, pid)->'phone'->'other' = 'null'::jsonb);

  -- ---------- Annulation et restitution du temps ----------
  j := pg_temp.rc_j(K, format('select public.rouler_cancel(%L::uuid)', pid));
  t := pg_temp.rc_names(K, jsonb_build_object('when', 'slot', 'slot', hk));
  v_res := v_res || pg_temp.rc_l('39', 'Karim annule : roulage annulé, temps restitué (Léa de nouveau 1 h 30), numéros effacés, Léa prévenue',
    j->'roll'->>'state' = 'cancelled' and not exists (select 1 from public.rouler_bookings where proposal_id = pid)
    and not exists (select 1 from public.rouler_contact_shares where proposal_id = pid) and pg_temp.rc_notifs(L, 'annule') = 1 and t like '%Lea B.=90%', t || j::text);

  -- ---------- Refus, délai avant de relancer, retrait ----------
  j := pg_temp.rc_prop(K, hl, base || jsonb_build_object('start', public.rouler_local_ts(D, '10:00', 'Europe/Paris'), 'minutes', 60));
  pid := (j->'roll'->>'id')::uuid;
  j := pg_temp.rc_j(L, format('select public.rouler_decline(%L::uuid, 1)', pid));
  e := pg_temp.rc_prop_err(K, hl, base || jsonb_build_object('start', public.rouler_local_ts(D, '10:00', 'Europe/Paris'), 'minutes', 60));
  j2 := pg_temp.rc_prop(L, hk, base || jsonb_build_object('start', public.rouler_local_ts(D, '10:00', 'Europe/Paris'), 'minutes', 60));
  v_res := v_res || pg_temp.rc_l('40', 'Léa refuse (sans motif) : Karim prévenu, ne peut pas la relancer pendant 7 jours ; Léa peut proposer elle-même',
    j->'roll'->>'state' = 'declined' and pg_temp.rc_notifs(K, 'refuse') = 1 and e ilike '%refusé%' and j2->>'ok' = 'true', coalesce(e, '') || j2::text);
  pid := (j2->'roll'->>'id')::uuid;
  j := pg_temp.rc_j(L, format('select public.rouler_withdraw(%L::uuid, 1)', pid));
  v_res := v_res || pg_temp.rc_l('41', 'Léa retire sa proposition : retirée, Karim prévenu', j->'roll'->>'state' = 'withdrawn' and pg_temp.rc_notifs(K, 'retire') = 1, j::text);

  -- ---------- Quotas ----------
  update public.rouler_settings set sent_pending = 3;
  for ht in select a.id from public.rouler_availabilities a where a.user_id in (T1, T2, T3) order by a.user_id loop
    perform pg_temp.rc_prop(Q, ht, base || jsonb_build_object('start', public.rouler_local_ts(D, '14:00', 'Europe/Paris'), 'minutes', 60));
  end loop;
  select id into ht from public.rouler_availabilities where user_id = T4;
  e := pg_temp.rc_prop_err(Q, ht, base || jsonb_build_object('start', public.rouler_local_ts(D, '14:00', 'Europe/Paris'), 'minutes', 60));
  v_res := v_res || pg_temp.rc_l('42', 'quota réglable : envoyées en attente (réglé à 3) → la 4e est refusée', e ilike '%en attente%', e);
  update public.rouler_settings set sent_pending = 5, per_day = 4;
  select id into ht from public.rouler_availabilities where user_id = T5;
  perform pg_temp.rc_prop(Q, ht, base || jsonb_build_object('start', public.rouler_local_ts(D, '14:00', 'Europe/Paris'), 'minutes', 60));
  select id into ht from public.rouler_availabilities where user_id = T6;
  e := pg_temp.rc_prop_err(Q, ht, base || jsonb_build_object('start', public.rouler_local_ts(D, '14:00', 'Europe/Paris'), 'minutes', 60));
  v_res := v_res || pg_temp.rc_l('43', 'quota réglable : nouvelles propositions par jour (réglé à 4) → la 5e est refusée', e ilike '%par jour%', e);
  update public.rouler_settings set per_day = 10;
  insert into public.rouler_proposals (user_lo, user_hi, opener, author, target, starts_at, ends_at, tz, discipline, intensity, intention, place_mode,
                                       status, closed_reason, closed_at, created_at)
  select least(Z, T6), greatest(Z, T6), Z, Z, T6, now() - interval '3 days', now() - interval '3 days' + interval '1 hour', 'Europe/Paris', 'jjb_gi', 'technique', 'libre', 'tbd',
         'expired', 'timeout', now() - interval '3 days', now() - (g || ' days')::interval from generate_series(4, 6) g;
  e := pg_temp.rc_prop_err(Z, ht, base || jsonb_build_object('start', public.rouler_local_ts(D, '14:00', 'Europe/Paris'), 'minutes', 60));
  v_res := v_res || pg_temp.rc_l('44', '3 propositions restées sans réponse en 30 jours vers la même personne : la suivante est refusée', e ilike '%pas répondu%', e);

  -- ---------- Expiration (jamais de confirmation par défaut) ----------
  select id into pid from public.rouler_proposals where opener = Q and target = T1;
  update public.rouler_proposals set starts_at = now() - interval '5 minutes', ends_at = now() + interval '55 minutes' where id = pid;
  j := pg_temp.rc_roll(Q, pid);
  v_res := v_res || pg_temp.rc_l('45', 'aucune réponse jusqu''au début : affichée expirée immédiatement (heure du serveur), non acceptable',
    j->>'state' = 'expired' and j->>'reason' = 'timeout' and pg_temp.rc_j(T1, format('select public.rouler_accept(%L::uuid, 1, true)', pid))->>'ok' = 'false', (j->>'state') || '/' || coalesce(j->>'reason', 'null'));
  select id into pid2 from public.rouler_proposals where opener = Q and target = T2;
  update public.rouler_availabilities set status = 'ended' where user_id = T2;
  j := pg_temp.rc_j(T2, format('select public.rouler_accept(%L::uuid, 1, true)', pid2));
  v_res := v_res || pg_temp.rc_l('46', 'le partenaire arrête son créneau avant d''accepter : acceptation refusée, proposition expirée, rien de réservé',
    j->>'ok' = 'false' and j->>'reason' = 'slot' and not exists (select 1 from public.rouler_bookings where proposal_id = pid2) and pg_temp.rc_notifs(Q, 'expire') >= 1, j::text);
  j := public.rouler_expire();
  v_res := v_res || pg_temp.rc_l('47', 'tâche planifiée : range la proposition expirée (raison « sans réponse »), ne confirme jamais',
    (select status || '/' || closed_reason from public.rouler_proposals where id = pid) = 'expired/timeout'
    and not exists (select 1 from public.rouler_proposals where opener = Q and status = 'confirmed'), j::text);

  -- ---------- Sécurité à chaque étape ----------
  select id into pid from public.rouler_proposals where opener = Q and target = T3;
  insert into public.academy_members (academy_id, user_id, role, display_name, section_id) values (CA, T3, 'student', 'Tess T.', SEC);
  j := pg_temp.rc_roll(Q, pid);
  e := pg_temp.rc_err(T3, format('select public.rouler_accept(%L::uuid, 1, true)', pid));
  v_res := v_res || pg_temp.rc_l('48', 'la destinataire rejoint un groupe de mineurs : proposition expirée (sécurité), acceptation impossible',
    j->>'state' = 'expired' and j->>'reason' = 'safety' and e ilike '%mineurs%', coalesce(e, '') || j::text);
  select id into pid from public.rouler_proposals where opener = Q and target = T4;
  if pid is null then
    select id into ht from public.rouler_availabilities where user_id = T4;
    pid := (pg_temp.rc_prop(Q, ht, base || jsonb_build_object('start', public.rouler_local_ts(D, '14:00', 'Europe/Paris'), 'minutes', 60))->'roll'->>'id')::uuid;
  end if;
  update public.rouler_profiles set visibility = 'hidden' where user_id = T4;
  e := pg_temp.rc_err(T4, format('select public.rouler_accept(%L::uuid, 1, true)', pid));
  v_res := v_res || pg_temp.rc_l('49', 'profil devenu invisible : ni réponse ni réception', e ilike '%invisible%' and pg_temp.rc_roll(Q, pid)->>'state' = 'expired', e);
  j := pg_temp.rc_prop(A2, hk, base || jsonb_build_object('start', public.rouler_local_ts(D, '10:00', 'Europe/Paris'), 'minutes', 30));
  v_res := v_res || pg_temp.rc_l('50', 'même club en visibilité « mes clubs » : proposition possible (règle de l''étape 2)', j->>'ok' = 'true', j::text);
  pid := (j->'roll'->>'id')::uuid;

  -- ---------- Blocage et signalement depuis une proposition ----------
  -- Léa avait refusé : délai de 7 jours levé pour la suite
  update public.rouler_proposals set closed_at = now() - interval '8 days' where status = 'declined' and closed_by = L;
  j := pg_temp.rc_prop(K, hl, base || jsonb_build_object('start', public.rouler_local_ts(D, '10:30', 'Europe/Paris'), 'minutes', 60));
  e := pg_temp.rc_err(L, format('select public.rouler_report(%L::uuid, ''inapproprie'')', (j->'roll'->>'id')));
  v_res := v_res || pg_temp.rc_l('51', 'signalement depuis une proposition : enregistré pour Karim (même circuit que l''étape 2)',
    e is null and exists (select 1 from public.rouler_reports where reporter_id = L and target_id = K), coalesce(e, ''));
  pid2 := (j->'roll'->>'id')::uuid;
  perform pg_temp.rc_j(L, format('select public.rouler_accept(%L::uuid, 1, true)', pid2));
  j := pg_temp.rc_j(L, format('select to_jsonb(public.rouler_block(%L::uuid))', pid2));
  j2 := pg_temp.rc_roll(K, pid2);
  v_res := v_res || pg_temp.rc_l('52', 'blocage après confirmation : roulage annulé pour les deux, « annulé » sans motif côté Karim, Léa invisible pour lui',
    (select status from public.rouler_proposals where id = pid2) = 'cancelled' and j2->>'state' = 'cancelled' and coalesce(j2->>'reason', '') not ilike '%bloc%'
    and position('bloc' in (select string_agg(title || body, ' ') from public.notifications where user_id = K)) = 0
    and pg_temp.rc_names(K, jsonb_build_object('when', 'slot', 'slot', hk)) not like '%Lea%'
    and pg_temp.rc_prop_err(K, hl, base || jsonb_build_object('start', public.rouler_local_ts(D, '10:00', 'Europe/Paris'), 'minutes', 30)) ilike '%introuvable%', j2::text);

  -- ---------- Lieux extérieurs signés (D5) ----------
  v_secret := public.rouler_places_secret();
  if v_secret is null then perform vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'rouler_places_secret'); v_secret := public.rouler_places_secret(); end if;
  v_ext := jsonb_build_object('mode', 'ext', 'source', 'data_es', 'ref', 'E033' || v_tag, 'name', 'Gymnase du Test', 'category', 'gymnase',
           'address', '1 avenue du Stade', 'city', 'Bordeaux', 'insee', '33063', 'lat', '44.83780', 'lon', '-0.57918', 'hours', '', 'url', '',
           'exp', (extract(epoch from now())::bigint + 600)::text);
  v_ext := v_ext || jsonb_build_object('sig', public.rouler_place_sig(v_ext, v_secret));
  insert into public.rouler_availabilities (user_id, insee, tz, starts_at, ends_at, disciplines, intensities, places)
  values (M2, '33063', 'Europe/Paris', public.rouler_local_ts(D, '14:00', 'Europe/Paris'), public.rouler_local_ts(D, '16:00', 'Europe/Paris'), '{jjb_gi}', '{technique}', '{club}');
  e := pg_temp.rc_prop_err(M2, hz, base || jsonb_build_object('start', public.rouler_local_ts(D, '14:00', 'Europe/Paris'), 'minutes', 60,
         'place', v_ext || '{"name":"Chez moi"}'));
  t := pg_temp.rc_prop_err(M2, hz, base || jsonb_build_object('start', public.rouler_local_ts(D, '14:00', 'Europe/Paris'), 'minutes', 60,
         'place', v_ext || jsonb_build_object('exp', (extract(epoch from now())::bigint - 10)::text)));
  j := pg_temp.rc_prop(M2, hz, base || jsonb_build_object('start', public.rouler_local_ts(D, '14:00', 'Europe/Paris'), 'minutes', 60, 'place', v_ext));
  pid3 := (j->'roll'->>'id')::uuid;
  v_res := v_res || pg_temp.rc_l('53', 'établissement extérieur : signé par le site → accepté, marqué « hors annuaire » ; nom modifié ou recherche périmée → refusés',
    e ilike '%invalide%' and t ilike '%ancienne%' and j->>'ok' = 'true' and j->'roll'->'place'->>'external' = 'true' and j->'roll'->'place'->>'name' = 'Gymnase du Test'
    and (j->'roll'->'place'->>'km')::numeric < 5 and not exists (select 1 from public.dir_clubs where name = 'Gymnase du Test'), coalesce(e, '') || coalesce(t, '') || j::text);
  update public.dir_clubs set status = 'hidden' where slug = v_slug;
  j := pg_temp.rc_j(K, format('select public.rouler_accept(%L::uuid, 1, true)', pid));
  v_res := v_res || pg_temp.rc_l('54', 'club retiré de l''annuaire avant l''acceptation : rien n''est confirmé (lieu)',
    j->>'ok' = 'false' and j->>'reason' = 'place', j::text);
  update public.dir_clubs set status = 'published' where slug = v_slug;

  -- ---------- La Réunion ----------
  j := pg_temp.rc_prop(K, hre, base || jsonb_build_object('start', public.rouler_local_ts(DR, '10:00', 'Indian/Reunion'), 'minutes', 60));
  v_res := v_res || pg_temp.rc_l('55', 'roulage à La Réunion proposé depuis la métropole : enregistré à l''heure universelle juste, affiché à l''heure de La Réunion',
    j->'roll'->>'tz' = 'Indian/Reunion' and ((j->'roll'->>'starts_at')::timestamptz at time zone 'Indian/Reunion')::time = '10:00'
    and (select body from public.notifications where user_id = RE and kind = 'roulage' order by id desc limit 1) like '%à 10:00%', j::text);

  -- ---------- Minuit, débuts toutes les 5 min, modification de sa proposition, accès d'autrui, contournements ----------
  insert into public.rouler_availabilities (user_id, insee, tz, starts_at, ends_at, disciplines, intensities, places)
  values (W1, '33063', 'Europe/Paris', public.rouler_local_ts(D, '23:00', 'Europe/Paris'), public.rouler_local_ts((D::date + 1)::text, '01:30', 'Europe/Paris'), '{jjb_gi}', '{technique}', '{club}')
  returning id into hw1;
  insert into public.rouler_availabilities (user_id, insee, tz, starts_at, ends_at, disciplines, intensities, places)
  values (W2, '33063', 'Europe/Paris', public.rouler_local_ts(D, '23:00', 'Europe/Paris'), public.rouler_local_ts((D::date + 1)::text, '01:30', 'Europe/Paris'), '{jjb_gi}', '{technique}', '{club}')
  returning id into hw2;
  e := pg_temp.rc_prop_err(W1, hw2, base || jsonb_build_object('start', public.rouler_local_ts(D, '23:07', 'Europe/Paris'), 'minutes', 60));
  j := pg_temp.rc_prop(W1, hw2, base || jsonb_build_object('start', public.rouler_local_ts(D, '23:05', 'Europe/Paris'), 'minutes', 90, 'client_key', 'cle-nuit-' || v_tag));
  pid := (j->'roll'->>'id')::uuid;
  v_res := v_res || pg_temp.rc_l('55b', 'débuts toutes les 5 minutes : 23:05 accepté, 23:07 refusé', e ilike '%5 minutes%' and j->>'ok' = 'true', coalesce(e, 'null') || j::text);
  v_res := v_res || pg_temp.rc_l('55c', 'passage à minuit : 23:05 → 00:35, la fin tombe le lendemain (heure du lieu), durée 1 h 30',
    to_char((j->'roll'->>'starts_at')::timestamptz at time zone 'Europe/Paris', 'YYYY-MM-DD HH24:MI') = D || ' 23:05'
    and to_char((j->'roll'->>'ends_at')::timestamptz at time zone 'Europe/Paris', 'YYYY-MM-DD HH24:MI') = (D::date + 1)::text || ' 00:35'
    and (j->'roll'->>'minutes')::int = 90, j::text);
  t := (pg_temp.rc_j(W1, format('select public.rouler_search(%L::jsonb)', jsonb_build_object('when', 'slot', 'slot', hw1)))->'results'->0->>'pending_id');
  v_res := v_res || pg_temp.rc_l('55d', 'recherche : la proposition en cours avec ce partenaire est signalée (pour la modifier ou la retirer)', t = pid::text, coalesce(t, 'null'));
  e := pg_temp.rc_prop_err(W1, hw2, base || jsonb_build_object('start', public.rouler_local_ts((D::date + 1)::text, '00:00', 'Europe/Paris'), 'minutes', 30));
  v_res := v_res || pg_temp.rc_l('55e', 'deuxième proposition à la même personne, même sur un autre horaire, refusée : modifier ou retirer l''existante', e ilike '%modifie-la ou retire-la%', e);
  j := pg_temp.rc_j(W1, format('select public.rouler_amend(%L::uuid, %L::jsonb)', pid, base || jsonb_build_object('version', 1, 'start', public.rouler_local_ts(D, '23:30', 'Europe/Paris'), 'minutes', 60, 'client_key', 'cle-modif-' || v_tag)));
  j2 := pg_temp.rc_j(W1, format('select public.rouler_amend(%L::uuid, %L::jsonb)', pid, base || jsonb_build_object('version', 1, 'start', public.rouler_local_ts(D, '23:30', 'Europe/Paris'), 'minutes', 60, 'client_key', 'cle-modif-' || v_tag)));
  v_res := v_res || pg_temp.rc_l('55f', 'modification par l''auteur : version 2, rôles inchangés, toujours une seule proposition, destinataire prévenu ; même envoi deux fois sans effet',
    (j->'roll'->>'version')::int = 2 and j->'roll'->>'role' = 'author' and (j2->'roll'->>'version')::int = 2
    and (select count(*) from public.rouler_proposals where opener = W1) = 1 and pg_temp.rc_notifs(W2, 'modifie') = 1, j::text);
  e := pg_temp.rc_err(W2, format('select public.rouler_accept(%L::uuid, 1, true)', pid));
  t := pg_temp.rc_err(W2, format('select public.rouler_amend(%L::uuid, %L::jsonb)', pid, base || jsonb_build_object('version', 2, 'start', public.rouler_local_ts(D, '23:30', 'Europe/Paris'), 'minutes', 60)));
  v_res := v_res || pg_temp.rc_l('55g', 'l''ancienne version n''est plus acceptable ; le destinataire ne peut pas modifier (il propose un autre horaire)',
    e ilike '%a changé%' and t ilike '%dernière proposition%', coalesce(e, '') || ' / ' || coalesce(t, ''));
  perform pg_temp.rc_j(W1, format('select public.rouler_amend(%L::uuid, %L::jsonb)', pid, base || jsonb_build_object('version', 2, 'start', public.rouler_local_ts(D, '23:15', 'Europe/Paris'), 'minutes', 60)));
  perform pg_temp.rc_j(W1, format('select public.rouler_amend(%L::uuid, %L::jsonb)', pid, base || jsonb_build_object('version', 3, 'start', public.rouler_local_ts(D, '23:20', 'Europe/Paris'), 'minutes', 60)));
  e := pg_temp.rc_err(W1, format('select public.rouler_amend(%L::uuid, %L::jsonb)', pid, base || jsonb_build_object('version', 4, 'start', public.rouler_local_ts(D, '23:25', 'Europe/Paris'), 'minutes', 60)));
  v_res := v_res || pg_temp.rc_l('55h', 'quatrième modification refusée', e ilike '%limite%', e);
  v_res := v_res || pg_temp.rc_l('55i', 'personne extérieure à la proposition : ni lecture, ni acceptation, ni annulation, ni modification, ni numéro (même réponse « introuvable »)',
    pg_temp.rc_err(K, format('select public.rouler_roll(%L::uuid)', pid)) ilike '%introuvable%'
    and pg_temp.rc_err(K, format('select public.rouler_accept(%L::uuid, 4, true)', pid)) ilike '%introuvable%'
    and pg_temp.rc_err(K, format('select public.rouler_cancel(%L::uuid)', pid)) ilike '%introuvable%'
    and pg_temp.rc_err(K, format('select public.rouler_amend(%L::uuid, %L::jsonb)', pid, base || jsonb_build_object('version', 4))) ilike '%introuvable%'
    and pg_temp.rc_err(K, format('select public.rouler_share_contact(%L::uuid, ''0612345678'')', pid)) ilike '%introuvable%'
    and pg_temp.rc_err(K, format('select public.rouler_decline(%L::uuid)', pid)) ilike '%introuvable%');
  v_res := v_res || pg_temp.rc_l('55j', 'contournement par l''API : écrire directement dans les tables (proposition, réservation, numéro, réglages) est refusé',
    pg_temp.rc_err(W2, format('update public.rouler_proposals set status = ''confirmed'' where id = %L', pid)) is not null
    and pg_temp.rc_err(W2, format('insert into public.rouler_bookings (proposal_id, user_id, during) values (%L, %L, tstzrange(now(), now() + interval ''1 hour''))', pid, W2)) is not null
    and pg_temp.rc_err(W2, format('insert into public.rouler_contact_shares (proposal_id, user_id, phone) values (%L, %L, ''+33600000000'')', pid, W2)) is not null
    and pg_temp.rc_err(W2, 'update public.rouler_settings set per_day = 1000') is not null
    and pg_temp.rc_err(W2, format('select public.rouler_close(%L::uuid, ''cancelled'', null, null)', pid)) is not null
    and (select status from public.rouler_proposals where id = pid) = 'pending');
  update public.rouler_availabilities set ends_at = public.rouler_local_ts(D, '23:40', 'Europe/Paris') where id = hw2;
  j := pg_temp.rc_roll(W1, pid);
  v_res := v_res || pg_temp.rc_l('55k', 'disponibilité modifiée et ne couvrant plus l''horaire : proposition expirée, plus acceptable',
    j->>'state' = 'expired' and j->>'reason' = 'slot' and pg_temp.rc_j(W2, format('select public.rouler_accept(%L::uuid, 4, true)', pid))->>'ok' = 'false', j::text);

  -- ---------- Fin, carnet (D7), rappel (D6) ----------
  j := pg_temp.rc_prop(Z, (select id from public.rouler_availabilities where user_id = T5), base || jsonb_build_object('start', public.rouler_local_ts(D, '15:00', 'Europe/Paris'), 'minutes', 60));
  pid := (j->'roll'->>'id')::uuid;
  e := pg_temp.rc_err(T5, format('select public.rouler_accept(%L::uuid, 1, true)', pid));
  update public.rouler_proposals set starts_at = now() - interval '2 hours', ends_at = now() - interval '1 hour' where id = pid;
  update public.rouler_bookings set during = tstzrange(now() - interval '2 hours', now() - interval '1 hour') where proposal_id = pid;
  j := pg_temp.rc_roll(T5, pid);
  v_res := v_res || pg_temp.rc_l('56', 'heure de fin passée : « Terminé », « Ajouter à mon carnet » proposé', e is null and j->>'state' = 'done' and (j->'can'->>'log')::boolean, coalesce(e, '') || j::text);
  j := pg_temp.rc_j(T5, format('select public.rouler_mark_logged(%L::uuid)', pid));
  e := pg_temp.rc_err(T5, format('select public.rouler_mark_logged(%L::uuid)', pid));
  v_res := v_res || pg_temp.rc_l('57', 'carnet : préremplissage (date du lieu, 60 min, Gi, « Roulage avec Zoe S. ») ; une seule fois ; aucune présence ni donnée de club créée',
    (j->>'minutes')::int = 60 and j->>'type' = 'Gi' and j->>'note' = 'Roulage avec Zoe S.' and e ilike '%déjà%'
    and not (pg_temp.rc_roll(T5, pid)->'can'->>'log')::boolean and (pg_temp.rc_roll(Z, pid)->'can'->>'log')::boolean, coalesce(e, '') || j::text);
  perform public.rouler_expire(); perform public.rouler_expire();
  v_res := v_res || pg_temp.rc_l('58', 'tâche planifiée : roulage passé à « Terminé », une seule notification « terminé » par personne malgré deux passages',
    (select status from public.rouler_proposals where id = pid) = 'done' and pg_temp.rc_notifs(Z, 'termine') = 1 and pg_temp.rc_notifs(T5, 'termine') = 1);
  -- Rappel : confirmé 3 h avant, début dans 50 min → rappel ; confirmé 20 min avant le début → pas de rappel
  j := pg_temp.rc_prop(M1, (select id from public.rouler_availabilities where user_id = T6), base || jsonb_build_object('start', public.rouler_local_ts(D, '15:00', 'Europe/Paris'), 'minutes', 60));
  pid2 := (j->'roll'->>'id')::uuid;
  e := pg_temp.rc_err(T6, format('select public.rouler_accept(%L::uuid, 1, true)', pid2));
  delete from public.rouler_bookings where proposal_id = pid2;
  update public.rouler_proposals set starts_at = date_trunc('minute', now()) + interval '50 minutes', ends_at = date_trunc('minute', now()) + interval '110 minutes',
         confirmed_at = now() - interval '3 hours' where id = pid2;
  perform public.rouler_expire(); perform public.rouler_expire();
  v_res := v_res || pg_temp.rc_l('59', 'rappel 1 h avant envoyé une seule fois aux deux', e is null and pg_temp.rc_notifs(M1, 'rappel') = 1 and pg_temp.rc_notifs(T6, 'rappel') = 1, coalesce(e, ''));
  update public.rouler_proposals set reminded_at = null, confirmed_at = now() - interval '5 minutes', version = version + 1 where id = pid2;
  perform public.rouler_expire();
  v_res := v_res || pg_temp.rc_l('60', 'confirmé moins d''1 h avant le début : pas de rappel', pg_temp.rc_notifs(M1, 'rappel') = 1);

  -- ---------- Réglage des notifications « Roulages » ----------
  j := pg_temp.rc_j(L, 'select public.rouler_notif_set(false)');
  n := (select count(*) from public.notifications where user_id = L);
  j2 := pg_temp.rc_prop(M1, hl, base || jsonb_build_object('start', public.rouler_local_ts(D, '10:00', 'Europe/Paris'), 'minutes', 30));
  v_res := v_res || pg_temp.rc_l('61', 'catégorie « Roulages » coupée : plus aucune notification de roulage ; réactivable',
    j->>'on' = 'false' and j->>'available' = 'true' and (select count(*) from public.notifications where user_id = L) = n
    and pg_temp.rc_j(L, 'select public.rouler_notif_set(true)')->>'on' = 'true', j::text || j2::text);

  -- ---------- Numéros purgés, profil supprimé, compte supprimé, conservation ----------
  insert into public.rouler_contact_shares (proposal_id, user_id, phone) values (pid, Z, '+33600000000');
  update public.rouler_proposals set starts_at = now() - interval '9 days', ends_at = now() - interval '9 days' + interval '1 hour' where id = pid;
  perform public.rouler_expire();
  v_res := v_res || pg_temp.rc_l('62', 'numéro effacé 7 jours après le roulage', not exists (select 1 from public.rouler_contact_shares where proposal_id = pid));
  j := pg_temp.rc_prop(A2, hk, base || jsonb_build_object('start', public.rouler_local_ts(D, '11:00', 'Europe/Paris'), 'minutes', 30));
  pid := (j->'roll'->>'id')::uuid;
  perform pg_temp.rc_j(A2, 'select to_jsonb(public.rouler_delete_profile())');
  v_res := v_res || pg_temp.rc_l('63', 'désactivation du profil de roulage : ses propositions sont closes et l''autre personne est prévenue',
    (select status || '/' || closed_reason from public.rouler_proposals where id = pid) = 'expired/profile'
    and exists (select 1 from public.notifications where user_id = K and dedupe = 'roulage:' || pid || ':expire:1'), j::text);
  n := (select count(*) from public.notifications where user_id = M2 and kind = 'roulage');
  perform pg_temp.rc_j(Z, 'select to_jsonb(public.delete_my_account())');
  v_res := v_res || pg_temp.rc_l('64', 'suppression du compte (fonction existante inchangée) : propositions effacées, partenaire prévenu sans détail',
    not exists (select 1 from public.rouler_proposals where Z in (user_lo, user_hi)) and not exists (select 1 from public.rouler_contact_shares where user_id = Z)
    and (select count(*) from public.notifications where user_id = M2 and kind = 'roulage') = n + 1, j::text);
  update public.rouler_proposals set closed_at = now() - interval '400 days', starts_at = now() - interval '400 days', ends_at = now() - interval '400 days' + interval '1 hour'
   where id = pid4;
  perform public.rouler_expire();
  v_res := v_res || pg_temp.rc_l('65', 'conservation : proposition close depuis plus de 12 mois supprimée avec son historique',
    not exists (select 1 from public.rouler_proposals where id = pid4) and not exists (select 1 from public.rouler_proposal_events where proposal_id = pid4));
  v_res := v_res || pg_temp.rc_l('66', 'historique versionné : chaque étape est gardée avec sa version (proposé, autres horaires, acceptation, annulation)',
    (select string_agg(e2.kind || e2.version, ',' order by e2.id) from public.rouler_proposal_events e2 join public.rouler_proposals p2 on p2.id = e2.proposal_id
      where p2.opener = K and p2.status = 'cancelled' and p2.counters = 3) = 'sent1,countered2,countered3,countered4,accepted4,cancelled4');

  raise exception using message = 'rc_annulation';
  exception when others then
    if sqlerrm <> 'rc_annulation' then v_res := v_res || pg_temp.rc_l('!', 'ERREUR INATTENDUE : contrôle interrompu (tout a été annulé)', false, sqlerrm); end if;
  end;     -- ======== ici, tout ce qui précède est annulé ========

  select count(*) into n from auth.users where email like 'rc-test-' || v_tag || '-%';
  v_res := v_res || pg_temp.rc_l('Fin', 'annulation : aucune personne, proposition, réservation, numéro, lieu ni notification de test ne reste',
    n = 0 and not exists (select 1 from public.clubs where name like 'RC club %') and not exists (select 1 from public.dir_clubs where slug like 'rc-%-' || v_tag), n::text);
  v_res := v_res || pg_temp.rc_l('Fin2', 'clubs, adhésions, profils, blocages, annuaire, notifications, réglages et module de roulage identiques avant et après', pg_temp.rc_snap() = v_before);
  return query
    select x->>'n', x->>'test', case when (x->>'ok')::boolean then '✔' else '✖' end, x->>'detail'
    from jsonb_array_elements(v_res) with ordinality t(x, i) order by i;
end $f$;

select * from pg_temp.rc_controle();
