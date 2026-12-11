-- =====================================================================
--  RutaMaya · 03_seed.sql — Datos iniciales
--
--  1. Catálogos que pide el PDF: terminales, rutas con escalas, andenes,
--     autobuses y conductores.
--  2. Catálogos de soporte: tipos de servicio, tarifas por tramo, descuentos,
--     tipos de licencia, distribuciones, asientos y pasajeros.
--  3. Operación de demostración: corridas con unidad, conductores, andenes,
--     boletos, pagos y equipaje, listas para provocar cada trigger.
--
--  Todas las fechas son relativas a CURRENT_DATE, así que el seed siempre
--  genera corridas futuras sin importar el día en que se levante la BD.
--  Los datos de operación se insertan con los triggers activos: si alguno
--  violara una regla, la carga del seed fallaría.
--  Cada INSERT … SELECT lleva ORDER BY para que los id generados sigan el
--  orden en que aparecen las filas (p. ej. Juan = conductor 1).
--  Al final del archivo hay un catálogo de escenarios para la demo.
-- =====================================================================

SET client_encoding = 'UTF8';


-- =====================================================================
-- 1. CATÁLOGOS DEL PDF
-- =====================================================================

INSERT INTO terminal (clave, nombre, ciudad, entidad) VALUES
    ('MID', 'Terminal de Autobuses Mérida Centro',  'Mérida',           'Yucatán'),
    ('VLD', 'Terminal de Autobuses Valladolid',     'Valladolid',       'Yucatán'),
    ('CUN', 'Terminal de Autobuses Cancún Centro',  'Cancún',           'Quintana Roo'),
    ('PDC', 'Terminal de Autobuses Playa del Carmen','Playa del Carmen', 'Quintana Roo'),
    ('TUL', 'Terminal de Autobuses Tulum',          'Tulum',            'Quintana Roo'),
    ('CHE', 'Terminal de Autobuses Chetumal',       'Chetumal',         'Quintana Roo'),
    ('CAM', 'Terminal de Autobuses Campeche',       'Campeche',         'Campeche');

INSERT INTO ruta (clave, nombre) VALUES
    ('MID-PDC', 'Mérida – Playa del Carmen (vía Valladolid y Cancún)'),
    ('PDC-MID', 'Playa del Carmen – Mérida (vía Cancún y Valladolid)'),
    ('MID-CAM', 'Mérida – Campeche (directo)'),
    ('CUN-CHE', 'Cancún – Chetumal (vía Playa del Carmen y Tulum)');

-- Escalas: km y minutos acumulados desde el origen; min_parada = tiempo detenido en la escala
INSERT INTO ruta_escala (id_ruta, orden, id_terminal, km_desde_origen, min_desde_origen, min_parada)
SELECT r.id_ruta, v.orden, t.id_terminal, v.km, v.minutos, v.parada
FROM (VALUES
    ('MID-PDC', 1, 'MID',   0,   0,  0),
    ('MID-PDC', 2, 'VLD', 160, 150, 10),
    ('MID-PDC', 3, 'CUN', 320, 300, 15),
    ('MID-PDC', 4, 'PDC', 388, 370,  0),

    ('PDC-MID', 1, 'PDC',   0,   0,  0),
    ('PDC-MID', 2, 'CUN',  68,  55, 15),
    ('PDC-MID', 3, 'VLD', 228, 210, 10),
    ('PDC-MID', 4, 'MID', 388, 370,  0),

    ('MID-CAM', 1, 'MID',   0,   0,  0),
    ('MID-CAM', 2, 'CAM', 175, 150,  0),

    ('CUN-CHE', 1, 'CUN',   0,   0,  0),
    ('CUN-CHE', 2, 'PDC',  68,  60, 10),
    ('CUN-CHE', 3, 'TUL', 131, 125, 10),
    ('CUN-CHE', 4, 'CHE', 382, 330,  0)
) AS v (ruta, orden, terminal, km, minutos, parada)
JOIN ruta     r ON r.clave = v.ruta
JOIN terminal t ON t.clave = v.terminal
ORDER BY r.id_ruta, v.orden;

