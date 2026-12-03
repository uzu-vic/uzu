-- « Où rouler ? » étape 3 (D5) — BASE DE TEST : secret de signature des lieux, créé seulement s'il n'existe pas, jamais affiché.
-- Le même secret doit être copié par Ali dans Vercel (variable ROULER_PLACES_SECRET, environnement Preview) :
-- Supabase (uzu-test) → Project Settings → Vault → rouler_places_secret → afficher → copier. Jamais dans un message ni un journal.
do $$ begin
  if not exists (select 1 from vault.secrets where name = 'rouler_places_secret') then
    perform vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'rouler_places_secret', 'Signature des lieux de roulage (site ↔ base)');
  end if;
end $$;
select (select count(*) from vault.decrypted_secrets where name = 'rouler_places_secret' and decrypted_secret ~ '^[0-9a-f]{64}$') as secret_64_hex,
       (select schedule from cron.job where jobname = 'rouler-expire') as rangement,
       (select count(*) from public.rouler_settings) as reglages;
