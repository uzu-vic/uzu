-- Données fictives pour l'essai de concurrence (supprimées à la fin)
insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-00000000c0a1','cc-a@uzu.invalid','{"name":"Cc Alpha"}'),
  ('00000000-0000-0000-0000-00000000c0b2','cc-b@uzu.invalid','{"name":"Cc Beta"}'),
  ('00000000-0000-0000-0000-00000000c0c3','cc-x@uzu.invalid','{"name":"Cc Xray"}');
insert into public.rouler_profiles (user_id, visibility, home_insee, disciplines, intensities, adult_declared_at, consent_at, safety_ack_at)
select u::uuid, 'uzu', '33063', '{jjb_gi}', '{technique}', now(), now(), now()
  from unnest(array['00000000-0000-0000-0000-00000000c0a1','00000000-0000-0000-0000-00000000c0b2','00000000-0000-0000-0000-00000000c0c3']) u;
insert into public.rouler_availabilities (user_id, insee, tz, starts_at, ends_at, disciplines, intensities, places)
values ('00000000-0000-0000-0000-00000000c0c3', '33063', 'Europe/Paris', date_trunc('hour', now()) + interval '1 day', date_trunc('hour', now()) + interval '1 day 3 hours', '{jjb_gi}', '{technique}', '{club}');
insert into public.rouler_places (id, source, source_ref, name, category) values ('00000000-0000-0000-0000-00000000cc01','osm','cc-test','Cc salle','dojo');
insert into public.rouler_proposals (id, user_lo, user_hi, opener, author, target, starts_at, ends_at, tz, discipline, intensity, intention, place_mode, place_id) values
 ('00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-00000000c0a1','00000000-0000-0000-0000-00000000c0c3','00000000-0000-0000-0000-00000000c0a1','00000000-0000-0000-0000-00000000c0a1','00000000-0000-0000-0000-00000000c0c3',
  date_trunc('hour', now()) + interval '1 day', date_trunc('hour', now()) + interval '1 day 1 hour','Europe/Paris','jjb_gi','technique','libre','ext','00000000-0000-0000-0000-00000000cc01'),
 ('00000000-0000-0000-0000-0000000000b2', '00000000-0000-0000-0000-00000000c0b2','00000000-0000-0000-0000-00000000c0c3','00000000-0000-0000-0000-00000000c0b2','00000000-0000-0000-0000-00000000c0b2','00000000-0000-0000-0000-00000000c0c3',
  date_trunc('hour', now()) + interval '1 day 30 minutes', date_trunc('hour', now()) + interval '1 day 90 minutes','Europe/Paris','jjb_gi','technique','libre','ext','00000000-0000-0000-0000-00000000cc01');
