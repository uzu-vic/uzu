#!/bin/bash
# Deux acceptations simultanées (deux connexions) qui réservent Xray sur 10:00-11:00 et 10:30-11:30 : une seule passe.
DB=${DB:-rl}; cd "$(dirname "$0")"; chmod 644 conc_*.sql
P="su postgres -c"
$P "psql -d $DB -q -v ON_ERROR_STOP=1 -f conc_setup.sql" >/dev/null || exit 1
$P "psql -d $DB -At -v pid=00000000-0000-0000-0000-0000000000a1 -v pause=3 -f conc_accept.sql" > /tmp/conc_a.txt 2>&1 &
sleep 0.5
start=$(date +%s.%N)
$P "psql -d $DB -At -v pid=00000000-0000-0000-0000-0000000000b2 -v pause=0 -f conc_accept.sql" > /tmp/conc_b.txt 2>&1
end=$(date +%s.%N); wait
echo "A: $(grep '^R:' /tmp/conc_a.txt)   B: $(grep '^R:' /tmp/conc_b.txt)   attente de B : $(echo "$end - $start" | bc | cut -c1-4) s"
$P "psql -d $DB -At -c \"select string_agg(id::text || '=' || status || coalesce('/' || closed_reason, ''), ' ' order by id) from public.rouler_proposals where id::text like '00000000-0000-0000-0000-0000000000%'; select count(*) from public.rouler_bookings where user_id = '00000000-0000-0000-0000-00000000c0c3'\""
$P "psql -d $DB -q -c \"delete from auth.users where email like 'cc-%@uzu.invalid'; delete from public.rouler_places where source_ref = 'cc-test'; delete from public.notifications where dedupe like 'roulage:00000000-0000-0000-0000-0000000000%'\""