-- Andenes: MID-1 tiene cupo 1 a propósito para la demo de T4
INSERT INTO anden (id_terminal, numero, tipo_operacion, cupo_maximo)
SELECT t.id_terminal, v.numero, v.tipo, v.cupo
FROM (VALUES
    ('MID', 1, 'ABORDAJE', 1),
    ('MID', 2, 'ABORDAJE', 2),
    ('MID', 3, 'DESCENSO', 2),
    ('MID', 4, 'PASO',     1),
    ('VLD', 1, 'PASO',     2),
    ('CUN', 1, 'ABORDAJE', 2),
    ('CUN', 2, 'DESCENSO', 2),
    ('CUN', 3, 'PASO',     1),
    ('PDC', 1, 'ABORDAJE', 1),
    ('PDC', 2, 'DESCENSO', 1),
    ('TUL', 1, 'PASO',     1),
    ('CHE', 1, 'DESCENSO', 2),
    ('CHE', 2, 'ABORDAJE', 1),
    ('CAM', 1, 'DESCENSO', 1),
    ('CAM', 2, 'ABORDAJE', 1)
) AS v (terminal, numero, tipo, cupo)
JOIN terminal t ON t.clave = v.terminal
ORDER BY t.id_terminal, v.numero;


-- =====================================================================
-- 2. CATÁLOGOS DE SOPORTE
-- =====================================================================

INSERT INTO tipo_servicio (nombre) VALUES
    ('ECONOMICO'), ('PRIMERA_CLASE'), ('EJECUTIVO');

-- Precio base de cada tramo consecutivo en servicio ECONOMICO;
-- PRIMERA_CLASE = ×1.3 y EJECUTIVO = ×1.6
INSERT INTO tarifa_tramo (id_ruta, orden_origen, id_tipo_servicio, precio)
SELECT r.id_ruta, v.orden_origen, ts.id_tipo_servicio, ROUND(v.precio * f.factor, 2)
FROM (VALUES
    ('MID-PDC', 1, 180.00),   -- Mérida → Valladolid
    ('MID-PDC', 2, 220.00),   -- Valladolid → Cancún
    ('MID-PDC', 3,  70.00),   -- Cancún → Playa del Carmen
    ('PDC-MID', 1,  70.00),   -- Playa del Carmen → Cancún
    ('PDC-MID', 2, 220.00),   -- Cancún → Valladolid
    ('PDC-MID', 3, 180.00),   -- Valladolid → Mérida
    ('MID-CAM', 1, 250.00),   -- Mérida → Campeche
    ('CUN-CHE', 1,  80.00),   -- Cancún → Playa del Carmen
    ('CUN-CHE', 2,  90.00),   -- Playa del Carmen → Tulum
    ('CUN-CHE', 3, 300.00)    -- Tulum → Chetumal
) AS v (ruta, orden_origen, precio)
JOIN ruta r ON r.clave = v.ruta
CROSS JOIN (VALUES ('ECONOMICO', 1.0), ('PRIMERA_CLASE', 1.3), ('EJECUTIVO', 1.6)) AS f (servicio, factor)
JOIN tipo_servicio ts ON ts.nombre = f.servicio
ORDER BY r.id_ruta, v.orden_origen, ts.id_tipo_servicio;

INSERT INTO tipo_descuento (clave, descripcion, porcentaje) VALUES
    ('NINGUNO',    'Tarifa completa',                               0),
    ('ESTUDIANTE', 'Estudiante con credencial vigente',            50),
    ('INAPAM',     'Adulto mayor con credencial INAPAM',           50),
    ('MENOR',      'Menor de 12 años',                             50),
    ('REDONDO',    'Viaje redondo (aplica a la ida y al regreso)', 10);

INSERT INTO tipo_licencia (clave, descripcion) VALUES
    ('A',  'Federal tipo A: pasaje y turismo en autobús convencional'),
    ('AD', 'Federal tipo A con certificación para autobús de doble piso'),
    ('B',  'Federal tipo B: carga general');

