# RutaMaya · API y base de datos

API y base de datos del sistema de gestión para la terminal de autobuses **RutaMaya** (proyecto ordinario de Administración de Bases de Datos). Cubre rutas con escalas, venta de boletos por tramo, asignación de flotilla y conductores, control de andenes y equipaje documentado.

Las reglas de negocio viven en la base de datos: **7 triggers en PostgreSQL** bloquean las operaciones inválidas y la API devuelve qué trigger lo hizo.

| Capa | Tecnología |
|---|---|
| Base de datos | PostgreSQL 16 (schema, triggers y seed en SQL) |
| API | Node 24 · Express 5 · `pg` sin ORM · zod |
| Infraestructura | Docker Compose (db + api) |

Repositorios relacionados:

- Interfaz: [maututsi/rutamaya-frontend](https://github.com/maututsi/rutamaya-frontend)
- Proyecto completo (los dos como submódulos, más pgAdmin y el guion de demo): [maututsi/admin-db-moreira-palma](https://github.com/maututsi/admin-db-moreira-palma/tree/main/ordinario)

---

## Cómo levantarlo

Requisito: **Docker Desktop**. Node 22+ solo para las pruebas de la API o para desarrollar fuera de Docker.

```powershell
docker compose up -d --build
```

La base se crea vacía y los scripts de `db/init/` la llenan en orden: schema → triggers → seed.

| Servicio | Dirección | Credenciales |
|---|---|---|
| API | http://localhost:4000/api/health | — |
| PostgreSQL | `localhost:5434` | usuario, contraseña y BD: `rutamaya` |

Los puertos y credenciales se cambian copiando `.env.example` como `.env`. Si el 5434 ya está ocupado:

```powershell
$env:DB_PORT=5435; docker compose up -d --build
```

Para volver a la base recién creada (los scripts de init solo corren con el volumen vacío):

```powershell
docker compose down -v
```

---

## Estructura

```
├── docker-compose.yml        db + api
├── .env.example
├── db/
│   ├── Dockerfile            copia init/ a /docker-entrypoint-initdb.d/
│   ├── init/                 01_schema.sql · 02_triggers.sql · 03_seed.sql
│   └── tests/                pruebas SQL de cada trigger + run_all.sh / run_all.ps1
└── backend/
    ├── Dockerfile
    ├── src/
    │   ├── app.js · server.js · routes.js · config.js
    │   ├── db/               pool.js · transaction.js (withTransaction)
    │   ├── middlewares/      errorHandler.js · validate.js (zod)
    │   ├── utils/            errores.js · respuesta.js · folios.js
    │   └── modules/          salud · catalogos · corridas · boletos · equipaje
    ├── tests/api.test.js     pruebas de la API (node:test)
    └── requests.http         peticiones de ejemplo (REST Client de VS Code)
```

Cada módulo sigue la arquitectura **routes → controller → service → repository**. Los services abren las transacciones con `withTransaction` (BEGIN / COMMIT / ROLLBACK) y los repositories solo contienen SQL parametrizado.

---

## Base de datos

23 tablas en cuatro áreas:

| Área | Tablas |
|---|---|
| Catálogos | `terminal`, `ruta`, `ruta_escala`, `tipo_servicio`, `tarifa_tramo`, `tipo_descuento`, `tipo_licencia`, `conductor`, `distribucion_asientos`, `asiento`, `autobus`, `anden`, `pasajero` |
| Operación | `corrida`, `corrida_escala`, `asignacion_unidad`, `asignacion_conductor`, `asignacion_anden` |
| Venta | `boleto`, `pago`, `historial_boleto` |
| Equipaje | `equipaje`, `historial_equipaje` |

Decisiones del modelo:

- **Asientos por distribución, no por autobús.** Reasignar un autobús con la misma distribución no invalida los boletos vendidos.
- **Tarifa por tramo consecutivo.** El precio de 1→3 es tramo(1→2) + tramo(2→3).
- **Llaves foráneas compuestas** para la integridad que no requiere trigger: el asiento del boleto pertenece a la distribución de la corrida, el origen y destino son escalas reales de la corrida y el equipaje viaja en la corrida de su boleto.
- **Estados** como `VARCHAR` + `CHECK` e **índices parciales** únicos (un autobús y un titular activos por corrida).

### Triggers

Todos los `RAISE EXCEPTION` llevan `USING HINT = '<nombre del trigger>'`; la API lo devuelve como `error.trigger`.

| # | Trigger | Tabla | Regla |
|---|---|---|---|
| T1 | `trg_after_cancelar_corrida` | `corrida` | Al cancelar: boletos → CANCELADO, conductores y autobús → LIBERADO, andenes → CANCELADA, equipaje documentado → DEVOLUCION_PENDIENTE |
| T2 | `trg_before_boleto_traslape` | `boleto` | Un asiento no puede tener boletos activos con tramos traslapados (1→2 y 2→4 conviven; 1→3 no); no se venden boletos en corridas canceladas o finalizadas |
| T3 | `trg_before_asignar_conductor` | `asignacion_conductor` | Conductor activo, licencia vigente en la fecha del viaje y compatible con el autobús, sin traslapes y con 8 h de descanso antes y después |
| T4 | `trg_before_asignar_anden` | `asignacion_anden` | No rebasar el cupo del andén en la misma ventana horaria; el andén es de la terminal de la escala y su tipo corresponde al movimiento |
| T5 | `trg_after_update_equipaje` | `equipaje` | ENTREGADO exige talón validado y fecha de entrega; cada cambio de estado (y la documentación inicial) queda en `historial_equipaje` |
| T6 | `trg_after_auditar_boleto` | `boleto` | *Adicional.* Emisión, cambios de asiento, tramo, horario o estado y cancelaciones quedan en `historial_boleto` |
| T7 | `trg_before_asignar_unidad` | `asignacion_unidad` | *Adicional.* Solo autobuses operativos, sin traslape y compatibles con la licencia de los conductores ya asignados |

T2, T3, T4 y T7 bloquean la fila padre con `SELECT … FOR UPDATE` para que dos transacciones simultáneas no pasen la validación al mismo tiempo.

### Datos de demostración

`03_seed.sql` carga 7 terminales, 4 rutas, 15 andenes, 7 autobuses, 9 conductores y 10 pasajeros, más 6 corridas con asignaciones, boletos, pagos y equipaje. Las fechas son relativas a `CURRENT_DATE`, así que las corridas siempre quedan en el futuro. Incluye casos para provocar cada trigger: licencia vencida, licencia por vencer, licencia de carga, conductor dado de baja, autobús en mantenimiento, andén con cupo 1 y un asiento vendido en dos tramos. El catálogo de escenarios está al final del archivo.

---

## API

Base: `http://localhost:4000/api`

| # | Endpoint | Trigger |
|---|---|---|
| E1 | `POST /corridas` | — (crea la corrida y su itinerario en una transacción) |
| E2 | `PATCH /corridas/:id/cancelar` | T1 (devuelve la cascada) |
| E3 | `POST /corridas/:id/asignar-conductor` | T3 |
| E4 | `POST /corridas/:id/asignar-anden` | T4 |
| E5 | `POST /boletos` | T2, T6 (con pago y viaje redondo opcional) |
| E6 | `PATCH /boletos/:id/cambiar-asiento` | T2, T6 |
| E7 | `POST /boletos/:id/equipaje` | T5 |
| E8 | `PATCH /equipaje/:id/estado` | T5 |
| — | `POST /corridas/:id/asignar-unidad` | T7 |

Consultas: catálogos (`/terminales`, `/rutas`, `/rutas/:id`, `/tipos-servicio`, `/distribuciones`, `/descuentos`, `/conductores`, `/autobuses`, `/andenes`, `/pasajeros`), `/corridas`, `/corridas/:id`, `/corridas/:id/asientos?origen=&destino=`, `/boletos/cotizacion`, `/boletos`, `/boletos/:id`, `/boletos/:id/historial`, `/equipaje`, `/equipaje/:id`, `/equipaje/:id/historial` y `/health`.

Todas las respuestas tienen la forma `{ ok: true, data }` o `{ ok: false, error: { code, message, trigger } }`:

| Situación | HTTP | `error.code` |
|---|---|---|
| Bloqueo de un trigger (`P0001`) | 409 | `REGLA_NEGOCIO`, con `trigger` = nombre del trigger |
| Registro duplicado (`23505`) | 409 | `DUPLICADO` |
| Referencia inexistente (`23503`) | 422 | `REFERENCIA_INVALIDA` |
| `CHECK`, dato faltante o formato (`23514`, `23502`, `22P02`) | 400 | `RESTRICCION_VIOLADA`, `DATO_FALTANTE`, `DATO_INVALIDO` |
| Validación de entrada (zod) | 400 | `VALIDACION`, con `detalles` por campo |
| Regla de la aplicación (estado o transición inválida, etc.) | 409 / 422 | código propio |

Ejemplo de bloqueo:

```json
{ "ok": false, "error": { "code": "REGLA_NEGOCIO",
  "message": "El autobús 3 está en estado EN_MANTENIMIENTO y no puede asignarse.",
  "trigger": "trg_before_asignar_unidad" } }
```

---

## Pruebas

Con los contenedores levantados:

```powershell
.\db\tests\run_all.ps1
```
Pruebas SQL (en Git Bash: `bash db/tests/run_all.sh`). 7 scripts, uno por trigger, con 102 casos: éxitos, bloqueos (verificando el `HINT`) y comprobaciones del estado. Cada script crea sus propios datos y termina en `ROLLBACK`.

```powershell
cd backend; npm test
```
Pruebas de la API (37 casos): cada endpoint con su caso válido y su 409, incluidos los rollbacks del reemplazo de autobús y del viaje redondo. No requiere `npm install`.

`backend/requests.http` tiene peticiones de ejemplo con los datos del seed para la extensión REST Client de VS Code.

---

## Desarrollo sin Docker

Con la base levantada (`docker compose up -d db`):

```powershell
cd backend; npm install; npm run dev
```

La API lee `backend/.env` (ver `backend/.env.example`), escucha en el puerto 3000 y se reinicia al guardar.
