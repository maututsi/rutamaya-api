#!/usr/bin/env bash
# =====================================================================
#  RutaMaya · db/tests/run_all.sh — Corre las pruebas de los triggers
#
#  Requiere la BD levantada:   docker compose up -d --build db
#  Uso (desde ordinario/):     bash db/tests/run_all.sh
#
#  Cada script se envía a psql dentro del contenedor, precedido de
#  _helpers.sql. Todos terminan en ROLLBACK: no modifican la base.
# =====================================================================
set -u

DIR="$(cd "$(dirname "$0")" && pwd)"
COMPOSE_FILE="$DIR/../../docker-compose.yml"
fallidos=()

for f in "$DIR"/[0-9][0-9]_*.sql; do
    nombre="$(basename "$f")"
    echo
    echo "=== $nombre ==="
    if ! cat "$DIR/_helpers.sql" "$f" \
        | docker compose -f "$COMPOSE_FILE" exec -T db \
            sh -c 'psql -X -q -v ON_ERROR_STOP=1 -U $POSTGRES_USER -d $POSTGRES_DB'; then
        fallidos+=("$nombre")
    fi
done

echo
if [ ${#fallidos[@]} -eq 0 ]; then
    echo "Todas las pruebas pasaron."
else
    echo "Pruebas con fallas: ${fallidos[*]}"
    exit 1
fi
