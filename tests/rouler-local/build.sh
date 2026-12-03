#!/bin/bash
# Base locale « base de test » pour « Où rouler ? » : production reconstruite + 9..13 + 14a0..14b (+ 14c si STEP3=1)
set -e
DB=${DB:-rl}; R=/home/claude/uzu-repo; M=/home/claude/uzu-media
bash $M/tests/prod-prep/build-prod.sh $DB > /dev/null
run(){ cp "$1" /tmp/rl_run.sql; chmod 644 /tmp/rl_run.sql; su postgres -c "psql -v ON_ERROR_STOP=1 -q -d $DB -f /tmp/rl_run.sql" > /tmp/rl_out.txt 2>&1 || { echo "ÉCHEC: $1"; tail -8 /tmp/rl_out.txt; exit 1; }; }
c(){ su postgres -c "psql -d $DB -Atc \"$1\""; }
for f in uzu-9-bibliotheque uzu-10-journal uzu-11-journal-vue uzu-12-focus-groupes uzu-13-class-media; do run $R/db/$f.sql; done
c "update vault.secrets_t set decrypted_secret = 'https://ntypsrdwxrkanahhuixx.supabase.co/functions/v1/class-media' where name = 'class_media_function_url'" >/dev/null || true
c "create or replace function vault.create_secret(new_secret text, new_name text default null, new_description text default '') returns uuid language sql as \\\$\\\$ insert into vault.secrets_t values (new_name, new_secret) returning gen_random_uuid() \\\$\\\$" >/dev/null
run $R/db/uzu-14a0-communes.sql
cp $R/db/data/geo_communes.csv /tmp/geo.csv; chmod 644 /tmp/geo.csv
c "\\copy public.geo_communes from '/tmp/geo.csv' with (format csv, header true)" >/dev/null
for f in uzu-14a-annuaire uzu-14a2-referent uzu-14b-rouler; do run $R/db/$f.sql; done
[ "$STEP3" = 1 ] && run $R/db/uzu-14c-rouler-propositions.sql
echo "base prête : $DB"
