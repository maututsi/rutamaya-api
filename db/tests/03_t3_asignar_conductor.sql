-- =====================================================================
--  T3 · trg_before_asignar_conductor
--  Licencia vigente a la fecha del viaje y compatible con el autobús,
--  conductor activo, corrida con unidad, sin traslapes y con 8 h de
--  descanso antes y después de cada corrida.
--
--  Conductores del seed: Juan, María, Carlos, Ana (A vigente) · Roberto
--  (vencida) · Sofía (vence en 2 días) · Jorge (baja) · Fernando (B) · Luis (AD)
--  Crea sus propios datos 30 días adelante y termina con ROLLBACK.
-- =====================================================================
BEGIN;

DO $$
DECLARE
    d   DATE := CURRENT_DATE + 30;
    c1  INT;  c2  INT;  c3  INT;  c4  INT;  c5  INT;  c6  INT;  c7  INT;
BEGIN
    c1 := pg_temp.crear_corrida('MID-PDC', 'PRIMERA_CLASE', 'Convencional 40', d       + TIME '07:00');  -- 07:00–13:10
    c2 := pg_temp.crear_corrida('MID-PDC', 'EJECUTIVO',     'Ejecutiva 28',    d       + TIME '07:10');  -- traslapa con C1
    c3 := pg_temp.crear_corrida('MID-CAM', 'ECONOMICO',     'Convencional 40', d       + TIME '14:00');  -- 50 min después de C1
    c4 := pg_temp.crear_corrida('MID-CAM', 'ECONOMICO',     'Convencional 40', (d + 1) + TIME '07:00');  -- 17 h 50 min después
    c5 := pg_temp.crear_corrida('CUN-CHE', 'ECONOMICO',     'Doble piso 60',   (d + 1) + TIME '08:00');
    c6 := pg_temp.crear_corrida('MID-CAM', 'ECONOMICO',     'Convencional 40', (d + 2) + TIME '07:00');  -- sin autobús
    c7 := pg_temp.crear_corrida('MID-CAM', 'ECONOMICO',     'Convencional 40', (d + 3) + TIME '07:00');  -- se cancela
    PERFORM pg_temp.asignar_unidad(c1, '101');
    PERFORM pg_temp.asignar_unidad(c2, '104');
    PERFORM pg_temp.asignar_unidad(c3, '102');
    PERFORM pg_temp.asignar_unidad(c4, '102');
    PERFORM pg_temp.asignar_unidad(c5, '201');   -- doble piso: requiere licencia AD
    PERFORM pg_temp.asignar_unidad(c7, '101');
    UPDATE corrida SET estado = 'CANCELADA' WHERE id_corrida = c7;

    PERFORM pg_temp.debe_pasar('Juan, titular de C1',
        format('SELECT pg_temp.asignar_conductor(%s, %L)', c1, 'LFA-100001'));

    -- Licencia y estado del conductor
    PERFORM pg_temp.debe_bloquear('Roberto: licencia vencida',
        format('SELECT pg_temp.asignar_conductor(%s, %L)', c4, 'LFA-100005'), 'trg_before_asignar_conductor');
    PERFORM pg_temp.debe_bloquear('Sofía: licencia vigente hoy pero vencida en la fecha del viaje',
        format('SELECT pg_temp.asignar_conductor(%s, %L)', c4, 'LFA-100006'), 'trg_before_asignar_conductor');
    PERFORM pg_temp.debe_bloquear('Jorge: conductor dado de baja',
        format('SELECT pg_temp.asignar_conductor(%s, %L)', c4, 'LFA-100007'), 'trg_before_asignar_conductor');
    PERFORM pg_temp.debe_bloquear('Fernando: licencia B en autobús que pide A',
        format('SELECT pg_temp.asignar_conductor(%s, %L)', c4, 'LFB-300001'), 'trg_before_asignar_conductor');
    PERFORM pg_temp.debe_bloquear('Juan en el doble piso (pide AD)',
        format('SELECT pg_temp.asignar_conductor(%s, %L)', c5, 'LFA-100001'), 'trg_before_asignar_conductor');
    PERFORM pg_temp.debe_pasar('Luis (AD), titular del doble piso',
        format('SELECT pg_temp.asignar_conductor(%s, %L)', c5, 'LFD-200001'));

    -- Estado de la corrida
    PERFORM pg_temp.debe_bloquear('Ana en una corrida sin autobús',
        format('SELECT pg_temp.asignar_conductor(%s, %L)', c6, 'LFA-100004'), 'trg_before_asignar_conductor');
    PERFORM pg_temp.debe_bloquear('Carlos en una corrida cancelada',
        format('SELECT pg_temp.asignar_conductor(%s, %L)', c7, 'LFA-100003'), 'trg_before_asignar_conductor');

    -- Traslape y descanso
    PERFORM pg_temp.debe_bloquear('Juan en C2, que traslapa con C1',
        format('SELECT pg_temp.asignar_conductor(%s, %L)', c2, 'LFA-100001'), 'trg_before_asignar_conductor');
    PERFORM pg_temp.debe_bloquear('Juan en C3: 50 min de descanso después de C1',
        format('SELECT pg_temp.asignar_conductor(%s, %L)', c3, 'LFA-100001'), 'trg_before_asignar_conductor');
    PERFORM pg_temp.debe_pasar('María, titular de C3',
        format('SELECT pg_temp.asignar_conductor(%s, %L)', c3, 'LFA-100002'));
    PERFORM pg_temp.debe_bloquear('María de relevo en C1: C3 sale 50 min después (descanso hacia adelante)',
        format('SELECT pg_temp.asignar_conductor(%s, %L, %L)', c1, 'LFA-100002', 'RELEVO'), 'trg_before_asignar_conductor');
    PERFORM pg_temp.debe_pasar('Juan en C4: 17 h 50 min de descanso',
        format('SELECT pg_temp.asignar_conductor(%s, %L)', c4, 'LFA-100001'));
    PERFORM pg_temp.debe_pasar('Carlos de relevo en C1',
        format('SELECT pg_temp.asignar_conductor(%s, %L, %L)', c1, 'LFA-100003', 'RELEVO'));
END $$;

SELECT n, caso, esperado, resultado, detalle FROM tmp_resultado ORDER BY n;
SELECT pg_temp.resumen('T3 · trg_before_asignar_conductor') AS resumen;

ROLLBACK;
