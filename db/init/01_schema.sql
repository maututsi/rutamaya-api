-- =====================================================================
--  RutaMaya · Sistema de Gestión Integral para Terminal de Autobuses
--  01_schema.sql — Estructura de la base de datos
--
--  Orden de creación (por dependencias de llaves foráneas):
--    1. Catálogos      → terminal, ruta, ruta_escala, tipo_servicio,
--                        tarifa_tramo, tipo_descuento, tipo_licencia,
--                        conductor, distribucion_asientos, asiento,
--                        autobus, anden, pasajero
--    2. Operación      → corrida, corrida_escala, asignacion_unidad,
--                        asignacion_conductor, asignacion_anden
--    3. Venta          → boleto, pago, historial_boleto
--    4. Equipaje       → equipaje, historial_equipaje
--    5. Índices de apoyo para los triggers
-- =====================================================================

SET client_encoding = 'UTF8';


-- =====================================================================
-- 1. CATÁLOGOS
-- =====================================================================

-- Terminales o paradas donde puede hacer escala una ruta (P1, P4)
CREATE TABLE terminal (
    id_terminal  INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    clave        VARCHAR(10)  NOT NULL UNIQUE,          -- MID, VLD, CUN, PDC...
    nombre       VARCHAR(100) NOT NULL,
    ciudad       VARCHAR(80)  NOT NULL,
    entidad      VARCHAR(50)  NOT NULL                  -- entidad federativa
);

-- Ruta: se define una sola vez; sus paradas viven en ruta_escala (P1)
CREATE TABLE ruta (
    id_ruta  INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    clave    VARCHAR(20)  NOT NULL UNIQUE,
    nombre   VARCHAR(120) NOT NULL,
    activa   BOOLEAN      NOT NULL DEFAULT TRUE
);

-- Secuencia ordenada de escalas de cada ruta (P1).
-- El "orden" es el que usan boleto.orden_escala_origen / _destino (P2, T2).
CREATE TABLE ruta_escala (
    id_ruta           INT          NOT NULL REFERENCES ruta (id_ruta),
    orden             SMALLINT     NOT NULL CHECK (orden >= 1),
    id_terminal       INT          NOT NULL REFERENCES terminal (id_terminal),
    km_desde_origen   NUMERIC(7,2) NOT NULL CHECK (km_desde_origen >= 0),
    min_desde_origen  INT          NOT NULL CHECK (min_desde_origen >= 0),  -- llegada estimada
    min_parada        INT          NOT NULL DEFAULT 0 CHECK (min_parada >= 0),
    PRIMARY KEY (id_ruta, orden),
    UNIQUE (id_ruta, id_terminal),                     -- una terminal no se repite en la ruta
    CONSTRAINT chk_ruta_escala_origen_en_cero
        CHECK (orden <> 1 OR (km_desde_origen = 0 AND min_desde_origen = 0))
);

-- Tipos de servicio: ECONOMICO, PRIMERA_CLASE, EJECUTIVO (P1)
CREATE TABLE tipo_servicio (
    id_tipo_servicio  INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    nombre            VARCHAR(30) NOT NULL UNIQUE
);

-- Tarifa de cada tramo consecutivo (orden_origen → orden_origen + 1) por servicio (P1).
-- El precio de un boleto 1→3 es tramo(1→2) + tramo(2→3).
CREATE TABLE tarifa_tramo (
    id_ruta           INT           NOT NULL,
    orden_origen      SMALLINT      NOT NULL,
    id_tipo_servicio  INT           NOT NULL REFERENCES tipo_servicio (id_tipo_servicio),
    precio            NUMERIC(10,2) NOT NULL CHECK (precio > 0),
    PRIMARY KEY (id_ruta, orden_origen, id_tipo_servicio),
    FOREIGN KEY (id_ruta, orden_origen) REFERENCES ruta_escala (id_ruta, orden)
);

-- Descuentos: NINGUNO, ESTUDIANTE, INAPAM, MENOR, REDONDO (P2)
CREATE TABLE tipo_descuento (
    id_tipo_descuento  INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    clave              VARCHAR(20)  NOT NULL UNIQUE,
    descripcion        VARCHAR(100) NOT NULL,
    porcentaje         NUMERIC(5,2) NOT NULL CHECK (porcentaje BETWEEN 0 AND 100)
);

-- Tipos de licencia federal (A = pasaje, B = carga, ...) (P3)
CREATE TABLE tipo_licencia (
    id_tipo_licencia  INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    clave             VARCHAR(5)   NOT NULL UNIQUE,
    descripcion       VARCHAR(150) NOT NULL
);

