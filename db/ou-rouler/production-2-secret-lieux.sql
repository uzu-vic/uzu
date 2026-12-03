-- « Où rouler ? » étape 3 (D5) — PRODUCTION : secret de signature des lieux.
-- Créé seulement s'il n'existe pas ; jamais affiché. Refuse de tourner hors de la production (ixkewdxtuhxfiodwhhzr).
-- Ensuite, Ali copie lui-même ce secret dans Vercel (variable ROULER_PLACES_SECRET, environnement Production) :
-- Supabase (production) → Project Settings → Vault → rouler_places_secret → afficher → copier. Jamais dans un message ni un journal.
do $$ declare v_url text; begin
  select decrypted_secret into v_url from vault.decrypted_secrets where name = 'class_media_function_url';
  if v_url is null or v_url not like '%ixkewdxtuhxfiodwhhzr%' then raise exception 'Arrêt : cette base n''est pas la production'; end if;
  if not exists (select 1 from vault.secrets where name = 'rouler_places_secret') then
    perform vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'rouler_places_secret', 'Signature des lieux de roulage (site ↔ base)');
  end if;
end $$;
select (select count(*) from vault.decrypted_secrets where name = 'rouler_places_secret' and decrypted_secret ~ '^[0-9a-f]{64}$') as secret_64_hex;
