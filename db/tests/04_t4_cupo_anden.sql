-- =====================================================================
--  T4 · trg_before_asignar_anden
--  No se rebasa el cupo del andén en la misma ventana horaria; el andén
--  debe estar en la terminal de la escala y su tipo debe corresponder al
--  movimiento (SALIDA → ABORDAJE/PASO, LLEGADA → DESCENSO/PASO).
--
--  Andenes del seed: MID-1 ABORDAJE cupo 1 · MID-2 ABORDAJE cupo 2 ·
--  MID-3 DESCENSO · VLD-1 PASO · CUN-1 ABORDAJE · PDC-1 ABORDAJE · PDC-2 DESCENSO
--  Una SALIDA ocupa los 20 min previos a la hora de salida.
--  Crea sus propios datos 30 días adelante y termina con ROLLBACK.
-- =====================================================================
BEGIN;

DO $$
DECLARE
    d    DATE := CURRENT_DATE + 30;
    c1   INT;  c2  INT;  c3  INT;  c4  INT;  c5  INT;
    a22  INT;
BEGIN
    c1 := pg_temp.crear_corrida('MID-PDC', 'PRIMERA_CLASE', 'Convencional 40', d + TIME '07:00');  -- andén 06:40–07:00
    c2 := pg_temp.crear_corrida('MID-PDC', 'PRIMERA_CLASE', 'Convencional 40', d + TIME '07:10');  -- andén 06:50–07:10
    c3 := pg_temp.crear_corrida('MID-PDC', 'PRIMERA_CLASE', 'Convencional 40', d + TIME '07:20');  -- andén 07:00–07:20
    c4 := pg_temp.crear_corrida('MID-PDC', 'PRIMERA_CLASE', 'Convencional 40', d + TIME '09:00');  -- andén 08:40–09:00
    c5 := pg_temp.crear_corrida('MID-PDC', 'PRIMERA_CLASE', 'Convencional 40', d + TIME '07:05');  -- andén 06:45–07:05

    -- Cupo 1
    PERFORM pg_temp.debe_pasar('C1 sale del andén MID-1 (cupo 1)',
        format('SELECT pg_temp.asignar_anden(%s, 1, %L, 1, %L)', c1, 'MID', 'SALIDA'));
    PERFORM pg_temp.debe_bloquear('C2 en MID-1: su ventana cruza con la de C1',
        format('SELECT pg_temp.asignar_anden(%s, 1, %L, 1, %L)', c2, 'MID', 'SALIDA'), 'trg_before_asignar_anden');
    PERFORM pg_temp.debe_pasar('C4 en MID-1 a las 08:40 (otra ventana)',
        format('SELECT pg_temp.asignar_anden(%s, 1, %L, 1, %L)', c4, 'MID', 'SALIDA'));

    -- Cupo 2
    a22 := pg_temp.debe_pasar('C2 sale del andén MID-2 (1 de 2)',
        format('SELECT pg_temp.asignar_anden(%s, 1, %L, 2, %L)', c2, 'MID', 'SALIDA'));
    PERFORM pg_temp.debe_pasar('C3 sale del andén MID-2 (2 de 2)',
        format('SELECT pg_temp.asignar_anden(%s, 1, %L, 2, %L)', c3, 'MID', 'SALIDA'));
    PERFORM pg_temp.debe_bloquear('C5 en MID-2: cruza con C2 y C3',
        format('SELECT pg_temp.asignar_anden(%s, 1, %L, 2, %L)', c5, 'MID', 'SALIDA'), 'trg_before_asignar_anden');
    PERFORM pg_temp.debe_pasar('Liberar el lugar de C2 en MID-2',
        format('UPDATE asignacion_anden SET estado_ocupacion = %L WHERE id_asignacion_anden = %s RETURNING id_asignacion_anden',
               'LIBERADA', a22));
    PERFORM pg_temp.debe_pasar('C5 en MID-2 ahora que hay lugar',
        format('SELECT pg_temp.asignar_anden(%s, 1, %L, 2, %L)', c5, 'MID', 'SALIDA'));
    PERFORM pg_temp.debe_bloquear('Reactivar la asignación liberada de C2 con el andén lleno',
        format('UPDATE asignacion_anden SET estado_ocupacion = %L WHERE id_asignacion_anden = %s', 'PROGRAMADA', a22),
        'trg_before_asignar_anden');

    -- Tipo de andén y terminal
    PERFORM pg_temp.debe_bloquear('SALIDA en MID-3, andén de DESCENSO',
        format('SELECT pg_temp.asignar_anden(%s, 1, %L, 3, %L)', c4, 'MID', 'SALIDA'), 'trg_before_asignar_anden');
    PERFORM pg_temp.debe_bloquear('LLEGADA a Playa del Carmen en PDC-1, andén de ABORDAJE',
        format('SELECT pg_temp.asignar_anden(%s, 4, %L, 1, %L)', c1, 'PDC', 'LLEGADA'), 'trg_before_asignar_anden');
    PERFORM pg_temp.debe_pasar('LLEGADA a Playa del Carmen en PDC-2 (DESCENSO)',
        format('SELECT pg_temp.asignar_anden(%s, 4, %L, 2, %L)', c1, 'PDC', 'LLEGADA'));
    PERFORM pg_temp.debe_pasar('LLEGADA a Valladolid en VLD-1 (PASO)',
        format('SELECT pg_temp.asignar_anden(%s, 2, %L, 1, %L)', c1, 'VLD', 'LLEGADA'));
    PERFORM pg_temp.debe_bloquear('Salida de Mérida en un andén de Cancún',
        format('SELECT pg_temp.asignar_anden(%s, 1, %L, 1, %L)', c4, 'CUN', 'SALIDA'), 'trg_before_asignar_anden');
END $$;

SELECT n, caso, esperado, resultado, detalle FROM tmp_resultado ORDER BY n;
SELECT pg_temp.resumen('T4 · trg_before_asignar_anden') AS resumen;

ROLLBACK;
