-- =====================================================================
--  T2 · trg_before_boleto_traslape
--  Un asiento puede venderse varias veces en la misma corrida siempre que
--  los tramos no se traslapen (1→2 y 2→4 conviven; 1→3 no). Tampoco se
--  venden boletos en corridas canceladas.
--
--  Ruta MID-PDC: 1 Mérida · 2 Valladolid · 3 Cancún · 4 Playa del Carmen
--  Crea sus propios datos 30 días adelante y termina con ROLLBACK.
-- =====================================================================
BEGIN;

DO $$
DECLARE
    d    DATE := CURRENT_DATE + 30;
    c1   INT;  c2  INT;
    b12  INT;  b14 INT;
BEGIN
    c1 := pg_temp.crear_corrida('MID-PDC', 'PRIMERA_CLASE', 'Convencional 40', d + TIME '07:00');
    c2 := pg_temp.crear_corrida('MID-PDC', 'PRIMERA_CLASE', 'Convencional 40', d + TIME '09:00');

    -- Venta por tramos del asiento 1
    b12 := pg_temp.debe_pasar('Asiento 1, tramo 1→2',
        format('SELECT pg_temp.vender(%s, 1, 1, 2)', c1));
    PERFORM pg_temp.debe_pasar('Asiento 1, tramo 2→4 (mismo asiento, sin traslape)',
        format('SELECT pg_temp.vender(%s, 1, 2, 4)', c1));
    PERFORM pg_temp.debe_bloquear('Asiento 1, tramo 1→3 (cruza los dos boletos)',
        format('SELECT pg_temp.vender(%s, 1, 1, 3)', c1), 'trg_before_boleto_traslape');
    PERFORM pg_temp.debe_bloquear('Asiento 1, tramo 3→4 (dentro de 2→4)',
        format('SELECT pg_temp.vender(%s, 1, 3, 4)', c1), 'trg_before_boleto_traslape');
    PERFORM pg_temp.debe_bloquear('Asiento 1, tramo 1→4 (viaje completo)',
        format('SELECT pg_temp.vender(%s, 1, 1, 4)', c1), 'trg_before_boleto_traslape');

    -- Cambio de asiento hacia uno ocupado
    b14 := pg_temp.debe_pasar('Asiento 2, tramo 1→4',
        format('SELECT pg_temp.vender(%s, 2, 1, 4)', c1));
    PERFORM pg_temp.debe_bloquear('Cambiar el boleto del asiento 2 al asiento 1 (ocupado)',
        format('UPDATE boleto SET id_asiento = pg_temp.asiento(%s, 1) WHERE id_boleto = %s', c1, b14),
        'trg_before_boleto_traslape');

    -- Un boleto cancelado libera el tramo
    PERFORM pg_temp.debe_pasar('Cancelar el boleto 1→2 del asiento 1',
        format('UPDATE boleto SET estado = %L, fecha_cancelacion = now() WHERE id_boleto = %s RETURNING id_boleto',
               'CANCELADO', b12));
    PERFORM pg_temp.debe_pasar('Revender el asiento 1, tramo 1→2 (quedó libre)',
        format('SELECT pg_temp.vender(%s, 1, 1, 2)', c1));
    PERFORM pg_temp.debe_bloquear('Reactivar el boleto cancelado sobre el asiento revendido',
        format('UPDATE boleto SET estado = %L WHERE id_boleto = %s', 'EMITIDO', b12),
        'trg_before_boleto_traslape');

    -- Otra corrida y corrida cancelada
    PERFORM pg_temp.debe_pasar('Asiento 1, tramo 1→4 en otra corrida (C2)',
        format('SELECT pg_temp.vender(%s, 1, 1, 4)', c2));
    UPDATE corrida SET estado = 'CANCELADA' WHERE id_corrida = c2;
    PERFORM pg_temp.debe_bloquear('Vender en una corrida cancelada',
        format('SELECT pg_temp.vender(%s, 5, 1, 2)', c2), 'trg_before_boleto_traslape');
END $$;

SELECT n, caso, esperado, resultado, detalle FROM tmp_resultado ORDER BY n;
SELECT pg_temp.resumen('T2 · trg_before_boleto_traslape') AS resumen;

ROLLBACK;