-- Conductores (P3, T3)
CREATE TABLE conductor (
    id_conductor                INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    nombre                      VARCHAR(80)  NOT NULL,
    apellidos                   VARCHAR(100) NOT NULL,
    num_licencia                VARCHAR(20)  NOT NULL UNIQUE,
    id_tipo_licencia            INT          NOT NULL REFERENCES tipo_licencia (id_tipo_licencia),
    fecha_vencimiento_licencia  DATE         NOT NULL,
    activo                      BOOLEAN      NOT NULL DEFAULT TRUE
);

-- Plantilla de asientos compartida por autobuses del mismo modelo (P2, P3).
-- Permite reasignar un autobús sin invalidar los boletos vendidos.
CREATE TABLE distribucion_asientos (
    id_distribucion  INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    nombre           VARCHAR(60) NOT NULL UNIQUE,
    total_asientos   SMALLINT    NOT NULL CHECK (total_asientos > 0)
);

CREATE TABLE asiento (
    id_asiento       INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    id_distribucion  INT         NOT NULL REFERENCES distribucion_asientos (id_distribucion),
    numero           SMALLINT    NOT NULL CHECK (numero > 0),
    ubicacion        VARCHAR(10) NOT NULL CHECK (ubicacion IN ('VENTANA', 'PASILLO')),
    UNIQUE (id_distribucion, numero),
    UNIQUE (id_asiento, id_distribucion)               -- destino de la FK compuesta de boleto
);

-- Flotilla (P3)
CREATE TABLE autobus (
    id_autobus                  INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    num_economico               VARCHAR(10) NOT NULL UNIQUE,
    placas                      VARCHAR(10) NOT NULL UNIQUE,
    marca                       VARCHAR(40),
    modelo                      VARCHAR(40),
    anio                        SMALLINT CHECK (anio BETWEEN 1990 AND 2100),
    id_distribucion             INT         NOT NULL REFERENCES distribucion_asientos (id_distribucion),
    id_tipo_licencia_requerida  INT         NOT NULL REFERENCES tipo_licencia (id_tipo_licencia),
    estado_mantenimiento        VARCHAR(20) NOT NULL DEFAULT 'OPERATIVO'
        CHECK (estado_mantenimiento IN ('OPERATIVO', 'EN_MANTENIMIENTO', 'FUERA_DE_SERVICIO')),
    UNIQUE (id_autobus, id_distribucion)               -- destino de la FK compuesta de asignacion_unidad
);

-- Andenes por terminal, clasificados por tipo de operación y con cupo simultáneo (P4, T4)
CREATE TABLE anden (
    id_anden        INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    id_terminal     INT         NOT NULL REFERENCES terminal (id_terminal),
    numero          SMALLINT    NOT NULL CHECK (numero > 0),
    tipo_operacion  VARCHAR(10) NOT NULL CHECK (tipo_operacion IN ('ABORDAJE', 'DESCENSO', 'PASO')),
    cupo_maximo     SMALLINT    NOT NULL CHECK (cupo_maximo > 0),
    UNIQUE (id_terminal, numero)
);

-- Pasajeros (P2, P5)
CREATE TABLE pasajero (
    id_pasajero       INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    nombre            VARCHAR(80)  NOT NULL,
    apellidos         VARCHAR(100) NOT NULL,
    fecha_nacimiento  DATE,
    telefono          VARCHAR(15),
    correo            VARCHAR(120)
);


-- =====================================================================
-- 2. OPERACIÓN
-- =====================================================================

-- Corrida: viaje en fecha y hora sobre una ruta (P1).
-- No guarda autobús ni conductores: eso vive en las tablas de asignación (P3).
CREATE TABLE corrida (
    id_corrida               INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    id_ruta                  INT         NOT NULL REFERENCES ruta (id_ruta),
    id_tipo_servicio         INT         NOT NULL REFERENCES tipo_servicio (id_tipo_servicio),
    id_distribucion          INT         NOT NULL REFERENCES distribucion_asientos (id_distribucion),
    fecha_hora_salida_prog   TIMESTAMP   NOT NULL,
    fecha_hora_llegada_prog  TIMESTAMP   NOT NULL,
    estado                   VARCHAR(15) NOT NULL DEFAULT 'PROGRAMADA'
        CHECK (estado IN ('PROGRAMADA', 'EN_RUTA', 'FINALIZADA', 'CANCELADA')),
    fecha_creacion           TIMESTAMP   NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT chk_corrida_horario CHECK (fecha_hora_llegada_prog > fecha_hora_salida_prog),
    UNIQUE (id_corrida, id_ruta),                      -- destino de la FK compuesta de corrida_escala
    UNIQUE (id_corrida, id_distribucion)               -- destino de las FK compuestas de boleto y asignacion_unidad
);