-- Conductores. Fechas de vencimiento relativas a hoy:
--   Roberto Chi → licencia vencida
--   Sofía Tun   → vence en 2 días (vigente hoy, vencida para corridas posteriores)
--   Fernando Uc → licencia de carga (incompatible con cualquier autobús)
--   Jorge Dzib  → dado de baja
INSERT INTO conductor (nombre, apellidos, num_licencia, id_tipo_licencia, fecha_vencimiento_licencia, activo)
SELECT v.nombre, v.apellidos, v.num_licencia, tl.id_tipo_licencia, CURRENT_DATE + v.dias_vigencia, v.activo
FROM (VALUES
    ('Juan',     'Pérez Canul',   'LFA-100001', 'A',   730, TRUE),
    ('María',    'López Balam',   'LFA-100002', 'A',   365, TRUE),
    ('Carlos',   'Canché Poot',   'LFA-100003', 'A',  1095, TRUE),
    ('Ana',      'Pech Couoh',    'LFA-100004', 'A',   400, TRUE),
    ('Roberto',  'Chi Ek',        'LFA-100005', 'A',   -15, TRUE),
    ('Sofía',    'Tun Cauich',    'LFA-100006', 'A',     2, TRUE),
    ('Jorge',    'Dzib Herrera',  'LFA-100007', 'A',   500, FALSE),
    ('Fernando', 'Uc Tzab',       'LFB-300001', 'B',   730, TRUE),
    ('Luis',     'May Chan',      'LFD-200001', 'AD',  730, TRUE)
) AS v (nombre, apellidos, num_licencia, licencia, dias_vigencia, activo)
JOIN tipo_licencia tl ON tl.clave = v.licencia
ORDER BY v.num_licencia;

INSERT INTO distribucion_asientos (nombre, total_asientos) VALUES
    ('Convencional 40', 40),   -- filas 2+2
    ('Ejecutiva 28',    28),   -- filas 2+1
    ('Doble piso 60',   60);   -- filas 2+2

-- Asientos de cada distribución: el primero y el último de cada fila van en ventana
INSERT INTO asiento (id_distribucion, numero, ubicacion)
SELECT d.id_distribucion, n,
       CASE WHEN (n - 1) % v.por_fila IN (0, v.por_fila - 1) THEN 'VENTANA' ELSE 'PASILLO' END
FROM (VALUES ('Convencional 40', 4), ('Ejecutiva 28', 3), ('Doble piso 60', 4)) AS v (distribucion, por_fila)
JOIN distribucion_asientos d ON d.nombre = v.distribucion
CROSS JOIN LATERAL generate_series(1, d.total_asientos) AS n
ORDER BY d.id_distribucion, n;

-- Flotilla: 103 en mantenimiento y 202 fuera de servicio para la demo de T7
INSERT INTO autobus (num_economico, placas, marca, modelo, anio, id_distribucion, id_tipo_licencia_requerida, estado_mantenimiento)
SELECT v.eco, v.placas, v.marca, v.modelo, v.anio, d.id_distribucion, tl.id_tipo_licencia, v.estado
FROM (VALUES
    ('101', '101-RM-1A', 'Volvo',         '9800',        2022, 'Convencional 40', 'A',  'OPERATIVO'),
    ('102', '102-RM-1A', 'Volvo',         '9800',        2022, 'Convencional 40', 'A',  'OPERATIVO'),
    ('103', '103-RM-1A', 'Irizar',        'i6',          2019, 'Convencional 40', 'A',  'EN_MANTENIMIENTO'),
    ('104', '104-RM-1A', 'Irizar',        'i8',          2023, 'Ejecutiva 28',    'A',  'OPERATIVO'),
    ('105', '105-RM-1A', 'Irizar',        'i8',          2023, 'Ejecutiva 28',    'A',  'OPERATIVO'),
    ('201', '201-RM-1A', 'Mercedes-Benz', 'Doble piso',  2021, 'Doble piso 60',   'AD', 'OPERATIVO'),
    ('202', '202-RM-1A', 'Volvo',         '9700',        2016, 'Convencional 40', 'A',  'FUERA_DE_SERVICIO')
) AS v (eco, placas, marca, modelo, anio, distribucion, licencia, estado)
JOIN distribucion_asientos d ON d.nombre = v.distribucion
JOIN tipo_licencia tl        ON tl.clave = v.licencia
ORDER BY v.eco;

