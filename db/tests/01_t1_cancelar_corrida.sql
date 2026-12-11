-- =====================================================================
--  T1 · trg_after_cancelar_corrida
--  Al cancelar una corrida: boletos activos → CANCELADO, conductores y
--  unidad → LIBERADO, andenes → CANCELADA, equipaje DOCUMENTADO →
--  DEVOLUCION_PENDIENTE. Los recursos liberados se pueden volver a usar.
--
--  Crea sus propios datos 30 días adelante y termina con ROLLBACK.
-- =====================================================================
BEGIN;

DO $$
DECLARE
    d   DATE := CURRENT_DATE + 30;
    c1  INT;  c2  INT;
    b1  INT;  b2  INT;  b3  INT;
    e1  INT;  e2  INT;  e3  INT;
    v_cancelacion_previa TIMESTAMP := CURRENT_TIMESTAMP - INTERVAL '1 day';
BEGIN
    -- Preparación: C1 con unidad, titular y relevo, 2 andenes, 3 boletos y 3 piezas
    c1 := pg_temp.crear_corrida('MID-PDC', 'PRIMERA_CLASE', 'Convencional 40', d + TIME '07:00');  -- 07:00–13:10
    c2 := pg_temp.crear_corrida('MID-PDC', 'PRIMERA_CLASE', 'Convencional 40', d + TIME '07:10');  -- traslapa con C1
    PERFORM pg_temp.asignar_unidad(c1, '101');
    PERFORM pg_temp.asignar_conductor(c1, 'LFA-100001', 'TITULAR');   -- Juan
    PERFORM pg_temp.asignar_conductor(c1, 'LFA-100002', 'RELEVO');    -- María
    PERFORM pg_temp.asignar_anden(c1, 1, 'MID', 1, 'SALIDA');
    PERFORM pg_temp.asignar_anden(c1, 4, 'PDC', 2, 'LLEGADA');
    b1 := pg_temp.vender(c1, 1, 1, 4);                     -- EMITIDO
    b2 := pg_temp.vender(c1, 2, 1, 2, 'CONFIRMADO');
    b3 := pg_temp.vender(c1, 3, 1, 4);
    UPDATE boleto SET estado = 'CANCELADO', fecha_cancelacion = v_cancelacion_previa
     WHERE id_boleto = b3;                                 -- ya estaba cancelado antes
    e1 := pg_temp.documentar(b1);
    e2 := pg_temp.documentar(b2);
    e3 := pg_temp.documentar(b1);
    UPDATE equipaje SET estado = 'EN_TRANSITO' WHERE id_equipaje = e3;

    -- Cancelación
    PERFORM pg_temp.debe_pasar('Cancelar la corrida C1',
        format('UPDATE corrida SET estado = %L WHERE id_corrida = %s RETURNING id_corrida', 'CANCELADA', c1));

    -- Efectos en cascada
    PERFORM pg_temp.verificar('No quedan boletos activos en C1',
        NOT EXISTS (SELECT 1 FROM boleto WHERE id_corrida = c1 AND estado IN ('EMITIDO', 'CONFIRMADO')));
    PERFORM pg_temp.verificar('Los 2 boletos activos pasan a CANCELADO con fecha de cancelación',
        (SELECT COUNT(*) FROM boleto
          WHERE id_boleto IN (b1, b2) AND estado = 'CANCELADO' AND fecha_cancelacion IS NOT NULL) = 2);
    PERFORM pg_temp.verificar('El boleto que ya estaba cancelado conserva su fecha original',
        (SELECT fecha_cancelacion FROM boleto WHERE id_boleto = b3) = v_cancelacion_previa);
    PERFORM pg_temp.verificar('Titular y relevo quedan LIBERADO con fecha de liberación',
        (SELECT COUNT(*) FROM asignacion_conductor
          WHERE id_corrida = c1 AND estado_asignacion = 'LIBERADO' AND fecha_liberacion IS NOT NULL) = 2);
    PERFORM pg_temp.verificar('El autobús queda LIBERADO con fecha de liberación',
        (SELECT COUNT(*) FROM asignacion_unidad
          WHERE id_corrida = c1 AND estado_asignacion = 'LIBERADO' AND fecha_liberacion IS NOT NULL) = 1);
    PERFORM pg_temp.verificar('Los 2 andenes quedan CANCELADA',
        (SELECT COUNT(*) FROM asignacion_anden WHERE id_corrida = c1 AND estado_ocupacion = 'CANCELADA') = 2);
    PERFORM pg_temp.verificar('El equipaje DOCUMENTADO pasa a DEVOLUCION_PENDIENTE',
        (SELECT COUNT(*) FROM equipaje WHERE id_equipaje IN (e1, e2) AND estado = 'DEVOLUCION_PENDIENTE') = 2);
    PERFORM pg_temp.verificar('El equipaje EN_TRANSITO no se modifica',
        (SELECT estado FROM equipaje WHERE id_equipaje = e3) = 'EN_TRANSITO');
    PERFORM pg_temp.verificar('historial_boleto registra las 2 cancelaciones automáticas (T6)',
        (SELECT COUNT(*) FROM historial_boleto
          WHERE id_boleto IN (b1, b2) AND tipo_cambio = 'CANCELACION'
            AND observacion LIKE 'Cancelación automática%') = 2);
    PERFORM pg_temp.verificar('historial_equipaje registra las 2 piezas pendientes de devolución (T5)',
        (SELECT COUNT(*) FROM historial_equipaje
          WHERE id_equipaje IN (e1, e2) AND estado_nuevo = 'DEVOLUCION_PENDIENTE') = 2);

    -- Los recursos liberados se pueden usar en C2, que traslapaba con C1
    PERFORM pg_temp.debe_pasar('Asignar el autobús 101 liberado a C2',
        format('SELECT pg_temp.asignar_unidad(%s, %L)', c2, '101'));
    PERFORM pg_temp.debe_pasar('Asignar a Juan, ya liberado, como titular de C2',
        format('SELECT pg_temp.asignar_conductor(%s, %L)', c2, 'LFA-100001'));
    PERFORM pg_temp.debe_pasar('Asignar a C2 el andén MID-1 (cupo 1) que ocupaba C1',
        format('SELECT pg_temp.asignar_anden(%s, 1, %L, 1, %L)', c2, 'MID', 'SALIDA'));

    -- Volver a guardar CANCELADA no repite la cascada
    PERFORM pg_temp.debe_pasar('Guardar de nuevo C1 como CANCELADA',
        format('UPDATE corrida SET estado = %L WHERE id_corrida = %s RETURNING id_corrida', 'CANCELADA', c1));
    PERFORM pg_temp.verificar('La segunda cancelación no duplica el historial',
        (SELECT COUNT(*) FROM historial_boleto WHERE id_boleto IN (b1, b2) AND tipo_cambio = 'CANCELACION') = 2);
END $$;

SELECT n, caso, esperado, resultado, detalle FROM tmp_resultado ORDER BY n;
SELECT pg_temp.resumen('T1 · trg_after_cancelar_corrida') AS resumen;

ROLLBACK;
