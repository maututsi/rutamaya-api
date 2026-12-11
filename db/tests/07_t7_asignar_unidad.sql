-- =====================================================================
--  T7 · trg_before_asignar_unidad
--  Solo se asignan autobuses OPERATIVO, sin otra corrida traslapada y
--  compatibles con la licencia de los conductores ya asignados (cubre la
--  reasignación por falla). No se asignan unidades a corridas canceladas.
--
--  Flotilla del seed: 101, 102 (Convencional, A) · 103 en mantenimiento ·
--  202 fuera de servicio · 104, 105 (Ejecutiva) · 201 (doble piso, AD)
--  Crea sus propios datos 30 días adelante y termina con ROLLBACK.
-- =====================================================================
BEGIN;

DO $$
DECLARE
    d    DATE := CURRENT_DATE + 30;
    c1   INT;  c2  INT;  c3  INT;  c4  INT;  c5  INT;
    u4   INT;
BEGIN
    c1 := pg_temp.crear_corrida('MID-PDC', 'PRIMERA_CLASE', 'Convencional 40', d       + TIME '07:00');  -- 07:00–13:10
    c2 := pg_temp.crear_corrida('MID-PDC', 'PRIMERA_CLASE', 'Convencional 40', d       + TIME '09:00');  -- traslapa con C1
    c3 := pg_temp.crear_corrida('MID-CAM', 'ECONOMICO',     'Convencional 40', (d + 1) + TIME '07:00');
    c4 := pg_temp.crear_corrida('MID-CAM', 'ECONOMICO',     'Convencional 40', (d + 2) + TIME '07:00');  -- reasignación
    c5 := pg_temp.crear_corrida('MID-CAM', 'ECONOMICO',     'Convencional 40', (d + 3) + TIME '07:00');  -- se cancela
    UPDATE corrida SET estado = 'CANCELADA' WHERE id_corrida = c5;

    -- Autobús de prueba: misma distribución que los convencionales, pero pide licencia AD
    INSERT INTO autobus (num_economico, placas, id_distribucion, id_tipo_licencia_requerida)
    VALUES ('TEST-AD', 'TEST-AD',
            (SELECT id_distribucion FROM distribucion_asientos WHERE nombre = 'Convencional 40'),
            (SELECT id_tipo_licencia FROM tipo_licencia WHERE clave = 'AD'));

    -- Estado del autobús
    PERFORM pg_temp.debe_pasar('Autobús 101 a C1',
        format('SELECT pg_temp.asignar_unidad(%s, %L)', c1, '101'));
    PERFORM pg_temp.debe_bloquear('Autobús 103, en mantenimiento',
        format('SELECT pg_temp.asignar_unidad(%s, %L)', c2, '103'), 'trg_before_asignar_unidad');
    PERFORM pg_temp.debe_bloquear('Autobús 202, fuera de servicio',
        format('SELECT pg_temp.asignar_unidad(%s, %L)', c2, '202'), 'trg_before_asignar_unidad');

    -- Traslape
    PERFORM pg_temp.debe_bloquear('Autobús 101 a C2, que traslapa con C1',
        format('SELECT pg_temp.asignar_unidad(%s, %L)', c2, '101'), 'trg_before_asignar_unidad');
    PERFORM pg_temp.debe_pasar('Autobús 102 a C2',
        format('SELECT pg_temp.asignar_unidad(%s, %L)', c2, '102'));
    PERFORM pg_temp.debe_pasar('Autobús 101 a C3, al día siguiente',
        format('SELECT pg_temp.asignar_unidad(%s, %L)', c3, '101'));

    -- Reasignación por falla con conductor ya asignado (Juan, licencia A)
    u4 := pg_temp.asignar_unidad(c4, '101');
    PERFORM pg_temp.asignar_conductor(c4, 'LFA-100001');
    PERFORM pg_temp.debe_pasar('Marcar el autobús 101 de C4 como REEMPLAZADA por falla',
        format('UPDATE asignacion_unidad SET estado_asignacion = %L, fecha_liberacion = now(), motivo = %L WHERE id_asignacion_unidad = %s RETURNING id_asignacion_unidad',
               'REEMPLAZADA', 'Falla mecánica', u4));
    PERFORM pg_temp.debe_bloquear('Reemplazo que pide licencia AD con Juan (A) asignado',
        format('SELECT pg_temp.asignar_unidad(%s, %L)', c4, 'TEST-AD'), 'trg_before_asignar_unidad');
    PERFORM pg_temp.debe_pasar('Reemplazo con el autobús 102 (licencia A)',
        format('SELECT pg_temp.asignar_unidad(%s, %L)', c4, '102'));
    PERFORM pg_temp.verificar('C4 conserva el historial: una unidad REEMPLAZADA y una ASIGNADA',
        (SELECT string_agg(estado_asignacion, ', ' ORDER BY id_asignacion_unidad)
           FROM asignacion_unidad WHERE id_corrida = c4) = 'REEMPLAZADA, ASIGNADA');

    -- Estado de la corrida
    PERFORM pg_temp.debe_bloquear('Autobús 102 a una corrida cancelada',
        format('SELECT pg_temp.asignar_unidad(%s, %L)', c5, '102'), 'trg_before_asignar_unidad');
    PERFORM pg_temp.debe_bloquear('Autobús a una corrida que no existe',
        format('SELECT pg_temp.asignar_unidad(%s, %L)', 0, '102'), 'trg_before_asignar_unidad');
END $$;

SELECT n, caso, esperado, resultado, detalle FROM tmp_resultado ORDER BY n;
SELECT pg_temp.resumen('T7 · trg_before_asignar_unidad') AS resumen;

ROLLBACK;