-- Pasajeros (no hay endpoint para crearlos). Las fechas de nacimiento
-- justifican los descuentos MENOR, ESTUDIANTE e INAPAM.
INSERT INTO pasajero (nombre, apellidos, fecha_nacimiento, telefono, correo) VALUES
    ('Laura',     'Martínez Euán',  '1990-04-12', '9995550101', 'laura.martinez@example.com'),
    ('Diego',     'Ramírez Ku',     '1985-09-30', '9995550102', 'diego.ramirez@example.com'),
    ('Valeria',   'Sosa Chablé',    '2005-02-18', '9995550103', 'valeria.sosa@example.com'),
    ('Ernesto',   'Novelo Pat',     '1952-11-05', '9995550104', 'ernesto.novelo@example.com'),
    ('Mateo',     'Novelo Cen',     '2016-07-21', '9995550105', 'mateo.novelo@example.com'),
    ('Fernanda',  'Gómez Puc',      '1993-01-27', '9985550106', 'fernanda.gomez@example.com'),
    ('Ricardo',   'Herrera Mis',    '1979-06-14', '9985550107', 'ricardo.herrera@example.com'),
    ('Paola',     'Cervera Yam',    '1998-10-09', '9985550108', 'paola.cervera@example.com'),
    ('Andrés',    'Escalante Noh',  '1988-03-03', '9815550109', 'andres.escalante@example.com'),
    ('Gabriela',  'Rosado Kantún',  '2001-12-22', '9835550110', 'gabriela.rosado@example.com');


-- =====================================================================
-- 3. OPERACIÓN DE DEMOSTRACIÓN
--    Las corridas se identifican con una etiqueta (C1…C6) en una tabla
--    temporal para referirlas sin depender de los id generados.
-- =====================================================================

CREATE TEMP TABLE tmp_corrida_demo (
    etiqueta    VARCHAR(5) PRIMARY KEY,
    id_corrida  INT NOT NULL
);

-- 3.1 Corridas: la llegada programada se calcula con los minutos de la última escala
WITH v (etiqueta, ruta, servicio, distribucion, salida) AS (
    VALUES
    ('C1', 'MID-PDC', 'PRIMERA_CLASE', 'Convencional 40', (CURRENT_DATE + 1) + TIME '07:00'),
    ('C2', 'MID-PDC', 'EJECUTIVO',     'Ejecutiva 28',    (CURRENT_DATE + 1) + TIME '07:10'),
    ('C3', 'MID-CAM', 'ECONOMICO',     'Convencional 40', (CURRENT_DATE + 1) + TIME '14:00'),
    ('C4', 'PDC-MID', 'PRIMERA_CLASE', 'Convencional 40', (CURRENT_DATE + 3) + TIME '15:00'),
    ('C5', 'CUN-CHE', 'ECONOMICO',     'Doble piso 60',   (CURRENT_DATE + 3) + TIME '08:00'),
    ('C6', 'MID-CAM', 'ECONOMICO',     'Convencional 40', (CURRENT_DATE + 1) + TIME '10:00')
),
ins AS (
    INSERT INTO corrida (id_ruta, id_tipo_servicio, id_distribucion, fecha_hora_salida_prog, fecha_hora_llegada_prog)
    SELECT r.id_ruta, ts.id_tipo_servicio, d.id_distribucion, v.salida,
           v.salida + make_interval(mins => (SELECT MAX(min_desde_origen) FROM ruta_escala re WHERE re.id_ruta = r.id_ruta))
    FROM v
    JOIN ruta r                  ON r.clave   = v.ruta
    JOIN tipo_servicio ts        ON ts.nombre = v.servicio
    JOIN distribucion_asientos d ON d.nombre  = v.distribucion
    ORDER BY v.etiqueta
    RETURNING id_corrida, id_ruta, fecha_hora_salida_prog
)
INSERT INTO tmp_corrida_demo (etiqueta, id_corrida)
SELECT v.etiqueta, ins.id_corrida
FROM ins
JOIN ruta r ON r.id_ruta = ins.id_ruta
JOIN v      ON v.ruta = r.clave AND v.salida = ins.fecha_hora_salida_prog;

