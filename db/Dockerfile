FROM postgres:16

ENV TZ=America/Merida \
    PGTZ=America/Merida

# Scripts de inicialización: se ejecutan en orden alfabético la primera vez
# que se crea el volumen de datos (01_schema → 02_triggers → 03_seed).
# Si cambias algún .sql: docker compose down -v && docker compose up --build
COPY init/ /docker-entrypoint-initdb.d/

EXPOSE 5432
