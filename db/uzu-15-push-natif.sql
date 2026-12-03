-- =========================================================================================
-- UZU — APPLICATION IPHONE / ANDROID : JETONS DE NOTIFICATION NATIFS (uzu-15)
--   • Table push_devices : un jeton par téléphone (APNs pour iPhone, FCM pour Android), rattaché au compte
--     connecté sur ce téléphone. Fermée au navigateur : écriture par deux fonctions serveur seulement.
--   • Un téléphone qui change de compte : le jeton passe au nouveau compte (jamais deux comptes sur un jeton).
--   • Suppression du compte : jetons effacés avec lui (clé étrangère « on delete cascade »).
--   • uzu_push_dispatch (déclencheur existant sur public.notifications) : appelle aussi l'envoi quand la personne
--     n'a qu'un téléphone natif. Le reste de la fonction est repris à l'identique (adresse et secret dans uzu_meta).
--   • Aucun jeton dans une notification, une adresse ou un journal ; la fonction d'envoi lit la table elle-même.
-- Ajout seul, rejouable. Aucune donnée existante n'est modifiée.
-- =========================================================================================
begin;

create table if not exists public.push_devices (
  token      text primary key check (length(token) between 32 and 4096 and token ~ '^[A-Za-z0-9:_\-\.]+$'),
  user_id    uuid not null references auth.users (id) on delete cascade,
  platform   text not null check (platform in ('ios', 'android')),
  created_at timestamptz not null default now(),
  last_seen  timestamptz not null default now()
);
create index if not exists push_devices_user_idx on public.push_devices (user_id);
alter table public.push_devices enable row level security;
revoke all on public.push_devices from anon, authenticated;

-- Enregistre (ou rattache au compte connecté) le jeton de ce téléphone. 5 téléphones au plus par compte.
create or replace function public.push_device_save(p_token text, p_platform text) returns boolean
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := public.uzu_require_auth();
begin
  if p_platform not in ('ios', 'android') then raise exception 'Plateforme inconnue'; end if;
  if p_token is null or length(p_token) not between 32 and 4096 or p_token !~ '^[A-Za-z0-9:_\-\.]+$' then raise exception 'Jeton invalide'; end if;
  insert into public.push_devices (token, user_id, platform) values (p_token, v_uid, p_platform)
  on conflict (token) do update set user_id = excluded.user_id, platform = excluded.platform, last_seen = now();
  -- Au-delà de 5 téléphones, les plus anciens sont oubliés
  delete from public.push_devices where user_id = v_uid and token in (
    select token from public.push_devices where user_id = v_uid order by last_seen desc offset 5);
  return true;
end $$;

-- Retire le jeton de ce téléphone (déconnexion, notifications coupées). Sans effet sur le jeton d'un autre compte.
create or replace function public.push_device_remove(p_token text) returns boolean
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := public.uzu_require_auth();
begin
  delete from public.push_devices where token = p_token and user_id = v_uid;
  return found;
end $$;

revoke all on function public.push_device_save(text, text) from public, anon;
revoke all on function public.push_device_remove(text) from public, anon;
grant execute on function public.push_device_save(text, text) to authenticated;
grant execute on function public.push_device_remove(text) to authenticated;

-- Déclencheur d'envoi : identique à la version en place, sauf la condition « au moins un abonnement »,
-- qui compte désormais aussi les téléphones natifs.
create or replace function public.uzu_push_dispatch() returns trigger
language plpgsql security definer set search_path to 'public' as $function$
declare v_url text; v_secret text;
begin
  select value into v_url from public.uzu_meta where key = 'push_url';
  select value into v_secret from public.uzu_meta where key = 'push_secret';
  if coalesce(v_url, '') = '' or coalesce(v_secret, '') = '' then return new; end if;
  if not exists (select 1 from public.push_subscriptions where user_id = new.user_id)
     and not exists (select 1 from public.push_devices where user_id = new.user_id) then return new; end if;
  execute 'select net.http_post(url := $1, body := $2, headers := $3)'
    using v_url, jsonb_build_object('id', new.id), jsonb_build_object('Content-Type', 'application/json', 'x-uzu-secret', v_secret);
  return new;
exception when others then return new;
end $function$;

commit;

-- Contrôle
select (select count(*) from public.push_devices) as jetons,
       (select relrowsecurity from pg_class where oid = 'public.push_devices'::regclass) as rls,
       has_table_privilege('authenticated', 'public.push_devices', 'select') as lecture_directe,
       has_function_privilege('anon', 'public.push_device_save(text,text)', 'execute') as ouvert_aux_visiteurs;