-- 3.2 Itinerario programado de cada corrida a partir de ruta_escala (lo mismo que hará E1)
INSERT INTO corrida_escala (id_corrida, id_ruta, orden, llegada_prog, salida_prog)
SELECT c.id_corrida, re.id_ruta, re.orden,
       CASE WHEN re.orden = 1 THEN NULL
            ELSE c.fecha_hora_salida_prog + make_interval(mins => re.min_desde_origen) END,
       CASE WHEN re.orden = ult.orden THEN NULL
            ELSE c.fecha_hora_salida_prog + make_interval(mins => re.min_desde_origen + re.min_parada) END
FROM corrida c
JOIN ruta_escala re ON re.id_ruta = c.id_ruta
JOIN LATERAL (SELECT MAX(orden) AS orden FROM ruta_escala WHERE id_ruta = c.id_ruta) ult ON TRUE
ORDER BY c.id_corrida, re.orden;

-- 3.3 Unidades (antes que los conductores: T3 las exige). C6 queda sin unidad.
INSERT INTO asignacion_unidad (id_corrida, id_autobus, id_distribucion, motivo)
SELECT tc.id_corrida, a.id_autobus, a.id_distribucion, 'Asignación inicial'
FROM (VALUES ('C1', '101'), ('C2', '104'), ('C3', '102'), ('C4', '102'), ('C5', '201'))
     AS v (etiqueta, eco)
JOIN tmp_corrida_demo tc ON tc.etiqueta = v.etiqueta
JOIN autobus a           ON a.num_economico = v.eco
ORDER BY tc.id_corrida;

-- 3.4 Conductores. C4, C5 y C6 quedan sin conductor para la demo de E3.
INSERT INTO asignacion_conductor (id_corrida, id_conductor, rol, motivo)
SELECT tc.id_corrida, co.id_conductor, v.rol, 'Asignación inicial'
FROM (VALUES
    ('C1', 'LFA-100001', 'TITULAR'),   -- Juan
    ('C1', 'LFA-100002', 'RELEVO'),    -- María
    ('C2', 'LFA-100003', 'TITULAR'),   -- Carlos
    ('C3', 'LFA-100004', 'TITULAR')    -- Ana
) AS v (etiqueta, licencia, rol)
JOIN tmp_corrida_demo tc ON tc.etiqueta = v.etiqueta
JOIN conductor co        ON co.num_licencia = v.licencia
ORDER BY tc.id_corrida, v.rol DESC;   -- TITULAR antes que RELEVO

-- 3.5 Andenes: SALIDA ocupa los 20 min previos a la salida; LLEGADA los 20 min posteriores
INSERT INTO asignacion_anden (id_corrida, orden_escala, id_anden, tipo_movimiento, hora_inicio_prog, hora_fin_prog)
SELECT ce.id_corrida, ce.orden, an.id_anden, v.movimiento,
       CASE v.movimiento WHEN 'SALIDA' THEN ce.salida_prog - INTERVAL '20 minutes' ELSE ce.llegada_prog END,
       CASE v.movimiento WHEN 'SALIDA' THEN ce.salida_prog ELSE ce.llegada_prog + INTERVAL '20 minutes' END
FROM (VALUES
    ('C1', 1, 'MID', 1, 'SALIDA'),
    ('C1', 4, 'PDC', 2, 'LLEGADA'),
    ('C3', 1, 'MID', 2, 'SALIDA')
) AS v (etiqueta, orden, terminal, num_anden, movimiento)
JOIN tmp_corrida_demo tc ON tc.etiqueta = v.etiqueta
JOIN corrida_escala ce   ON ce.id_corrida = tc.id_corrida AND ce.orden = v.orden
JOIN terminal t          ON t.clave = v.terminal
JOIN anden an            ON an.id_terminal = t.id_terminal AND an.numero = v.num_anden
ORDER BY ce.id_corrida, ce.orden;

-- 3.6 Boletos: precio = suma de los tramos recorridos; descuento = % del tipo
--     En C1 el asiento 1 se vendió 1→2 y 2→4 (comparten asiento sin traslaparse).
INSERT INTO boleto (folio, id_corrida, id_distribucion, id_asiento, id_pasajero,
                    orden_escala_origen, orden_escala_destino, id_tipo_descuento,
                    precio_base, monto_descuento, estado)
SELECT v.folio, c.id_corrida, c.id_distribucion, a.id_asiento, p.id_pasajero,
       v.origen, v.destino, td.id_tipo_descuento,
       pr.precio, ROUND(pr.precio * td.porcentaje / 100, 2), v.estado
