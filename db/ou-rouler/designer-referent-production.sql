-- =========================================================================================
-- UZU — « Où rouler ? » : DÉSIGNER LE RÉFÉRENT UZU — PRODUCTION
-- Décision d'Ali du 3/12/2026 : son propre compte UZU (ali.gherbi16@icloud.com) est désigné référent.
-- Refuse de tourner hors de la production (ixkewdxtuhxfiodwhhzr). Rejouable.
-- Le rôle donne l'espace « Référent UZU » de l'annuaire et le traitement des signalements de roulage,
-- rien d'autre (ni clubs, ni élèves, ni séances, ni droits d'administrateur de la plateforme).
-- =========================================================================================
do $$
declare
  v_email text := 'ali.gherbi16@icloud.com';
  v_note  text := 'Accord d''Ali du 3/12/2026, mise en production « Où rouler ? »';
  v_url text; v_uid uuid;
begin
  select decrypted_secret into v_url from vault.decrypted_secrets where name = 'class_media_function_url';
  if v_url is null or v_url not like '%ixkewdxtuhxfiodwhhzr%' then
    raise exception 'Arrêt : cette base n''est pas la production. Rien n''a été fait.';
  end if;
  if to_regclass('public.dir_moderators') is null then raise exception 'Arrêt : uzu-14a2 n''est pas installé.'; end if;
  select id into v_uid from auth.users where lower(email) = lower(btrim(v_email));
  if v_uid is null then raise exception 'Arrêt : aucun compte UZU avec cette adresse. Rien n''a été fait.'; end if;
  insert into public.dir_moderators (user_id, label, active, granted_note, revoked_at)
  values (v_uid, 'Référent UZU', true, left(v_note, 200), null)
  on conflict (user_id) do update set active = true, revoked_at = null, granted_at = now(), granted_note = excluded.granted_note;
  insert into public.dir_moderation_log (actor, action, target, details) values (null, 'moderator.granted', v_uid::text, jsonb_build_object('note', left(v_note, 200)));
end $$;

select m.label, coalesce(nullif(p.display_name, ''), 'compte ' || left(m.user_id::text, 8)) as personne, m.granted_at::date as depuis
  from public.dir_moderators m left join public.profiles p on p.user_id = m.user_id
 where m.active and m.revoked_at is null;