-- Itinerario real de cada corrida: horas programadas vs reales por escala (P1).
-- Se genera a partir de ruta_escala al crear la corrida (E1).
CREATE TABLE corrida_escala (
    id_corrida    INT       NOT NULL,
    id_ruta       INT       NOT NULL,
    orden         SMALLINT  NOT NULL,
    llegada_prog  TIMESTAMP,                           -- NULL en la escala de origen
    salida_prog   TIMESTAMP,                           -- NULL en el destino final
    llegada_real  TIMESTAMP,
    salida_real   TIMESTAMP,
    PRIMARY KEY (id_corrida, orden),
    FOREIGN KEY (id_corrida, id_ruta) REFERENCES corrida (id_corrida, id_ruta),
    FOREIGN KEY (id_ruta, orden)      REFERENCES ruta_escala (id_ruta, orden),
    CONSTRAINT chk_corrida_escala_con_hora CHECK (llegada_prog IS NOT NULL OR salida_prog IS NOT NULL),
    CONSTRAINT chk_corrida_escala_orden_horas
        CHECK (salida_prog IS NULL OR llegada_prog IS NULL OR salida_prog >= llegada_prog)
);

-- Autobús asignado a la corrida, con historial de reasignaciones (P3, T1).
-- La FK compuesta obliga a que el autobús tenga la misma distribución que la corrida.
CREATE TABLE asignacion_unidad (
    id_asignacion_unidad  INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    id_corrida            INT         NOT NULL,
    id_autobus            INT         NOT NULL,
    id_distribucion       INT         NOT NULL,
    estado_asignacion     VARCHAR(15) NOT NULL DEFAULT 'ASIGNADA'
        CHECK (estado_asignacion IN ('ASIGNADA', 'LIBERADO', 'REEMPLAZADA')),
    motivo                VARCHAR(200),
    fecha_asignacion      TIMESTAMP   NOT NULL DEFAULT CURRENT_TIMESTAMP,
    fecha_liberacion      TIMESTAMP,
    FOREIGN KEY (id_corrida, id_distribucion) REFERENCES corrida (id_corrida, id_distribucion),
    FOREIGN KEY (id_autobus, id_distribucion) REFERENCES autobus (id_autobus, id_distribucion)
);

-- Solo un autobús activo por corrida
CREATE UNIQUE INDEX ux_unidad_activa_por_corrida
    ON asignacion_unidad (id_corrida)
    WHERE estado_asignacion = 'ASIGNADA';

-- Conductores asignados: titular y relevo, con historial (P3, T1, T3)
CREATE TABLE asignacion_conductor (
    id_asignacion_conductor  INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    id_corrida               INT         NOT NULL REFERENCES corrida (id_corrida),
    id_conductor             INT         NOT NULL REFERENCES conductor (id_conductor),
    rol                      VARCHAR(10) NOT NULL CHECK (rol IN ('TITULAR', 'RELEVO')),
    estado_asignacion        VARCHAR(15) NOT NULL DEFAULT 'ASIGNADA'
        CHECK (estado_asignacion IN ('ASIGNADA', 'LIBERADO', 'REEMPLAZADA')),
    motivo                   VARCHAR(200),
    fecha_asignacion         TIMESTAMP   NOT NULL DEFAULT CURRENT_TIMESTAMP,
    fecha_liberacion         TIMESTAMP
);

-- Máximo un titular y un relevo activos por corrida
CREATE UNIQUE INDEX ux_rol_activo_por_corrida
    ON asignacion_conductor (id_corrida, rol)
    WHERE estado_asignacion = 'ASIGNADA';

-- Un mismo conductor no puede ser titular y relevo de la misma corrida
CREATE UNIQUE INDEX ux_conductor_activo_por_corrida
    ON asignacion_conductor (id_corrida, id_conductor)
    WHERE estado_asignacion = 'ASIGNADA';