FROM (VALUES
    ('RM-DEMO-0001', 'C1',  1, 'laura.martinez@example.com',   1, 2, 'NINGUNO',    'CONFIRMADO'),
    ('RM-DEMO-0002', 'C1',  1, 'diego.ramirez@example.com',    2, 4, 'NINGUNO',    'CONFIRMADO'),
    ('RM-DEMO-0003', 'C1',  2, 'valeria.sosa@example.com',     1, 4, 'ESTUDIANTE', 'CONFIRMADO'),
    ('RM-DEMO-0004', 'C1',  3, 'ernesto.novelo@example.com',   1, 4, 'INAPAM',     'CONFIRMADO'),
    ('RM-DEMO-0005', 'C1',  4, 'mateo.novelo@example.com',     1, 4, 'MENOR',      'CONFIRMADO'),
    ('RM-DEMO-0006', 'C1', 10, 'fernanda.gomez@example.com',   1, 4, 'REDONDO',    'CONFIRMADO'),
    ('RM-DEMO-0007', 'C4', 10, 'fernanda.gomez@example.com',   1, 4, 'REDONDO',    'CONFIRMADO'),
    ('RM-DEMO-0008', 'C2',  1, 'ricardo.herrera@example.com',  1, 3, 'NINGUNO',    'EMITIDO'),
    ('RM-DEMO-0009', 'C2',  2, 'paola.cervera@example.com',    1, 3, 'NINGUNO',    'EMITIDO'),
    ('RM-DEMO-0010', 'C3',  7, 'andres.escalante@example.com', 1, 2, 'NINGUNO',    'CONFIRMADO'),
    ('RM-DEMO-0011', 'C3', 12, 'gabriela.rosado@example.com',  1, 2, 'NINGUNO',    'CONFIRMADO'),
    ('RM-DEMO-0012', 'C5',  5, 'diego.ramirez@example.com',    2, 4, 'NINGUNO',    'CONFIRMADO')
) AS v (folio, etiqueta, num_asiento, correo, origen, destino, descuento, estado)
JOIN tmp_corrida_demo tc ON tc.etiqueta = v.etiqueta
JOIN corrida c           ON c.id_corrida = tc.id_corrida
JOIN asiento a           ON a.id_distribucion = c.id_distribucion AND a.numero = v.num_asiento
JOIN pasajero p          ON p.correo = v.correo
JOIN tipo_descuento td   ON td.clave = v.descuento
CROSS JOIN LATERAL (
    SELECT SUM(tt.precio) AS precio
    FROM tarifa_tramo tt
    WHERE tt.id_ruta = c.id_ruta
      AND tt.id_tipo_servicio = c.id_tipo_servicio
      AND tt.orden_origen >= v.origen
      AND tt.orden_origen <  v.destino
) pr
ORDER BY v.folio;

-- Viaje redondo: la ida (C1) apunta al boleto de regreso (C4)
UPDATE boleto
   SET id_boleto_regreso = (SELECT id_boleto FROM boleto WHERE folio = 'RM-DEMO-0007')
 WHERE folio = 'RM-DEMO-0006';

-- 3.7 Pagos de los boletos CONFIRMADO (los EMITIDO de C2 siguen pendientes de pago)
INSERT INTO pago (id_boleto, tipo, metodo, monto, referencia)
SELECT b.id_boleto, 'PAGO',
       (ARRAY['EFECTIVO', 'TARJETA', 'TRANSFERENCIA'])[1 + b.id_boleto % 3],
       b.total, 'PAGO-' || b.folio
FROM boleto b
WHERE b.estado = 'CONFIRMADO'
ORDER BY b.id_boleto;

-- 3.8 Movimientos posteriores a la venta (quedan en historial_boleto vía T6)
--     Cambio de asiento: Andrés pasa del 7 (pasillo) al 8 (ventana)
UPDATE boleto b
   SET id_asiento = a.id_asiento,
       observacion_cambio = 'El pasajero pidió asiento de ventana'
  FROM asiento a
 WHERE b.folio = 'RM-DEMO-0010'
   AND a.id_distribucion = b.id_distribucion
   AND a.numero = 8;

