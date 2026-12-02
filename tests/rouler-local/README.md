# « Où rouler ? » — essais locaux (PostgreSQL 16, sans accès à la production ni à la base de test)

| Fichier | Rôle |
| --- | --- |
| `build.sh` | Reconstruit une base locale « base de test » : production (lots 5 et 6) + 9 à 13 + 14a0 à 14b, et 14c si `STEP3=1` |
| `concurrence.sh` | Deux acceptations vraiment simultanées (deux connexions) sur la même personne : une seule passe, l'autre expire |
| `conc_setup.sql`, `conc_accept.sql` | Données fictives et acceptation utilisées par `concurrence.sh` |

Contrôles : `db/uzu-14b-rouler-controles.sql` (68) et `db/uzu-14c-rouler-propositions-controles.sql` (69), dans la base locale.
Signature des lieux site ↔ base : `PSQL_DB=rl node tests/places_unit.mjs`.