-- Ocupación temporal de andenes por llegada o salida en cada escala (P4, T1, T4)
CREATE TABLE asignacion_anden (
    id_asignacion_anden  INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    id_corrida           INT         NOT NULL,
    orden_escala         SMALLINT    NOT NULL,
    id_anden             INT         NOT NULL REFERENCES anden (id_anden),
    tipo_movimiento      VARCHAR(10) NOT NULL CHECK (tipo_movimiento IN ('LLEGADA', 'SALIDA')),
    hora_inicio_prog     TIMESTAMP   NOT NULL,
    hora_fin_prog        TIMESTAMP   NOT NULL,
    hora_inicio_real     TIMESTAMP,
    hora_fin_real        TIMESTAMP,
    estado_ocupacion     VARCHAR(15) NOT NULL DEFAULT 'PROGRAMADA'
        CHECK (estado_ocupacion IN ('PROGRAMADA', 'OCUPADA', 'LIBERADA', 'CANCELADA')),
    FOREIGN KEY (id_corrida, orden_escala) REFERENCES corrida_escala (id_corrida, orden),
    CONSTRAINT chk_anden_ventana_prog CHECK (hora_fin_prog > hora_inicio_prog),
    CONSTRAINT chk_anden_ventana_real
        CHECK (hora_fin_real IS NULL OR hora_inicio_real IS NULL OR hora_fin_real > hora_inicio_real)
);


-- =====================================================================
-- 3. VENTA DE BOLETOS
-- =====================================================================

CREATE TABLE boleto (
    id_boleto             INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    folio                 VARCHAR(20)   NOT NULL UNIQUE,
    id_corrida            INT           NOT NULL,
    id_distribucion       INT           NOT NULL,
    id_asiento            INT           NOT NULL,
    id_pasajero           INT           NOT NULL REFERENCES pasajero (id_pasajero),
    orden_escala_origen   SMALLINT      NOT NULL,
    orden_escala_destino  SMALLINT      NOT NULL,
    id_tipo_descuento     INT           NOT NULL REFERENCES tipo_descuento (id_tipo_descuento),
    precio_base           NUMERIC(10,2) NOT NULL CHECK (precio_base >= 0),
    monto_descuento       NUMERIC(10,2) NOT NULL DEFAULT 0 CHECK (monto_descuento >= 0),
    total                 NUMERIC(10,2) GENERATED ALWAYS AS (precio_base - monto_descuento) STORED,
    estado                VARCHAR(15)   NOT NULL DEFAULT 'EMITIDO'
        CHECK (estado IN ('EMITIDO', 'CONFIRMADO', 'USADO', 'CANCELADO')),
    id_boleto_regreso     INT REFERENCES boleto (id_boleto),       -- viaje redondo
    observacion_cambio    VARCHAR(200),                            -- motivo que registra T6
    fecha_emision         TIMESTAMP     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    fecha_cancelacion     TIMESTAMP,
    CONSTRAINT chk_boleto_tramo          CHECK (orden_escala_destino > orden_escala_origen),
    CONSTRAINT chk_boleto_descuento      CHECK (monto_descuento <= precio_base),
    CONSTRAINT chk_boleto_regreso_propio CHECK (id_boleto_regreso IS NULL OR id_boleto_regreso <> id_boleto),
    UNIQUE (id_boleto, id_corrida),                                 -- destino de la FK compuesta de equipaje
    -- El asiento debe pertenecer a la distribución de la corrida
    FOREIGN KEY (id_corrida, id_distribucion) REFERENCES corrida (id_corrida, id_distribucion),
    FOREIGN KEY (id_asiento, id_distribucion) REFERENCES asiento (id_asiento, id_distribucion),
    -- Origen y destino deben ser escalas reales de la corrida
    FOREIGN KEY (id_corrida, orden_escala_origen)  REFERENCES corrida_escala (id_corrida, orden),
    FOREIGN KEY (id_corrida, orden_escala_destino) REFERENCES corrida_escala (id_corrida, orden)
);