--     Cancelación por el pasajero con reembolso parcial del 80 %
UPDATE boleto
   SET estado = 'CANCELADO',
       fecha_cancelacion = CURRENT_TIMESTAMP,
       observacion_cambio = 'Cancelado por el pasajero; reembolso del 80 %'
 WHERE folio = 'RM-DEMO-0011';

INSERT INTO pago (id_boleto, tipo, metodo, monto, referencia)
SELECT b.id_boleto, 'REEMBOLSO', p.metodo, ROUND(b.total * 0.80, 2), 'REEMB-' || b.folio
FROM boleto b
JOIN pago p ON p.id_boleto = b.id_boleto AND p.tipo = 'PAGO'
WHERE b.folio = 'RM-DEMO-0011';

-- 3.9 Equipaje documentado (queda en historial_equipaje vía T5)
INSERT INTO equipaje (id_boleto, id_corrida, codigo_talon, descripcion, peso_kg, observacion_estado)
SELECT b.id_boleto, b.id_corrida, v.talon, v.descripcion, v.peso, 'Documentado en mostrador'
FROM (VALUES
    ('TL-DEMO-0001', 'RM-DEMO-0003', 'Maleta rígida gris',          18.5),
    ('TL-DEMO-0002', 'RM-DEMO-0003', 'Mochila de viaje azul',        7.2),
    ('TL-DEMO-0003', 'RM-DEMO-0004', 'Caja de cartón con regalos',   9.8),
    ('TL-DEMO-0004', 'RM-DEMO-0006', 'Maleta mediana negra',        22.0),
    ('TL-DEMO-0005', 'RM-DEMO-0012', 'Maleta grande roja',          25.0)
) AS v (talon, folio, descripcion, peso)
JOIN boleto b ON b.folio = v.folio
ORDER BY v.talon;

DROP TABLE tmp_corrida_demo;


-- =====================================================================
--  ESCENARIOS DE DEMO (con la BD recién creada)
--
--  Corridas (D = fecha de creación de la BD):
--    C1  MID-PDC  PRIMERA_CLASE  D+1 07:00–13:10  bus 101, Juan (titular) + María (relevo)
--    C2  MID-PDC  EJECUTIVO      D+1 07:10–13:20  bus 104, Carlos
--    C3  MID-CAM  ECONOMICO      D+1 14:00–16:30  bus 102, Ana
--    C4  PDC-MID  PRIMERA_CLASE  D+3 15:00–21:10  bus 102, sin conductor
--    C5  CUN-CHE  ECONOMICO      D+3 08:00–13:30  bus 201 (doble piso), sin conductor
--    C6  MID-CAM  ECONOMICO      D+1 10:00–12:30  sin unidad ni conductor
--
--  T7 asignar unidad a C6:   bus 103 → en mantenimiento ✗ · bus 101 → traslape con C1 ✗ · bus 102 ✓
--  T3 asignar conductor:     C6 → sin autobús ✗ · Juan a C2 → traslape ✗ · Juan a C3 → descanso < 8 h ✗
--                            Roberto → licencia vencida ✗ · Sofía a C4 → vence antes del viaje ✗
--                            Fernando → licencia B incompatible ✗ · Jorge → dado de baja ✗
--                            Juan a C5 → requiere AD ✗ · Luis a C5 ✓ · Juan a C4 ✓
--  T4 asignar andén a C2:    MID-1 (cupo 1, ocupado por C1) ✗ · MID-3 (DESCENSO) para SALIDA ✗
--                            andén de CUN para la escala 1 ✗ · MID-2 ✓
--  T2 vender en C1:          asiento 1 de 1→3 ✗ (ocupado 1→2 y 2→4) · asiento 5 de 1→3 ✓
--  T5 equipaje TL-DEMO-0001: ENTREGADO sin validar talón ✗ · EN_TRANSITO → DESCARGADO → ENTREGADO con talón ✓
--  T1 cancelar C1:           6 boletos CANCELADO · Juan, María y bus 101 liberados · 2 andenes CANCELADA
--                            · 4 piezas → DEVOLUCION_PENDIENTE (después Juan ya se puede asignar a C2)
--  T6 historial_boleto:      12 emisiones · cambio de asiento (RM-DEMO-0010) · cancelación (RM-DEMO-0011)
-- =====================================================================
