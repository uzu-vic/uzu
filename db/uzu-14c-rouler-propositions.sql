-- =========================================================================================
-- UZU — « OÙ ROULER ? » ÉTAPE 3 : PROPOSITIONS DE ROULAGE (uzu-14c)
--   Arbitrages définitifs D1 à D7 d'Ali du 2/12/2026.
--   • D1 Une proposition envoyée vaut accord de son auteur ; UNE acceptation confirme, après revérification complète
--        par le serveur, dans une seule transaction. La base garantit qu'une personne n'a jamais deux roulages confirmés
--        qui se chevauchent (contrainte d'exclusion). Jamais de confirmation automatique.
--   • D2 3 « autres horaires » au plus. Chacun remplace le précédent, inverse les rôles, crée une version ;
--        l'acceptation porte sur un numéro de version, une version ancienne est refusée.
--   • D3 Numéro de téléphone facultatif, réciproque, après confirmation, révocable ; visible seulement si les deux
--        l'ont partagé ; effacé 7 jours après le roulage, à l'annulation, au blocage, au retrait, avec le compte.
--        Jamais dans une notification, une adresse ou un journal.
--   • D4 Seule la période confirmée est retirée des disponibilités ; chaque morceau continu d'au moins 30 min reste
--        proposé, sans jamais additionner deux morceaux ; restitution automatique à l'annulation.
--   • D5 Lieu : annuaire UZU, établissement sportif extérieur trouvé par la recherche (signé par le site, jamais de
--        texte libre), ou « à convenir » le temps de s'accorder. Pas de confirmation sans établissement précis.
--        Avertissement accepté à l'envoi et à l'acceptation.
--   • D6 Notifications « Roulages » (actives par défaut, 10 types, rappel 1 h avant), sans doublon ni donnée privée.
--   • D7 « Ajouter à mon carnet » après la fin, volontaire, sans doublon : rien n'est créé côté club.
-- Quotas réglables (table rouler_settings), heure du serveur, stockage en heure universelle + fuseau du lieu.
-- Prérequis : uzu-14b (étape 2) et le correctif « durée minimale ensemble ». Rejouable.
-- Tables existantes : aucune colonne ni donnée modifiée. Fonctions de l'étape 2 remplacées : rouler_matches et
-- rouler_search (temps déjà confirmé retiré, D4), rouler_block et rouler_report (aussi depuis une proposition),
-- rouler_expire (rangement, rappels). Déclencheurs ajoutés sur rouler_profiles (désactivation du profil).
-- Suppression de compte : tout part en cascade et le partenaire est prévenu par un déclencheur, sans modifier
-- delete_my_account.
-- =========================================================================================
begin;

do $$ begin
  if to_regclass('public.rouler_availabilities') is null or not exists (select 1 from information_schema.columns
       where table_schema = 'public' and table_name = 'rouler_availabilities' and column_name = 'starts_at') then
    raise exception 'Prérequis absent : applique uzu-14b (étape 2) d''abord';
  end if;
  if to_regprocedure('public.uzu_notify(uuid, text, text, text, text, text)') is null then raise exception 'Notifications absentes'; end if;
  if to_regclass('public.user_blocks') is null then raise exception 'Blocage (lot 6) absent'; end if;
end $$;

-- Contrainte d'exclusion sur (personne, période) : extension standard de PostgreSQL
do $$ begin
  if exists (select 1 from pg_namespace where nspname = 'extensions') then
    create extension if not exists btree_gist with schema extensions;
  else
    create extension if not exists btree_gist;
  end if;
end $$;

-- -----------------------------------------------------------------------------------------
-- 1. Tables (fermées au navigateur)
-- -----------------------------------------------------------------------------------------
-- Réglages : une seule ligne, modifiable par le référent sans développement
create table if not exists public.rouler_settings (
  id                   boolean primary key default true check (id),
  per_day              int not null default 10 check (per_day between 1 and 100),          -- nouvelles propositions par 24 h
  sent_pending         int not null default 5  check (sent_pending between 1 and 50),      -- envoyées en attente
  unanswered_max       int not null default 3  check (unanswered_max between 1 and 20),    -- sans réponse par destinataire
  unanswered_days      int not null default 30 check (unanswered_days between 1 and 365),
  refusal_cooldown_days int not null default 7 check (refusal_cooldown_days between 0 and 90),
  max_counters         int not null default 3  check (max_counters between 0 and 10),
  reminder_minutes     int not null default 60 check (reminder_minutes between 15 and 240),
  phone_keep_days      int not null default 7  check (phone_keep_days between 1 and 30),
  keep_closed_days     int not null default 365 check (keep_closed_days between 30 and 730),
  updated_at           timestamptz not null default now()
);
insert into public.rouler_settings (id) values (true) on conflict (id) do nothing;

-- Lieux retenus pour un roulage (jamais dans l'annuaire public)
create table if not exists public.rouler_places (
  id          uuid primary key default gen_random_uuid(),
  source      text not null check (source in ('uzu','data_es','osm')),
  source_ref  text not null check (length(source_ref) between 1 and 120),
  name        text not null check (length(btrim(name)) between 2 and 120),
  category    text not null check (category in ('club','dojo','salle_combat','salle_multisport','gymnase','complexe','fitness')),
  address     text not null default '' check (length(address) <= 200),
  city        text not null default '' check (length(city) <= 80),
  insee       text references public.geo_communes (insee),
  lat         double precision check (lat is null or lat between -90 and 90),
  lon         double precision check (lon is null or lon between -180 and 180),
  hours       text not null default '' check (length(hours) <= 300),
  url         text not null default '' check (url = '' or (url ~ '^https://[^[:space:]]{3,300}$')),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  unique (source, source_ref)
);

create table if not exists public.rouler_proposals (
  id            uuid primary key default gen_random_uuid(),
  user_lo       uuid not null references auth.users (id) on delete cascade,
  user_hi       uuid not null references auth.users (id) on delete cascade,
  opener        uuid not null,                       -- auteur de la première version
  author        uuid not null,                       -- auteur de la version en cours
  target        uuid not null,                       -- personne qui doit répondre
  version       int not null default 1 check (version >= 1),
  counters      int not null default 0 check (counters >= 0),
  amends        int not null default 0 check (amends >= 0),     -- modifications par l'auteur de sa propre proposition
  starts_at     timestamptz not null,
  ends_at       timestamptz not null,
  tz            text not null,
  min_minutes   int not null default 30 check (min_minutes in (30, 60, 90, 120)),
  discipline    text not null check (discipline in ('jjb_gi','grappling_nogi','both')),
  intensity     text not null check (intensity in ('technique','modere','intense')),
  intention     text not null check (intention in ('decouverte','technique','drilling','reprise','libre','competition')),
  place_mode    text not null check (place_mode in ('uzu','ext','tbd')),
  place_id      uuid references public.rouler_places (id) on delete restrict,
  status        text not null default 'pending' check (status in ('pending','confirmed','declined','withdrawn','expired','cancelled','done')),
  closed_reason text check (closed_reason in ('timeout','slot','busy','safety','place','block','profile','account')),
  closed_by     uuid,
  client_key    text check (client_key is null or client_key ~ '^[A-Za-z0-9_-]{8,64}$'),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  confirmed_at  timestamptz,
  closed_at     timestamptz,
  reminded_at   timestamptz,
  done_at       timestamptz,
  logged_lo     timestamptz,
  logged_hi     timestamptz,
  check (user_lo < user_hi),
  check (opener in (user_lo, user_hi) and author in (user_lo, user_hi) and target in (user_lo, user_hi) and author <> target),
  check (ends_at - starts_at between interval '30 minutes' and interval '2 hours'),
  check (extract(epoch from (ends_at - starts_at))::int % 900 = 0),
  check ((place_mode = 'tbd') = (place_id is null)),
  check (status <> 'confirmed' or place_mode <> 'tbd')
);
create unique index if not exists rouler_prop_pair_pending_idx on public.rouler_proposals (user_lo, user_hi) where status = 'pending';
create unique index if not exists rouler_prop_client_idx on public.rouler_proposals (opener, client_key) where client_key is not null;
create index if not exists rouler_prop_lo_idx on public.rouler_proposals (user_lo, starts_at desc);
create index if not exists rouler_prop_hi_idx on public.rouler_proposals (user_hi, starts_at desc);
create index if not exists rouler_prop_open_idx on public.rouler_proposals (status, starts_at) where status in ('pending','confirmed');

create table if not exists public.rouler_proposal_events (
  id          bigserial primary key,
  proposal_id uuid not null references public.rouler_proposals (id) on delete cascade,
  version     int not null,
  kind        text not null check (kind in ('sent','amended','countered','accepted','declined','withdrawn','expired','cancelled','done')),
  actor       uuid,                                   -- null : le serveur (expiration, fin)
  reason      text,
  snapshot    jsonb not null default '{}'::jsonb,
  client_key  text,
  at          timestamptz not null default now()
);
-- Rejouable sur une base où la table existe déjà (installation du 2/12/2026)
alter table public.rouler_proposals add column if not exists amends int not null default 0;
alter table public.rouler_proposal_events drop constraint if exists rouler_proposal_events_kind_check;
alter table public.rouler_proposal_events add constraint rouler_proposal_events_kind_check
  check (kind in ('sent','amended','countered','accepted','declined','withdrawn','expired','cancelled','done'));
create index if not exists rouler_events_prop_idx on public.rouler_proposal_events (proposal_id, id);

-- Temps confirmé : la base refuse deux périodes qui se chevauchent pour la même personne (D1, D4)
create table if not exists public.rouler_bookings (
  proposal_id uuid not null references public.rouler_proposals (id) on delete cascade,
  user_id     uuid not null references auth.users (id) on delete cascade,
  during      tstzrange not null check (not isempty(during)),
  primary key (proposal_id, user_id),
  constraint rouler_bookings_no_overlap exclude using gist (user_id with =, during with &&)
);

create table if not exists public.rouler_contact_shares (
  proposal_id uuid not null references public.rouler_proposals (id) on delete cascade,
  user_id     uuid not null references auth.users (id) on delete cascade,
  phone       text not null check (phone ~ '^\+[1-9][0-9]{7,14}$'),
  created_at  timestamptz not null default now(),
  primary key (proposal_id, user_id)
);

-- Notifications « Roulages » coupées (aucune ligne = actives, D6)
create table if not exists public.rouler_notify_off (
  user_id    uuid primary key references auth.users (id) on delete cascade,
  created_at timestamptz not null default now()
);

alter table public.rouler_settings enable row level security;
alter table public.rouler_places enable row level security;
alter table public.rouler_proposals enable row level security;
alter table public.rouler_proposal_events enable row level security;
alter table public.rouler_bookings enable row level security;
alter table public.rouler_contact_shares enable row level security;
alter table public.rouler_notify_off enable row level security;
revoke all on public.rouler_settings, public.rouler_places, public.rouler_proposals, public.rouler_proposal_events,
              public.rouler_bookings, public.rouler_contact_shares, public.rouler_notify_off from anon, authenticated;
revoke all on sequence public.rouler_proposal_events_id_seq from anon, authenticated;

-- -----------------------------------------------------------------------------------------
-- 2. Outils internes
-- -----------------------------------------------------------------------------------------
create or replace function public.rouler_cfg() returns public.rouler_settings
language sql stable security definer set search_path = public as $$
  select * from public.rouler_settings where id
$$;

-- « sam. 6 déc. à 10:00 », à l'heure du lieu (sans dépendre de la langue du serveur)
create or replace function public.rouler_when_txt(p_ts timestamptz, p_tz text) returns text language sql immutable as $$
  select (array['dim.','lun.','mar.','mer.','jeu.','ven.','sam.'])[extract(dow from p_ts at time zone p_tz)::int + 1] || ' '
      || extract(day from p_ts at time zone p_tz)::int || ' '
      || (array['janv.','févr.','mars','avr.','mai','juin','juil.','août','sept.','oct.','nov.','déc.'])[extract(month from p_ts at time zone p_tz)::int]
      || ' à ' || to_char(p_ts at time zone p_tz, 'HH24:MI')
$$;

-- Notification « Roulages » : respecte le réglage, sans doublon, sans nom, lieu ni numéro
create or replace function public.rouler_notify(p_user uuid, p_type text, p_prop public.rouler_proposals) returns void
language plpgsql security definer set search_path = public as $$
declare v_when text := public.rouler_when_txt(p_prop.starts_at, p_prop.tz); t text; b text;
begin
  if p_user is null or exists (select 1 from public.rouler_notify_off where user_id = p_user) then return; end if;
  if not exists (select 1 from auth.users where id = p_user) then return; end if;
  case p_type
    when 'recu'     then t := 'Nouvelle proposition de roulage'; b := v_when || ' (heure du lieu). Réponds avant le début.';
    when 'contre'   then t := 'Autre horaire proposé';           b := v_when || ' (heure du lieu). À toi de répondre.';
    when 'modifie'  then t := 'Proposition modifiée';            b := v_when || ' (heure du lieu). L''ancienne version n''est plus valable.';
    when 'confirme' then t := 'Roulage confirmé';                b := v_when || ' (heure du lieu).';
    when 'refuse'   then t := 'Proposition refusée';             b := 'Rien n''a été confirmé.';
    when 'retire'   then t := 'Proposition retirée';             b := 'Rien n''a été confirmé.';
    when 'expire'   then t := 'Proposition expirée';             b := 'Rien n''a été confirmé.';
    when 'annule'   then t := 'Roulage annulé';                  b := v_when || ' (heure du lieu).';
    when 'rappel'   then t := 'Roulage bientôt';                 b := v_when || ' (heure du lieu).';
    when 'numero'   then t := 'Numéro partagé';                  b := 'Ton partenaire de roulage a partagé son numéro dans « Mes roulages ».';
    when 'termine'  then t := 'Roulage terminé';                 b := 'Tu peux l''ajouter à ton carnet si tu veux.';
    else return;
  end case;
  perform public.uzu_notify(p_user, 'roulage', t, b, 'roulage:' || p_prop.id::text,
                            'roulage:' || p_prop.id::text || ':' || p_type || ':' || p_prop.version::text);
end $$;

create or replace function public.rouler_other(p_prop public.rouler_proposals, p_uid uuid) returns uuid language sql immutable as $$
  select case when p_uid = p_prop.user_lo then p_prop.user_hi else p_prop.user_lo end
$$;

-- Temps déjà confirmé d'une personne (périodes à venir ou en cours)
create or replace function public.rouler_busy(p_uid uuid) returns tstzmultirange
language sql stable security definer set search_path = public as $$
  select coalesce(range_agg(b.during), '{}'::tstzmultirange) from public.rouler_bookings b
   where b.user_id = p_uid and upper(b.during) > now() - interval '1 day'
$$;

-- Les deux personnes peuvent-elles encore être mises en relation ? (à chaque étape)
create or replace function public.rouler_pair_ok(p_a uuid, p_b uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select p_a is not null and p_b is not null and p_a <> p_b
     and (select count(*) from public.rouler_profiles where user_id in (p_a, p_b) and status = 'active' and visibility <> 'hidden') = 2
     and not public.rouler_is_minor(p_a) and not public.rouler_is_minor(p_b)
     and not public.rouler_blocked(p_a, p_b)
     and (public.rouler_share_club(p_a, p_b)
          or (select count(*) from public.rouler_profiles where user_id in (p_a, p_b) and visibility = 'uzu') = 2)
$$;

-- Créneau actif d'une personne qui couvre toute la période
create or replace function public.rouler_cover_slot(p_uid uuid, p_s timestamptz, p_e timestamptz) returns public.rouler_availabilities
language sql stable security definer set search_path = public as $$
  select * from public.rouler_availabilities
   where user_id = p_uid and status = 'active' and starts_at <= p_s and ends_at >= p_e and ends_at > now()
   order by starts_at limit 1
$$;

-- Ce qui empêche une proposition en attente d'être acceptée (null = rien). Calculé à chaque lecture.
create or replace function public.rouler_pending_issue(p public.rouler_proposals) returns text
language plpgsql stable security definer set search_path = public as $$
declare v_rec uuid := public.rouler_other(p, p.opener);
begin
  if p.starts_at <= now() then return 'timeout'; end if;
  if not public.rouler_pair_ok(p.user_lo, p.user_hi) then return 'safety'; end if;
  if (public.rouler_cover_slot(v_rec, p.starts_at, p.ends_at)).id is null then return 'slot'; end if;
  if exists (select 1 from public.rouler_bookings b where b.user_id in (p.user_lo, p.user_hi)
              and b.during && tstzrange(p.starts_at, p.ends_at) and b.proposal_id <> p.id) then return 'busy'; end if;
  if p.place_mode = 'uzu' and not exists (select 1 from public.rouler_places pl join public.dir_clubs d on d.id::text = pl.source_ref
                                           where pl.id = p.place_id and d.status = 'published') then return 'place'; end if;
  return null;
end $$;

-- État affiché, toujours comparé à l'heure du serveur (la tâche planifiée ne fait que ranger)
create or replace function public.rouler_state(p public.rouler_proposals) returns text
language plpgsql stable security definer set search_path = public as $$
begin
  if p.status = 'pending' then return case when public.rouler_pending_issue(p) is null then 'pending' else 'expired' end; end if;
  if p.status = 'confirmed' then
    if (select count(*) from public.rouler_profiles where user_id in (p.user_lo, p.user_hi)) < 2
       or public.rouler_blocked(p.user_lo, p.user_hi) then return 'cancelled'; end if;
    if p.ends_at <= now() then return 'done'; end if;
  end if;
  return p.status;
end $$;

create or replace function public.rouler_snapshot(p public.rouler_proposals) returns jsonb language sql immutable as $$
  select jsonb_build_object('author', p.author, 'target', p.target, 'starts_at', p.starts_at, 'ends_at', p.ends_at, 'tz', p.tz,
    'discipline', p.discipline, 'intensity', p.intensity, 'intention', p.intention, 'place_mode', p.place_mode, 'place_id', p.place_id)
$$;

create or replace function public.rouler_event(p public.rouler_proposals, p_kind text, p_actor uuid, p_reason text default null, p_key text default null) returns void
language sql security definer set search_path = public as $$
  insert into public.rouler_proposal_events (proposal_id, version, kind, actor, reason, snapshot, client_key)
  values (p.id, p.version, p_kind, p_actor, p_reason, public.rouler_snapshot(p), p_key)
$$;

-- Clôture sans rendez-vous (expiration, annulation) : rend le temps, efface les numéros, prévient les deux
create or replace function public.rouler_close(p_id uuid, p_status text, p_reason text, p_actor uuid) returns public.rouler_proposals
language plpgsql security definer set search_path = public as $$
declare p public.rouler_proposals; v_was text;
begin
  select * into p from public.rouler_proposals where id = p_id for update;
  if p.id is null or p.status not in ('pending','confirmed') then return p; end if;
  v_was := p.status;
  update public.rouler_proposals set status = p_status, closed_reason = p_reason, closed_by = p_actor, closed_at = now(), updated_at = now()
   where id = p_id returning * into p;
  delete from public.rouler_bookings where proposal_id = p_id;          -- D4 : temps restitué
  delete from public.rouler_contact_shares where proposal_id = p_id;    -- D3
  perform public.rouler_event(p, p_status, p_actor, p_reason);
  if p_actor is distinct from p.user_lo then perform public.rouler_notify(p.user_lo, case when v_was = 'confirmed' then 'annule' else 'expire' end, p); end if;
  if p_actor is distinct from p.user_hi then perform public.rouler_notify(p.user_hi, case when v_was = 'confirmed' then 'annule' else 'expire' end, p); end if;
  return p;
end $$;

-- Lieu : annuaire UZU, établissement extérieur signé par le site (D5), ou « à convenir »
create or replace function public.rouler_places_secret() returns text
language plpgsql stable security definer set search_path = public as $$
declare v text;
begin
  begin execute 'select decrypted_secret from vault.decrypted_secrets where name = ''rouler_places_secret''' into v;
  exception when others then v := null; end;
  return v;
end $$;

create or replace function public.rouler_place_sig(p jsonb, p_secret text) returns text
language sql immutable set search_path = public, extensions as $$
  select encode(hmac(convert_to(concat_ws('|', p->>'source', p->>'ref', p->>'name', p->>'category', coalesce(p->>'address', ''),
           coalesce(p->>'city', ''), coalesce(p->>'insee', ''), coalesce(p->>'lat', ''), coalesce(p->>'lon', ''),
           coalesce(p->>'hours', ''), coalesce(p->>'url', ''), p->>'exp'), 'UTF8'), convert_to(p_secret, 'UTF8'), 'sha256'), 'hex')
$$;

create or replace function public.rouler_place_resolve(p jsonb, out o_mode text, out o_id uuid)
language plpgsql security definer set search_path = public as $$
declare d public.dir_clubs; g public.geo_communes; v_secret text; v_exp bigint;
begin
  o_mode := coalesce(p->>'mode', '');
  if o_mode = 'tbd' then o_id := null; return; end if;
  if o_mode = 'uzu' then
    select * into d from public.dir_clubs where slug = p->>'slug' and status = 'published';
    if d.id is null then raise exception 'Lieu introuvable dans l''annuaire UZU'; end if;
    select * into g from public.geo_communes where insee = d.insee;
    insert into public.rouler_places (source, source_ref, name, category, address, city, insee, lat, lon, url)
    values ('uzu', d.id::text, d.name, 'club', d.address, g.nom, d.insee, g.lat, g.lon, d.website)
    on conflict (source, source_ref) do update set name = excluded.name, address = excluded.address, city = excluded.city,
      insee = excluded.insee, lat = excluded.lat, lon = excluded.lon, url = excluded.url, updated_at = now()
    returning id into o_id;
    return;
  end if;
  if o_mode <> 'ext' then raise exception 'Choisis un lieu'; end if;
  v_secret := public.rouler_places_secret();
  if v_secret is null then raise exception 'Recherche d''établissements indisponible : choisis un lieu de l''annuaire UZU ou « à convenir »'; end if;
  if coalesce(p->>'source', '') not in ('data_es','osm') or coalesce(p->>'sig', '') !~ '^[0-9a-f]{64}$' then raise exception 'Lieu invalide : refais la recherche'; end if;
  begin v_exp := (p->>'exp')::bigint; exception when others then v_exp := 0; end;
  if v_exp < extract(epoch from now()) or v_exp > extract(epoch from now()) + 7200 then raise exception 'Recherche trop ancienne : refais la recherche du lieu'; end if;
  if public.rouler_place_sig(p, v_secret) <> p->>'sig' then raise exception 'Lieu invalide : refais la recherche'; end if;
  insert into public.rouler_places (source, source_ref, name, category, address, city, insee, lat, lon, hours, url)
  values (p->>'source', p->>'ref', btrim(p->>'name'), p->>'category', coalesce(p->>'address', ''), coalesce(p->>'city', ''),
          (select insee from public.geo_communes where insee = p->>'insee'), nullif(p->>'lat', '')::double precision,
          nullif(p->>'lon', '')::double precision, coalesce(p->>'hours', ''), coalesce(p->>'url', ''))
  on conflict (source, source_ref) do update set name = excluded.name, category = excluded.category, address = excluded.address,
    city = excluded.city, insee = excluded.insee, lat = excluded.lat, lon = excluded.lon, hours = excluded.hours, url = excluded.url, updated_at = now()
  returning id into o_id;
exception when check_violation or invalid_text_representation or numeric_value_out_of_range then
  raise exception 'Lieu invalide : refais la recherche';
end $$;

-- Contrôle d'un horaire proposé (proposition et autre horaire) pour l'auteur v_me et l'autre personne v_other.
-- v_rec : la personne trouvée par la recherche (celle qui n'a pas ouvert la proposition) : son créneau doit couvrir l'horaire.
create or replace function public.rouler_check_terms(v_me uuid, v_other uuid, v_rec uuid, p jsonb, v_min_minutes int, v_self uuid,
  out o_start timestamptz, out o_end timestamptz, out o_tz text, out o_disc text, out o_int text, out o_intent text)
language plpgsql stable security definer set search_path = public as $$
declare v_minutes int; s_rec public.rouler_availabilities; s_oth public.rouler_availabilities; v_bounds timestamptz[]; v_loc timestamp;
begin
  begin o_start := (p->>'start')::timestamptz; v_minutes := (p->>'minutes')::int; exception when others then o_start := null; end;
  if o_start is null or v_minutes is null then raise exception 'Choisis une heure de début et une durée'; end if;
  if v_minutes not in (30, 45, 60, 75, 90, 105, 120) then raise exception 'Durée : de 30 min à 2 h, par quart d''heure'; end if;
  if v_minutes < v_min_minutes then raise exception 'Durée plus courte que la durée minimale ensemble (% min)', v_min_minutes; end if;
  if date_trunc('minute', o_start) <> o_start then raise exception 'Heure de début invalide'; end if;
  o_end := o_start + make_interval(mins => v_minutes);
  if o_start <= now() then raise exception 'L''heure de début est déjà passée'; end if;
  s_rec := public.rouler_cover_slot(v_rec, o_start, o_end);
  if s_rec.id is null then raise exception 'Horaire en dehors du temps commun : choisis un horaire dans la disponibilité affichée'; end if;
  s_oth := public.rouler_cover_slot(public.rouler_other_of(v_rec, v_me, v_other), o_start, o_end);
  -- Une personne qui a un créneau sur ce moment doit l'avoir sur toute la période (temps commun)
  if exists (select 1 from public.rouler_availabilities x where x.user_id in (v_me, v_other) and x.status = 'active' and x.ends_at > now()
              and x.starts_at < o_end and x.ends_at > o_start
              and (public.rouler_cover_slot(x.user_id, o_start, o_end)).id is null) then
    raise exception 'Horaire en dehors du temps commun : choisis un horaire dans la disponibilité affichée';
  end if;
  o_tz := s_rec.tz;
  -- Début toutes les 5 minutes (heure du lieu), ou sur une borne réelle du temps libre
  v_loc := o_start at time zone o_tz;
  v_bounds := array[s_rec.starts_at, s_oth.starts_at]
           || array(select upper(b.during) from public.rouler_bookings b where b.user_id in (v_me, v_other) and upper(b.during) > now()
                      and (v_self is null or b.proposal_id <> v_self));
  if extract(minute from v_loc)::int % 5 <> 0 and not (o_start = any (v_bounds)) then
    raise exception 'Heure de début : toutes les 5 minutes, ou au début réel du temps commun';
  end if;
  -- Temps déjà confirmé de l'un ou de l'autre (D4)
  if exists (select 1 from public.rouler_bookings b where b.user_id in (v_me, v_other) and b.during && tstzrange(o_start, o_end)
              and (v_self is null or b.proposal_id <> v_self)) then
    raise exception 'Horaire en dehors du temps commun : l''un de vous a déjà un roulage confirmé sur ce moment';
  end if;
  o_disc := coalesce(p->>'discipline', '');
  if o_disc not in ('jjb_gi','grappling_nogi','both') then raise exception 'Choisis Gi, No-Gi ou les deux'; end if;
  if exists (select 1 from unnest(case when o_disc = 'both' then array['jjb_gi','grappling_nogi'] else array[o_disc] end) x
              where not (x = any (s_rec.disciplines)) or (s_oth.id is not null and not (x = any (s_oth.disciplines)))) then
    raise exception 'Discipline : choisis parmi les disciplines communes aux deux créneaux';
  end if;
  o_int := coalesce(p->>'intensity', '');
  if o_int not in ('technique','modere','intense') then raise exception 'Choisis une intensité'; end if;
  if not (o_int = any (s_rec.intensities)) or (s_oth.id is not null and not (o_int = any (s_oth.intensities))) then
    raise exception 'Intensité : choisis parmi celles des deux créneaux';
  end if;
  o_intent := coalesce(p->>'intention', '');
  if o_intent not in ('decouverte','technique','drilling','reprise','libre','competition') then raise exception 'Choisis une intention'; end if;
end $$;

create or replace function public.rouler_other_of(p_x uuid, p_a uuid, p_b uuid) returns uuid language sql immutable as $$
  select case when p_x = p_a then p_b else p_a end
$$;

-- Vue d'une proposition pour une personne : jamais d'identifiant de compte
create or replace function public.rouler_view(p public.rouler_proposals, v_uid uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_other uuid := public.rouler_other(p, v_uid); op public.rouler_profiles; pl public.rouler_places; d public.dir_clubs;
  v_state text := public.rouler_state(p); v_issue text; v_belt text; v_ref public.geo_communes; v_km numeric; c public.rouler_settings := public.rouler_cfg();
  v_mine text; v_his text; v_logged boolean;
begin
  select * into op from public.rouler_profiles where user_id = v_other;
  if op.show_belt then v_belt := public.rouler_belt(v_other); end if;
  if p.place_id is not null then
    select * into pl from public.rouler_places where id = p.place_id;
    if pl.source = 'uzu' then select * into d from public.dir_clubs where id::text = pl.source_ref; end if;
    select g.* into v_ref from public.geo_communes g
     where g.insee = coalesce((public.rouler_cover_slot(v_uid, p.starts_at, p.ends_at)).insee,
                              (select home_insee from public.rouler_profiles where user_id = v_uid));
    if v_ref.insee is not null and pl.lat is not null then
      v_km := round((6371 * 2 * asin(sqrt(power(sin(radians(pl.lat - v_ref.lat) / 2), 2)
              + cos(radians(v_ref.lat)) * cos(radians(pl.lat)) * power(sin(radians(pl.lon - v_ref.lon) / 2), 2))))::numeric, 1);
    end if;
  end if;
  if v_state = 'pending' then v_issue := null; elsif p.status = 'pending' then v_issue := public.rouler_pending_issue(p); end if;
  if v_state in ('confirmed','done') and p.ends_at + make_interval(days => c.phone_keep_days) > now() then
    select phone into v_mine from public.rouler_contact_shares where proposal_id = p.id and user_id = v_uid;
    if v_mine is not null then select phone into v_his from public.rouler_contact_shares where proposal_id = p.id and user_id = v_other; end if;
  end if;
  v_logged := case when v_uid = p.user_lo then p.logged_lo is not null else p.logged_hi is not null end;
  return jsonb_build_object(
    'id', p.id, 'version', p.version, 'state', v_state,
    -- Un blocage n'est jamais révélé à la personne bloquée : « annulé », sans motif
    'reason', case when p.closed_reason = 'block' and p.closed_by is distinct from v_uid then null else coalesce(p.closed_reason, v_issue) end,
    'role', case when v_uid = p.author then 'author' else 'target' end,
    'opened_by_me', p.opener = v_uid, 'closed_by_me', p.closed_by = v_uid,
    'other', jsonb_build_object('name', public.rouler_name(v_other), 'belt', v_belt, 'years', op.years,
       'club', case when op.show_club_id is not null and exists (select 1 from public.academy_members m where m.user_id = v_other
                         and m.academy_id = op.show_club_id and m.status = 'active') then (select name from public.clubs where id = op.show_club_id) end),
    'starts_at', p.starts_at, 'ends_at', p.ends_at, 'tz', p.tz, 'minutes', (extract(epoch from (p.ends_at - p.starts_at)) / 60)::int,
    'min_minutes', p.min_minutes, 'discipline', p.discipline, 'intensity', p.intensity, 'intention', p.intention,
    'counters', p.counters, 'counters_left', greatest(c.max_counters - p.counters, 0), 'amends_left', greatest(c.max_counters - p.amends, 0),
    'place', case when p.place_mode = 'tbd' then jsonb_build_object('mode', 'tbd') else jsonb_build_object(
       'mode', p.place_mode, 'source', pl.source, 'name', pl.name, 'category', pl.category, 'address', pl.address, 'city', pl.city,
       'lat', pl.lat, 'lon', pl.lon, 'hours', pl.hours, 'url', pl.url, 'external', pl.source <> 'uzu',
       'slug', d.slug, 'listed', d.id is null or d.status = 'published', 'km', v_km) end,
    'can', jsonb_build_object(
       'accept',   v_state = 'pending' and v_uid = p.target and p.place_mode <> 'tbd',
       'counter',  v_state = 'pending' and v_uid = p.target and p.counters < c.max_counters,
       'decline',  v_state = 'pending' and v_uid = p.target,
       'withdraw', v_state = 'pending' and v_uid = p.author,
       'amend',    v_state = 'pending' and v_uid = p.author and p.amends < c.max_counters,
       'cancel',   v_state = 'confirmed' and p.starts_at > now(),
       'share',    v_state in ('confirmed','done') and p.ends_at + make_interval(days => c.phone_keep_days) > now(),
       'log',      v_state = 'done' and not v_logged),
    'phone', jsonb_build_object('mine', v_mine, 'other', v_his), 'logged', v_logged,
    'created_at', p.created_at, 'confirmed_at', p.confirmed_at, 'closed_at', p.closed_at);
end $$;

-- -----------------------------------------------------------------------------------------
-- 3. Proposer, autre horaire, accepter, refuser, retirer, annuler
-- -----------------------------------------------------------------------------------------
-- Profil utilisable pour proposer ou répondre
create or replace function public.rouler_actor(p_uid uuid) returns void
language plpgsql stable security definer set search_path = public as $$
declare pr public.rouler_profiles;
begin
  select * into pr from public.rouler_profiles where user_id = p_uid;
  if pr.user_id is null then raise exception 'Active d''abord ton profil de roulage'; end if;
  if public.rouler_is_minor(p_uid) then raise exception 'Fonction indisponible pour les membres d''un groupe de mineurs'; end if;
  if pr.status = 'paused' then raise exception 'Ton profil de roulage est en pause'; end if;
  if pr.visibility = 'hidden' then raise exception 'Ton profil est invisible : rends-le visible pour proposer ou répondre'; end if;
end $$;

-- p : start (instant), minutes (30 à 120 par 15), min_minutes (30 | 60 | 90 | 120), discipline, intensity, intention,
--     place {mode: uzu (slug) | ext (lieu signé) | tbd}, place_ack (avertissement accepté), client_key
create or replace function public.rouler_propose(p_handle uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := public.uzu_require_auth(); a public.rouler_availabilities; c public.rouler_settings := public.rouler_cfg();
  t record; v_min int; pl record; r public.rouler_proposals; v_key text := nullif(p->>'client_key', ''); n int;
begin
  perform public.rouler_actor(v_uid);
  if v_key is not null then
    select * into r from public.rouler_proposals where opener = v_uid and client_key = v_key;
    if r.id is not null then return jsonb_build_object('ok', true, 'roll', public.rouler_view(r, v_uid)); end if;
  end if;
  select * into a from public.rouler_availabilities where id = p_handle and status = 'active' and ends_at > now();
  if a.id is null or a.user_id = v_uid or not public.rouler_pair_ok(v_uid, a.user_id) then
    raise exception 'Partenaire introuvable ou plus disponible';
  end if;
  if coalesce((p->>'place_ack')::boolean, false) is not true then raise exception 'Coche l''avertissement sur le lieu'; end if;
  begin v_min := coalesce((p->>'min_minutes')::int, 30); exception when others then v_min := null; end;
  if v_min is null or v_min not in (30, 60, 90, 120) then raise exception 'Durée minimale ensemble : 30 min, 1 h, 1 h 30 ou 2 h'; end if;
  select * into t from public.rouler_check_terms(v_uid, a.user_id, a.user_id, p, v_min, null);
  if (public.rouler_cover_slot(a.user_id, t.o_start, t.o_end)).id is distinct from a.id then
    raise exception 'Horaire en dehors du temps commun : choisis un horaire dans la disponibilité affichée';
  end if;
  -- Quotas (anti-harcèlement)
  if exists (select 1 from public.rouler_proposals where user_lo = least(v_uid, a.user_id) and user_hi = greatest(v_uid, a.user_id) and status = 'pending'
              and public.rouler_pending_issue(rouler_proposals.*) is null) then
    raise exception 'Une proposition est déjà en cours avec cette personne : modifie-la ou retire-la dans Mes roulages';
  end if;
  if (select count(*) from public.rouler_proposals where opener = v_uid and created_at > now() - interval '1 day') >= c.per_day then
    raise exception 'Limite de % nouvelles propositions par jour atteinte : réessaie demain', c.per_day;
  end if;
  select count(*) into n from public.rouler_proposals x where x.author = v_uid and x.status = 'pending' and public.rouler_pending_issue(x) is null;
  if n >= c.sent_pending then raise exception 'Tu as déjà % propositions en attente de réponse : attends une réponse ou retire-en une', c.sent_pending; end if;
  if (select count(*) from public.rouler_proposals x where x.opener = v_uid and public.rouler_other(x, v_uid) = a.user_id
        and x.created_at > now() - make_interval(days => c.unanswered_days) and x.counters = 0
        and (x.status = 'pending' or (x.status = 'expired' and x.closed_reason = 'timeout'))) >= c.unanswered_max then
    raise exception 'Cette personne n''a pas répondu à tes dernières propositions : réessaie plus tard';
  end if;
  if exists (select 1 from public.rouler_proposals x where x.status = 'declined' and x.closed_by = a.user_id and x.author = v_uid
              and x.closed_at > now() - make_interval(days => c.refusal_cooldown_days)) then
    raise exception 'Cette personne a refusé ta dernière proposition : attends quelques jours avant de lui en proposer une autre';
  end if;
  select * into pl from public.rouler_place_resolve(p->'place');
  -- Les propositions en attente devenues caduques sont rangées avant d'en créer une nouvelle pour la même paire
  for r in select * from public.rouler_proposals where user_lo = least(v_uid, a.user_id) and user_hi = greatest(v_uid, a.user_id) and status = 'pending' loop
    perform public.rouler_close(r.id, 'expired', public.rouler_pending_issue(r), null);
  end loop;
  begin
    insert into public.rouler_proposals (user_lo, user_hi, opener, author, target, starts_at, ends_at, tz, min_minutes, discipline, intensity,
                                         intention, place_mode, place_id, client_key)
    values (least(v_uid, a.user_id), greatest(v_uid, a.user_id), v_uid, v_uid, a.user_id, t.o_start, t.o_end, t.o_tz, v_min, t.o_disc, t.o_int,
            t.o_intent, pl.o_mode, pl.o_id, v_key)
    returning * into r;
  exception when unique_violation then raise exception 'Une proposition est déjà en cours avec cette personne : modifie-la ou retire-la dans Mes roulages';
  end;
  perform public.rouler_event(r, 'sent', v_uid, null, v_key);
  perform public.rouler_notify(a.user_id, 'recu', r);
  update public.rouler_profiles set last_active_at = now() where user_id = v_uid;
  return jsonb_build_object('ok', true, 'roll', public.rouler_view(r, v_uid));
end $$;

-- Autre horaire (D2) : réservé à la personne qui doit répondre, sur la version en cours ; 3 au plus
create or replace function public.rouler_counter(p_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := public.uzu_require_auth(); r public.rouler_proposals; c public.rouler_settings := public.rouler_cfg();
  t record; pl record; v_key text := nullif(p->>'client_key', ''); v_ver int; v_issue text;
begin
  perform public.rouler_actor(v_uid);
  select * into r from public.rouler_proposals where id = p_id and v_uid in (user_lo, user_hi) for update;
  if r.id is null then raise exception 'Proposition introuvable'; end if;
  if v_key is not null and exists (select 1 from public.rouler_proposal_events where proposal_id = r.id and actor = v_uid
                                    and kind = 'countered' and client_key = v_key) then
    return jsonb_build_object('ok', true, 'roll', public.rouler_view(r, v_uid));
  end if;
  begin v_ver := (p->>'version')::int; exception when others then v_ver := null; end;
  if r.status <> 'pending' then raise exception 'Cette proposition n''est plus en attente'; end if;
  if r.target <> v_uid then raise exception 'C''est à l''autre personne de répondre'; end if;
  if v_ver is distinct from r.version then raise exception 'La proposition a changé : recharge pour voir la dernière version'; end if;
  v_issue := public.rouler_pending_issue(r);
  if v_issue is not null then
    perform public.rouler_close(r.id, 'expired', v_issue, null);
    raise exception 'Cette proposition a expiré : rien n''a été confirmé';
  end if;
  if r.counters >= c.max_counters then raise exception 'Limite de % autres horaires atteinte : accepte ou refuse', c.max_counters; end if;
  if coalesce((p->>'place_ack')::boolean, false) is not true then raise exception 'Coche l''avertissement sur le lieu'; end if;
  select * into t from public.rouler_check_terms(v_uid, r.author, public.rouler_other(r, r.opener), p, r.min_minutes, r.id);
  select * into pl from public.rouler_place_resolve(p->'place');
  if pl.o_mode = 'tbd' and r.counters + 1 >= c.max_counters then
    raise exception 'Dernier autre horaire possible : choisis un lieu précis';
  end if;
  update public.rouler_proposals set author = v_uid, target = r.author, version = version + 1, counters = counters + 1,
    starts_at = t.o_start, ends_at = t.o_end, tz = t.o_tz, discipline = t.o_disc, intensity = t.o_int, intention = t.o_intent,
    place_mode = pl.o_mode, place_id = pl.o_id, updated_at = now()
   where id = r.id returning * into r;
  perform public.rouler_event(r, 'countered', v_uid, null, v_key);
  perform public.rouler_notify(r.target, 'contre', r);
  return jsonb_build_object('ok', true, 'roll', public.rouler_view(r, v_uid));
end $$;

-- Modifier sa propre proposition (horaire, lieu, pratique) tant qu'elle est en attente : nouvelle version, l'ancienne
-- n'est plus acceptable ; les rôles ne changent pas ; 3 modifications au plus. Jamais deux propositions actives pour la paire.
create or replace function public.rouler_amend(p_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := public.uzu_require_auth(); r public.rouler_proposals; c public.rouler_settings := public.rouler_cfg();
  t record; pl record; v_key text := nullif(p->>'client_key', ''); v_ver int; v_issue text;
begin
  perform public.rouler_actor(v_uid);
  select * into r from public.rouler_proposals where id = p_id and v_uid in (user_lo, user_hi) for update;
  if r.id is null then raise exception 'Proposition introuvable'; end if;
  if v_key is not null and exists (select 1 from public.rouler_proposal_events where proposal_id = r.id and actor = v_uid
                                    and kind = 'amended' and client_key = v_key) then
    return jsonb_build_object('ok', true, 'roll', public.rouler_view(r, v_uid));
  end if;
  begin v_ver := (p->>'version')::int; exception when others then v_ver := null; end;
  if r.status <> 'pending' then raise exception 'Cette proposition n''est plus en attente'; end if;
  if r.author <> v_uid then raise exception 'Seule la personne qui a fait la dernière proposition peut la modifier'; end if;
  if v_ver is distinct from r.version then raise exception 'La proposition a changé : recharge pour voir la dernière version'; end if;
  v_issue := public.rouler_pending_issue(r);
  if v_issue is not null then
    perform public.rouler_close(r.id, 'expired', v_issue, null);
    raise exception 'Cette proposition a expiré : rien n''a été confirmé';
  end if;
  if r.amends >= c.max_counters then raise exception 'Limite de % modifications atteinte : retire la proposition et propose à nouveau plus tard', c.max_counters; end if;
  if coalesce((p->>'place_ack')::boolean, false) is not true then raise exception 'Coche l''avertissement sur le lieu'; end if;
  select * into t from public.rouler_check_terms(v_uid, r.target, public.rouler_other(r, r.opener), p, r.min_minutes, r.id);
  select * into pl from public.rouler_place_resolve(p->'place');
  update public.rouler_proposals set version = version + 1, amends = amends + 1,
    starts_at = t.o_start, ends_at = t.o_end, tz = t.o_tz, discipline = t.o_disc, intensity = t.o_int, intention = t.o_intent,
    place_mode = pl.o_mode, place_id = pl.o_id, updated_at = now()
   where id = r.id returning * into r;
  perform public.rouler_event(r, 'amended', v_uid, null, v_key);
  perform public.rouler_notify(r.target, 'modifie', r);
  return jsonb_build_object('ok', true, 'roll', public.rouler_view(r, v_uid));
end $$;

-- Liste des vérifications de l'acceptation (écran « revérification »)
create or replace function public.rouler_checks(r public.rouler_proposals) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_array(
    jsonb_build_object('k', 'horaire', 'ok', r.starts_at > now()),
    jsonb_build_object('k', 'securite', 'ok', public.rouler_pair_ok(r.user_lo, r.user_hi)),
    jsonb_build_object('k', 'creneau', 'ok', (public.rouler_cover_slot(public.rouler_other(r, r.opener), r.starts_at, r.ends_at)).id is not null),
    jsonb_build_object('k', 'disponible', 'ok', not exists (select 1 from public.rouler_bookings b where b.user_id in (r.user_lo, r.user_hi)
                                                             and b.during && tstzrange(r.starts_at, r.ends_at) and b.proposal_id <> r.id)),
    jsonb_build_object('k', 'lieu', 'ok', r.place_mode <> 'uzu' or exists (select 1 from public.rouler_places pl join public.dir_clubs d on d.id::text = pl.source_ref
                                                                         where pl.id = r.place_id and d.status = 'published')))
$$;

-- Acceptation (D1) : revérification complète puis confirmation, dans une seule transaction
create or replace function public.rouler_accept(p_id uuid, p_version int, p_place_ack boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := public.uzu_require_auth(); r public.rouler_proposals; v_issue text; v_conflict boolean := false; v_checks jsonb;
begin
  perform public.rouler_actor(v_uid);
  select * into r from public.rouler_proposals where id = p_id and v_uid in (user_lo, user_hi) for update;
  if r.id is null then raise exception 'Proposition introuvable'; end if;
  -- Même acceptation reçue deux fois (réseau) : même réponse
  if r.status = 'confirmed' and r.version = p_version and exists (select 1 from public.rouler_proposal_events
        where proposal_id = r.id and kind = 'accepted' and actor = v_uid and version = p_version) then
    return jsonb_build_object('ok', true, 'roll', public.rouler_view(r, v_uid));
  end if;
  if r.status <> 'pending' then raise exception 'Cette proposition n''est plus en attente'; end if;
  if r.target <> v_uid then raise exception 'C''est à l''autre personne de répondre'; end if;
  if p_version is distinct from r.version then raise exception 'La proposition a changé : recharge pour voir la dernière version'; end if;
  if r.place_mode = 'tbd' then raise exception 'Lieu à convenir : propose un autre horaire avec un lieu précis pour pouvoir confirmer'; end if;
  if coalesce(p_place_ack, false) is not true then raise exception 'Coche l''avertissement sur le lieu'; end if;
  v_checks := public.rouler_checks(r);
  v_issue := public.rouler_pending_issue(r);
  if v_issue is null then
    begin
      insert into public.rouler_bookings (proposal_id, user_id, during)
      values (r.id, r.user_lo, tstzrange(r.starts_at, r.ends_at)), (r.id, r.user_hi, tstzrange(r.starts_at, r.ends_at));
    exception when exclusion_violation then v_conflict := true;   -- une autre acceptation est passée juste avant
    end;
    if v_conflict then v_issue := 'busy'; end if;
  end if;
  if v_issue is not null then
    r := public.rouler_close(r.id, 'expired', v_issue, null);
    return jsonb_build_object('ok', false, 'reason', v_issue,
      'checks', case when v_conflict then (select jsonb_agg(case when x->>'k' = 'disponible' then jsonb_build_object('k', 'disponible', 'ok', false) else x end)
                                            from jsonb_array_elements(v_checks) x) else v_checks end,
      'roll', public.rouler_view(r, v_uid));
  end if;
  update public.rouler_proposals set status = 'confirmed', confirmed_at = now(), updated_at = now() where id = r.id returning * into r;
  perform public.rouler_event(r, 'accepted', v_uid);
  perform public.rouler_notify(r.author, 'confirme', r);
  update public.rouler_profiles set last_active_at = now() where user_id = v_uid;
  return jsonb_build_object('ok', true, 'checks', v_checks, 'roll', public.rouler_view(r, v_uid));
end $$;

create or replace function public.rouler_decline(p_id uuid, p_version int default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := public.uzu_require_auth(); r public.rouler_proposals;
begin
  select * into r from public.rouler_proposals where id = p_id and v_uid in (user_lo, user_hi) for update;
  if r.id is null then raise exception 'Proposition introuvable'; end if;
  if r.status = 'declined' and r.closed_by = v_uid then return jsonb_build_object('ok', true, 'roll', public.rouler_view(r, v_uid)); end if;
  if r.status <> 'pending' then raise exception 'Cette proposition n''est plus en attente'; end if;
  if r.target <> v_uid then raise exception 'C''est à l''autre personne de répondre'; end if;
  if p_version is not null and p_version <> r.version then raise exception 'La proposition a changé : recharge pour voir la dernière version'; end if;
  update public.rouler_proposals set status = 'declined', closed_by = v_uid, closed_at = now(), updated_at = now() where id = r.id returning * into r;
  perform public.rouler_event(r, 'declined', v_uid);
  perform public.rouler_notify(r.author, 'refuse', r);
  return jsonb_build_object('ok', true, 'roll', public.rouler_view(r, v_uid));
end $$;

create or replace function public.rouler_withdraw(p_id uuid, p_version int default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := public.uzu_require_auth(); r public.rouler_proposals;
begin
  select * into r from public.rouler_proposals where id = p_id and v_uid in (user_lo, user_hi) for update;
  if r.id is null then raise exception 'Proposition introuvable'; end if;
  if r.status = 'withdrawn' and r.closed_by = v_uid then return jsonb_build_object('ok', true, 'roll', public.rouler_view(r, v_uid)); end if;
  if r.status <> 'pending' then raise exception 'Cette proposition n''est plus en attente'; end if;
  if r.author <> v_uid then raise exception 'Seule la personne qui a fait la dernière proposition peut la retirer'; end if;
  if p_version is not null and p_version <> r.version then raise exception 'La proposition a changé : recharge pour voir la dernière version'; end if;
  update public.rouler_proposals set status = 'withdrawn', closed_by = v_uid, closed_at = now(), updated_at = now() where id = r.id returning * into r;
  perform public.rouler_event(r, 'withdrawn', v_uid);
  perform public.rouler_notify(r.target, 'retire', r);
  return jsonb_build_object('ok', true, 'roll', public.rouler_view(r, v_uid));
end $$;

-- Annulation d'un roulage confirmé, par l'un ou l'autre, avant son début (temps restitué, numéros effacés)
create or replace function public.rouler_cancel(p_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := public.uzu_require_auth(); r public.rouler_proposals;
begin
  select * into r from public.rouler_proposals where id = p_id and v_uid in (user_lo, user_hi) for update;
  if r.id is null then raise exception 'Roulage introuvable'; end if;
  if r.status = 'cancelled' and r.closed_by = v_uid then return jsonb_build_object('ok', true, 'roll', public.rouler_view(r, v_uid)); end if;
  if r.status <> 'confirmed' then raise exception 'Ce roulage n''est pas confirmé'; end if;
  if r.starts_at <= now() then raise exception 'Le roulage a déjà commencé'; end if;
  r := public.rouler_close(r.id, 'cancelled', null, v_uid);
  return jsonb_build_object('ok', true, 'roll', public.rouler_view(r, v_uid));
end $$;

-- -----------------------------------------------------------------------------------------
-- 4. Mes roulages, numéro de téléphone, carnet, réglage des notifications
-- -----------------------------------------------------------------------------------------
create or replace function public.rouler_rolls() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_uid uuid := public.uzu_require_auth(); v jsonb;
begin
  select coalesce(jsonb_agg(x order by (x->>'sort')::int, x->>'starts_at'), '[]'::jsonb) into v from (
    select public.rouler_view(p, v_uid)
           || jsonb_build_object('sort', case public.rouler_state(p) when 'pending' then case when p.target = v_uid then 0 else 1 end
                                                                  when 'confirmed' then 2 else 3 end) as x
      from public.rouler_proposals p
     where v_uid in (p.user_lo, p.user_hi)
       and (p.status in ('pending','confirmed') or coalesce(p.closed_at, p.ends_at) > now() - interval '30 days' or p.ends_at > now() - interval '30 days')
     order by p.starts_at desc limit 100) z;
  return jsonb_build_object('now', now(), 'items', v,
    'to_answer', (select count(*) from jsonb_array_elements(v) i where i->>'state' = 'pending' and i->>'role' = 'target'),
    'upcoming', (select count(*) from jsonb_array_elements(v) i where i->>'state' = 'confirmed'));
end $$;

-- Temps commun encore libre autour d'une proposition en attente (pour « Autre horaire ») : morceau continu du créneau de la
-- personne trouvée, dans le créneau de l'autre s'il en a un, sans le temps déjà confirmé de l'un ou de l'autre (D4)
create or replace function public.rouler_window(r public.rouler_proposals) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s1 public.rouler_availabilities := public.rouler_cover_slot(public.rouler_other(r, r.opener), r.starts_at, r.ends_at);
  s2 public.rouler_availabilities := public.rouler_cover_slot(r.opener, r.starts_at, r.ends_at); m tstzmultirange; seg tstzrange;
begin
  if s1.id is null or s1.ends_at <= now() then return null; end if;
  m := tstzmultirange(tstzrange(greatest(s1.starts_at, date_trunc('minute', now())), s1.ends_at));
  if s2.id is not null then m := m * tstzmultirange(tstzrange(s2.starts_at, s2.ends_at)); end if;
  m := m - coalesce((select range_agg(b.during) from public.rouler_bookings b where b.user_id in (r.user_lo, r.user_hi) and b.proposal_id <> r.id), '{}'::tstzmultirange);
  select x into seg from unnest(m) x where upper(x) - lower(x) >= interval '30 minutes'
   order by (x @> tstzrange(r.starts_at, r.ends_at)) desc, upper(x) - lower(x) desc limit 1;
  if seg is null then return null; end if;
  return jsonb_build_object('start', lower(seg), 'end', upper(seg), 'tz', s1.tz,
    'disciplines', to_jsonb(array(select x from unnest(s1.disciplines) x where s2.id is null or x = any (s2.disciplines))),
    'intensities', to_jsonb(array(select x from unnest(s1.intensities) x where s2.id is null or x = any (s2.intensities))));
end $$;

create or replace function public.rouler_roll(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_uid uuid := public.uzu_require_auth(); r public.rouler_proposals;
begin
  select * into r from public.rouler_proposals where id = p_id and v_uid in (user_lo, user_hi);
  if r.id is null then raise exception 'Proposition introuvable'; end if;
  return public.rouler_view(r, v_uid) || jsonb_build_object('checks', case when r.status = 'pending' then public.rouler_checks(r) end,
    'window', case when r.status = 'pending' then public.rouler_window(r) end);
end $$;

-- Numéro au format international (+33…) ; français 0X XX XX XX XX accepté
create or replace function public.rouler_phone_norm(p text) returns text language plpgsql immutable as $$
declare v text := regexp_replace(coalesce(p, ''), '[[:space:].()-]', '', 'g');
begin
  if v ~ '^0[1-9][0-9]{8}$' then v := '+33' || substr(v, 2); end if;
  if v ~ '^00[1-9][0-9]{7,14}$' then v := '+' || substr(v, 3); end if;
  if v !~ '^\+[1-9][0-9]{7,14}$' then raise exception 'Numéro invalide : 06 12 34 56 78 ou +33 6 12 34 56 78'; end if;
  return v;
end $$;

create or replace function public.rouler_share_contact(p_id uuid, p_phone text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := public.uzu_require_auth(); r public.rouler_proposals; v_phone text := public.rouler_phone_norm(p_phone); v_new boolean;
begin
  select * into r from public.rouler_proposals where id = p_id and v_uid in (user_lo, user_hi) for update;
  if r.id is null then raise exception 'Roulage introuvable'; end if;
  if public.rouler_state(r) not in ('confirmed','done') or r.ends_at + make_interval(days => (public.rouler_cfg()).phone_keep_days) <= now() then
    raise exception 'Partage possible seulement pour un roulage confirmé';
  end if;
  v_new := not exists (select 1 from public.rouler_contact_shares where proposal_id = r.id and user_id = v_uid);
  insert into public.rouler_contact_shares (proposal_id, user_id, phone) values (r.id, v_uid, v_phone)
  on conflict (proposal_id, user_id) do update set phone = excluded.phone, created_at = now();
  if v_new then perform public.rouler_notify(public.rouler_other(r, v_uid), 'numero', r); end if;
  return jsonb_build_object('ok', true, 'roll', public.rouler_view(r, v_uid));
end $$;

create or replace function public.rouler_unshare_contact(p_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := public.uzu_require_auth(); r public.rouler_proposals;
begin
  select * into r from public.rouler_proposals where id = p_id and v_uid in (user_lo, user_hi);
  if r.id is null then raise exception 'Roulage introuvable'; end if;
  delete from public.rouler_contact_shares where proposal_id = r.id and user_id = v_uid;
  return jsonb_build_object('ok', true, 'roll', public.rouler_view(r, v_uid));
end $$;

-- « Ajouter à mon carnet » (D7) : renvoie le préremplissage et note que c'est fait, une seule fois.
-- Rien n'est créé côté club : la séance est saisie par la personne dans son carnet personnel.
create or replace function public.rouler_mark_logged(p_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := public.uzu_require_auth(); r public.rouler_proposals;
begin
  select * into r from public.rouler_proposals where id = p_id and v_uid in (user_lo, user_hi) for update;
  if r.id is null then raise exception 'Roulage introuvable'; end if;
  if public.rouler_state(r) <> 'done' then raise exception 'Disponible après la fin du roulage'; end if;
  if (v_uid = r.user_lo and r.logged_lo is not null) or (v_uid = r.user_hi and r.logged_hi is not null) then
    raise exception 'Déjà ajouté à ton carnet';
  end if;
  update public.rouler_proposals set logged_lo = case when v_uid = user_lo then now() else logged_lo end,
                                     logged_hi = case when v_uid = user_hi then now() else logged_hi end where id = r.id;
  return jsonb_build_object('date', to_char(r.starts_at at time zone r.tz, 'YYYY-MM-DD'),
    'minutes', (extract(epoch from (r.ends_at - r.starts_at)) / 60)::int,
    'type', case r.discipline when 'jjb_gi' then 'Gi' when 'grappling_nogi' then 'No-gi' else '' end,
    'note', 'Roulage avec ' || public.rouler_name(public.rouler_other(r, v_uid)));
end $$;

create or replace function public.rouler_notif_get() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('available', exists (select 1 from public.rouler_profiles where user_id = public.uzu_require_auth()),
                            'on', not exists (select 1 from public.rouler_notify_off where user_id = public.uzu_require_auth()))
$$;

create or replace function public.rouler_notif_set(p_on boolean) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := public.uzu_require_auth();
begin
  if coalesce(p_on, true) then delete from public.rouler_notify_off where user_id = v_uid;
  else insert into public.rouler_notify_off (user_id) values (v_uid) on conflict do nothing; end if;
  return public.rouler_notif_get();
end $$;

-- -----------------------------------------------------------------------------------------
-- 5. Étape 2 : recherche sans le temps déjà confirmé (D4), blocage et signalement depuis une proposition
-- -----------------------------------------------------------------------------------------
create or replace function public.rouler_matches(p_viewer uuid, p_vis text, p_lat double precision, p_lon double precision, p_r int,
  p_w0 timestamptz, p_w1 timestamptz, p_req interval, p_disc text default null, p_int text default null, p_bmin int default null, p_bmax int default null)
returns table (dist double precision, common_min int, item jsonb)
language sql stable security definer set search_path = public as $$
  with vb as (select public.rouler_busy(p_viewer) as busy),
  c as (
    select a.id as aid, a.user_id as uid, a.tz, a.is_travel, a.starts_at, a.ends_at, a.disciplines, a.intensities, a.places, a.note,
           p.show_belt, p.show_club_id, p.years, p.visibility as pvis, g.nom as commune, g.departement as dep,
           6371 * 2 * asin(sqrt(power(sin(radians(g.lat - p_lat) / 2), 2) + cos(radians(p_lat)) * cos(radians(g.lat)) * power(sin(radians(g.lon - p_lon) / 2), 2))) as d,
           public.rouler_busy(a.user_id) as pbusy
      from public.rouler_availabilities a
      join public.rouler_profiles p on p.user_id = a.user_id
      join public.geo_communes g on g.insee = a.insee
     where a.status = 'active' and a.ends_at > now() and a.starts_at < p_w1 and a.ends_at > p_w0
       and p.status = 'active' and p.visibility <> 'hidden' and p.user_id <> p_viewer
       and g.lat between p_lat - p_r / 111.0 and p_lat + p_r / 111.0
       and g.lon between p_lon - p_r / (111.0 * greatest(cos(radians(p_lat)), 0.2)) and p_lon + p_r / (111.0 * greatest(cos(radians(p_lat)), 0.2))
       and (p_disc is null or p_disc = any (a.disciplines))
       and (p_int is null or p_int = any (a.intensities))
  ), s as (
    -- Un seul morceau continu par créneau (jamais d'addition) : celui qui commence au moment cherché, sinon le plus long
    select c.*, seg.cs, seg.ce, fs.fs0, fs.fs1
      from c cross join vb
      cross join lateral (
        select lower(x) as cs, upper(x) as ce
          from unnest(tstzmultirange(tstzrange(greatest(c.starts_at, p_w0), greatest(greatest(c.starts_at, p_w0), least(c.ends_at, p_w1))))
                      - c.pbusy - vb.busy) x
         order by (lower(x) <= p_w0) desc, upper(x) - lower(x) desc, lower(x) limit 1) seg
      cross join lateral (
        select lower(f) as fs0, upper(f) as fs1
          from unnest(tstzmultirange(tstzrange(c.starts_at, c.ends_at)) - c.pbusy) f
         where lower(f) <= seg.cs and upper(f) >= seg.ce limit 1) fs
  ), f as (
    select s.*, case when s.show_belt then public.rouler_belt(s.uid) end as belt
      from s
     where s.d <= p_r and s.ce - s.cs >= greatest(p_req, interval '30 minutes')
       and not public.rouler_blocked(p_viewer, s.uid)
       and not public.rouler_is_minor(s.uid)
       and (public.rouler_share_club(p_viewer, s.uid) or (s.pvis = 'uzu' and p_vis = 'uzu'))
  )
  select f.d, (extract(epoch from (f.ce - f.cs)) / 60)::int,
         jsonb_build_object('handle', f.aid, 'name', public.rouler_name(f.uid), 'belt', f.belt, 'years', f.years,
           'club', case when f.show_club_id is not null and exists (select 1 from public.academy_members m where m.user_id = f.uid and m.academy_id = f.show_club_id and m.status = 'active')
                        then (select name from public.clubs where id = f.show_club_id) end,
           'commune', f.commune, 'dep', f.dep, 'band', public.dir_band(f.d::numeric), 'tz', f.tz, 'is_travel', f.is_travel,
           'starts_at', f.fs0, 'ends_at', f.fs1, 'common_start', f.cs, 'common_end', f.ce,
           'common_minutes', (extract(epoch from (f.ce - f.cs)) / 60)::int,
           'disciplines', to_jsonb(f.disciplines), 'intensities', to_jsonb(f.intensities), 'places', to_jsonb(f.places), 'note', f.note,
           'pending', exists (select 1 from public.rouler_proposals x where x.user_lo = least(p_viewer, f.uid) and x.user_hi = greatest(p_viewer, f.uid)
                               and x.status = 'pending' and x.starts_at > now()),
           'pending_id', (select x.id from public.rouler_proposals x where x.user_lo = least(p_viewer, f.uid) and x.user_hi = greatest(p_viewer, f.uid)
                           and x.status = 'pending' and x.starts_at > now() limit 1))
    from f
   where (p_bmin is null and p_bmax is null)
      or (f.belt is not null and public.rouler_belt_rank(f.belt) between coalesce(p_bmin, 1) and coalesce(p_bmax, 5))
$$;

-- Recherche : identique à l'étape 2, sauf « autres moments » : le temps libre du partenaire doit commencer au plus tard
-- au moment cherché (un roulage confirmé à ce moment-là l'écarte).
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
    v_w1 := v_w0 + interval '1 day'; v_wend := v_w0 + v_req;
  end if;
  if (select count(*) from public.rouler_search_log where user_id = v_uid and at > now() - interval '1 hour') >= 30 then
    raise exception 'Trop de recherches en une heure : réessaie un peu plus tard';
  end if;
  insert into public.rouler_search_log (user_id) values (v_uid);
  select coalesce(jsonb_agg(z.item order by z.dist, z.common_min desc), '[]'::jsonb) into v
    from (select * from public.rouler_matches(v_uid, me.visibility, o.lat, o.lon, v_r, v_w0, v_w1, v_req, v_disc, v_int, bmin, bmax) m
           where v_when = 'slot' or (m.item->>'common_start')::timestamptz <= v_w0
           order by dist, common_min desc limit 50) z;
  return jsonb_build_object('commune', jsonb_build_object('insee', o.insee, 'nom', o.nom, 'dep', o.departement, 'tz', public.rouler_tz(o.insee)),
    'radius', v_r, 'when', v_when, 'minutes', v_min, 'required_minutes', (extract(epoch from v_req) / 60)::int,
    'window', jsonb_build_object('start', v_w0, 'end', v_wend, 'tz', public.rouler_tz(o.insee)), 'now', now(), 'results', v);
end $$;

-- Personne visée par une poignée : créneau (étape 2) ou proposition dont je fais partie (étape 3)
create or replace function public.rouler_handle_user(p_uid uuid, p_handle uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select coalesce((select user_id from public.rouler_availabilities where id = p_handle),
                  (select public.rouler_other(x, p_uid) from public.rouler_proposals x where x.id = p_handle and p_uid in (x.user_lo, x.user_hi)))
$$;

-- Blocage : annule propositions et roulages à venir entre les deux, sans jamais révéler le blocage
create or replace function public.rouler_block(p_handle uuid) returns boolean
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := public.uzu_require_auth(); v_target uuid := public.rouler_handle_user(v_uid, p_handle); r public.rouler_proposals;
begin
  if v_target is null or v_target = v_uid then raise exception 'Action impossible'; end if;
  if (select count(*) from public.user_blocks where blocker_id = v_uid) >= 200 then raise exception 'Trop de membres masqués'; end if;
  insert into public.user_blocks (blocker_id, blocked_id) values (v_uid, v_target) on conflict do nothing;
  for r in select * from public.rouler_proposals where user_lo = least(v_uid, v_target) and user_hi = greatest(v_uid, v_target)
             and status in ('pending','confirmed') loop
    perform public.rouler_close(r.id, case when r.status = 'confirmed' then 'cancelled' else 'expired' end, 'block', v_uid);
  end loop;
  return true;
end $$;

create or replace function public.rouler_report(p_handle uuid, p_reason text, p_details text default '') returns boolean
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := public.uzu_require_auth(); v_target uuid := public.rouler_handle_user(v_uid, p_handle); n int;
begin
  if v_target is null or v_target = v_uid then raise exception 'Signalement impossible'; end if;
  if p_reason not in ('inapproprie','harcelement','faux','mineur','autre') then raise exception 'Motif invalide'; end if;
  if (select count(*) from public.rouler_reports where reporter_id = v_uid and created_at > now() - interval '1 day') >= 10 then
    raise exception 'Trop de signalements aujourd''hui : réessaie demain';
  end if;
  if not exists (select 1 from public.rouler_reports where reporter_id = v_uid and target_id = v_target and status = 'open') then
    insert into public.rouler_reports (reporter_id, target_id, availability_id, reason, details)
    values (v_uid, v_target, p_handle, p_reason, left(btrim(coalesce(p_details, '')), 500));
  end if;
  select count(distinct reporter_id) into n from public.rouler_reports
   where target_id = v_target and created_at > now() - interval '30 days' and status in ('open','kept');
  if n >= 3 then
    update public.rouler_profiles set status = 'paused', paused_at = now(), updated_at = now() where user_id = v_target and status = 'active';
    if found then perform public.dir_mod_log('rouler.paused_auto', public.rouler_name(v_target), jsonb_build_object('reports', n)); end if;
  end if;
  return true;
end $$;

-- -----------------------------------------------------------------------------------------
-- 6. Profil supprimé, compte supprimé : le partenaire est prévenu, rien n'est révélé
-- -----------------------------------------------------------------------------------------
create or replace function public.rouler_profile_gone() returns trigger
language plpgsql security definer set search_path = public as $$
declare r public.rouler_proposals;
begin
  for r in select * from public.rouler_proposals where old.user_id in (user_lo, user_hi) and status in ('pending','confirmed') loop
    perform public.rouler_close(r.id, case when r.status = 'confirmed' then 'cancelled' else 'expired' end, 'profile', old.user_id);
  end loop;
  delete from public.rouler_contact_shares where user_id = old.user_id;
  return old;
end $$;
drop trigger if exists rouler_profile_gone on public.rouler_profiles;
create trigger rouler_profile_gone after delete on public.rouler_profiles for each row execute function public.rouler_profile_gone();

create or replace function public.rouler_proposal_gone() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if old.status in ('pending','confirmed') and old.ends_at > now() then
    if exists (select 1 from auth.users where id = old.user_lo) then perform public.rouler_notify(old.user_lo, case when old.status = 'confirmed' then 'annule' else 'expire' end, old); end if;
    if exists (select 1 from auth.users where id = old.user_hi) then perform public.rouler_notify(old.user_hi, case when old.status = 'confirmed' then 'annule' else 'expire' end, old); end if;
  end if;
  return old;
end $$;
drop trigger if exists rouler_proposal_gone on public.rouler_proposals;
create trigger rouler_proposal_gone before delete on public.rouler_proposals for each row execute function public.rouler_proposal_gone();

-- -----------------------------------------------------------------------------------------
-- 7. Rangement, rappels et purges (tâche planifiée toutes les 5 min). L'écran n'en dépend jamais.
-- -----------------------------------------------------------------------------------------
create or replace function public.rouler_expire() returns jsonb
language plpgsql security definer set search_path = public as $$
declare a int; b int; c int; d int; e int; n_exp int := 0; n_done int := 0; n_rem int := 0; n_can int := 0; n_purge int; n_phone int;
  r public.rouler_proposals; cfg public.rouler_settings := public.rouler_cfg(); v_issue text;
begin
  -- Étape 2
  update public.rouler_availabilities set status = 'expired', updated_at = now() where status = 'active' and ends_at <= now();
  get diagnostics a = row_count;
  delete from public.rouler_availabilities where status in ('ended','expired') and updated_at < now() - interval '30 days';
  get diagnostics b = row_count;
  delete from public.rouler_search_log where at < now() - interval '1 day';
  get diagnostics c = row_count;
  delete from public.rouler_reports where status <> 'open' and resolved_at < now() - interval '12 months';
  get diagnostics d = row_count;
  update public.rouler_profiles set visibility = 'hidden', updated_at = now()
   where visibility <> 'hidden' and last_active_at < now() - interval '6 months'
     and not exists (select 1 from public.rouler_availabilities v where v.user_id = rouler_profiles.user_id and v.status = 'active' and v.ends_at > now());
  get diagnostics e = row_count;
  -- Étape 3 : propositions devenues caduques (jamais confirmées par défaut)
  for r in select * from public.rouler_proposals where status = 'pending' loop
    v_issue := public.rouler_pending_issue(r);
    if v_issue is not null then perform public.rouler_close(r.id, 'expired', v_issue, null); n_exp := n_exp + 1; end if;
  end loop;
  -- Roulages confirmés : blocage ou profil disparu → annulés ; fin passée → terminés (proposer le carnet)
  for r in select * from public.rouler_proposals where status = 'confirmed' loop
    if public.rouler_state(r) = 'cancelled' then
      perform public.rouler_close(r.id, 'cancelled', 'safety', null); n_can := n_can + 1;
    elsif r.ends_at <= now() then
      update public.rouler_proposals set status = 'done', done_at = now(), updated_at = now() where id = r.id returning * into r;
      perform public.rouler_event(r, 'done', null);
      if r.ends_at > now() - interval '1 day' then
        perform public.rouler_notify(r.user_lo, 'termine', r); perform public.rouler_notify(r.user_hi, 'termine', r);
      end if;
      n_done := n_done + 1;
    elsif r.reminded_at is null and r.starts_at - make_interval(mins => cfg.reminder_minutes) <= now() and r.starts_at > now() then
      -- Rappel 1 h avant, sauf si la confirmation est arrivée moins d'1 h avant le début
      if r.confirmed_at <= r.starts_at - make_interval(mins => cfg.reminder_minutes) then
        perform public.rouler_notify(r.user_lo, 'rappel', r); perform public.rouler_notify(r.user_hi, 'rappel', r); n_rem := n_rem + 1;
      end if;
      update public.rouler_proposals set reminded_at = now() where id = r.id;
    end if;
  end loop;
  -- Numéros : effacés 7 jours après le roulage (et dès qu'il n'est plus confirmé)
  delete from public.rouler_contact_shares s using public.rouler_proposals p
   where p.id = s.proposal_id and (p.status not in ('confirmed','done') or p.ends_at + make_interval(days => cfg.phone_keep_days) <= now());
  get diagnostics n_phone = row_count;
  -- Conservation : propositions closes et historique supprimés après 12 mois ; lieux extérieurs plus utilisés
  delete from public.rouler_proposals where status not in ('pending','confirmed')
     and greatest(coalesce(closed_at, done_at, ends_at), ends_at) < now() - make_interval(days => cfg.keep_closed_days);
  get diagnostics n_purge = row_count;
  delete from public.rouler_places pl where pl.updated_at < now() - interval '1 day'
     and not exists (select 1 from public.rouler_proposals x where x.place_id = pl.id);
  return jsonb_build_object('expires', a, 'purges', b, 'recherches', c, 'signalements', d, 'invisibles', e,
    'propositions_expirees', n_exp, 'roulages_termines', n_done, 'roulages_annules', n_can, 'rappels', n_rem,
    'numeros_effaces', n_phone, 'propositions_purgees', n_purge);
end $$;

do $$ begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') or to_regclass('cron.job') is not null then
    if exists (select 1 from cron.job where jobname = 'rouler-expire') then perform cron.unschedule('rouler-expire'); end if;
    perform cron.schedule('rouler-expire', '*/5 * * * *', 'select public.rouler_expire()');
  end if;
end $$;

-- -----------------------------------------------------------------------------------------
-- 8. Droits d'exécution : outils internes fermés, actions réservées aux comptes connectés
-- -----------------------------------------------------------------------------------------
do $$ declare f text; begin
  foreach f in array array[
    'rouler_cfg()', 'rouler_when_txt(timestamptz, text)', 'rouler_notify(uuid, text, public.rouler_proposals)',
    'rouler_other(public.rouler_proposals, uuid)', 'rouler_other_of(uuid, uuid, uuid)', 'rouler_busy(uuid)', 'rouler_pair_ok(uuid, uuid)',
    'rouler_cover_slot(uuid, timestamptz, timestamptz)', 'rouler_pending_issue(public.rouler_proposals)', 'rouler_state(public.rouler_proposals)',
    'rouler_snapshot(public.rouler_proposals)', 'rouler_event(public.rouler_proposals, text, uuid, text, text)',
    'rouler_close(uuid, text, text, uuid)', 'rouler_places_secret()', 'rouler_place_sig(jsonb, text)', 'rouler_place_resolve(jsonb)',
    'rouler_check_terms(uuid, uuid, uuid, jsonb, int, uuid)', 'rouler_view(public.rouler_proposals, uuid)', 'rouler_actor(uuid)',
    'rouler_checks(public.rouler_proposals)', 'rouler_window(public.rouler_proposals)', 'rouler_phone_norm(text)', 'rouler_handle_user(uuid, uuid)',
    'rouler_profile_gone()', 'rouler_proposal_gone()', 'rouler_expire()',
    'rouler_matches(uuid, text, double precision, double precision, int, timestamptz, timestamptz, interval, text, text, int, int)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon, authenticated';
  end loop;
  foreach f in array array[
    'rouler_propose(uuid, jsonb)', 'rouler_amend(uuid, jsonb)', 'rouler_counter(uuid, jsonb)', 'rouler_accept(uuid, int, boolean)', 'rouler_decline(uuid, int)',
    'rouler_withdraw(uuid, int)', 'rouler_cancel(uuid)', 'rouler_rolls()', 'rouler_roll(uuid)', 'rouler_share_contact(uuid, text)',
    'rouler_unshare_contact(uuid)', 'rouler_mark_logged(uuid)', 'rouler_notif_get()', 'rouler_notif_set(boolean)',
    'rouler_search(jsonb)', 'rouler_block(uuid)', 'rouler_report(uuid, text, text)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
end $$;

commit;

-- Contrôle : 7 tables ajoutées et fermées, rien pour les visiteurs, outils internes fermés, contrainte d'exclusion, tâche planifiée
select (select count(*) from pg_tables where schemaname = 'public' and tablename in ('rouler_settings','rouler_places','rouler_proposals',
          'rouler_proposal_events','rouler_bookings','rouler_contact_shares','rouler_notify_off')) as tables_ajoutees,
       (select count(*) from information_schema.role_table_grants where table_schema = 'public' and table_name like 'rouler\_%' and grantee in ('anon','authenticated')) as droits_directs,
       (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
         where n.nspname = 'public' and p.proname like 'rouler\_%' and has_function_privilege('anon', p.oid, 'execute')) as fonctions_pour_anon,
       (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
         where n.nspname = 'public' and p.proname in ('rouler_close','rouler_notify','rouler_place_resolve','rouler_check_terms','rouler_view','rouler_pending_issue','rouler_expire','rouler_matches','rouler_places_secret')
           and has_function_privilege('authenticated', p.oid, 'execute')) as outils_internes_ouverts,
       (select count(*) from pg_constraint where conname = 'rouler_bookings_no_overlap') as exclusion_presente;