-- Pagos y reembolsos (parciales) del boleto. Solo inserción: la tabla misma es el historial (P2)
CREATE TABLE pago (
    id_pago     INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    id_boleto   INT           NOT NULL REFERENCES boleto (id_boleto),
    tipo        VARCHAR(10)   NOT NULL CHECK (tipo IN ('PAGO', 'REEMBOLSO')),
    metodo      VARCHAR(15)   NOT NULL CHECK (metodo IN ('EFECTIVO', 'TARJETA', 'TRANSFERENCIA')),
    monto       NUMERIC(10,2) NOT NULL CHECK (monto > 0),
    referencia  VARCHAR(50),
    fecha_pago  TIMESTAMP     NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- Historial de cambios del boleto; lo llena trg_after_auditar_boleto (P2, T6)
CREATE TABLE historial_boleto (
    id_historial      INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    id_boleto         INT         NOT NULL REFERENCES boleto (id_boleto),
    tipo_cambio       VARCHAR(20) NOT NULL CHECK (tipo_cambio IN
        ('EMISION', 'CAMBIO_ASIENTO', 'CAMBIO_TRAMO', 'CAMBIO_HORARIO', 'CANCELACION', 'CAMBIO_ESTADO')),
    id_corrida_ant    INT,       id_corrida_nuevo  INT,
    id_asiento_ant    INT,       id_asiento_nuevo  INT,
    origen_ant        SMALLINT,  origen_nuevo      SMALLINT,
    destino_ant       SMALLINT,  destino_nuevo     SMALLINT,
    estado_ant        VARCHAR(15), estado_nuevo    VARCHAR(15),
    fecha_cambio      TIMESTAMP   NOT NULL DEFAULT CURRENT_TIMESTAMP,
    observacion       VARCHAR(200)
);


-- =====================================================================
-- 4. EQUIPAJE EN BODEGA
-- =====================================================================

-- Cada pieza ligada a un boleto y su corrida, con talón único (P5, T1, T5).
-- La FK compuesta garantiza que la corrida del equipaje sea la de su boleto;
-- ON UPDATE CASCADE la mantiene alineada si el boleto cambia de horario.
CREATE TABLE equipaje (
    id_equipaje          INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    id_boleto            INT          NOT NULL,
    id_corrida           INT          NOT NULL,
    codigo_talon         VARCHAR(20)  NOT NULL UNIQUE,
    descripcion          VARCHAR(200) NOT NULL,
    peso_kg              NUMERIC(5,2) NOT NULL CHECK (peso_kg > 0 AND peso_kg <= 50),
    estado               VARCHAR(25)  NOT NULL DEFAULT 'DOCUMENTADO'
        CHECK (estado IN ('DOCUMENTADO', 'EN_TRANSITO', 'DESCARGADO', 'ENTREGADO',
                          'DEVOLUCION_PENDIENTE', 'DEVUELTO')),
    validado_por_talon   BOOLEAN      NOT NULL DEFAULT FALSE,
    fecha_documentacion  TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    fecha_entrega        TIMESTAMP,
    observacion_estado   VARCHAR(200),
    FOREIGN KEY (id_boleto, id_corrida) REFERENCES boleto (id_boleto, id_corrida) ON UPDATE CASCADE
);

-- Auditoría de cambios de estado; la llena trg_after_update_equipaje (P5, T5)
CREATE TABLE historial_equipaje (
    id_historial     INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    id_equipaje      INT         NOT NULL REFERENCES equipaje (id_equipaje),
    estado_anterior  VARCHAR(25),
    estado_nuevo     VARCHAR(25) NOT NULL,
    fecha_cambio     TIMESTAMP   NOT NULL DEFAULT CURRENT_TIMESTAMP,
    observacion      VARCHAR(200)
);


-- =====================================================================
-- 5. ÍNDICES DE APOYO PARA LOS TRIGGERS Y CONSULTAS
-- =====================================================================

-- T2: búsqueda de traslape por corrida + asiento entre boletos vigentes
CREATE INDEX ix_boleto_corrida_asiento_vigente
    ON boleto (id_corrida, id_asiento)
    WHERE estado IN ('EMITIDO', 'CONFIRMADO');

-- T3: corridas activas de un conductor
CREATE INDEX ix_asig_conductor_activa
    ON asignacion_conductor (id_conductor)
    WHERE estado_asignacion = 'ASIGNADA';

-- T4: ocupación de un andén por ventana horaria
CREATE INDEX ix_asig_anden_ventana
    ON asignacion_anden (id_anden, hora_inicio_prog, hora_fin_prog)
    WHERE estado_ocupacion IN ('PROGRAMADA', 'OCUPADA');

-- T1: cascada de cancelación por corrida
CREATE INDEX ix_asig_unidad_corrida ON asignacion_unidad (id_corrida);
CREATE INDEX ix_asig_anden_corrida  ON asignacion_anden (id_corrida);
CREATE INDEX ix_equipaje_corrida    ON equipaje (id_corrida);

-- Consultas del frontend
CREATE INDEX ix_corrida_estado_salida  ON corrida (estado, fecha_hora_salida_prog);
CREATE INDEX ix_historial_boleto       ON historial_boleto (id_boleto);
CREATE INDEX ix_historial_equipaje     ON historial_equipaje (id_equipaje);
