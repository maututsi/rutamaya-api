-- =====================================================================
--  T6 · trg_after_auditar_boleto
--  Cada emisión, cambio de asiento, tramo, horario o estado, y cada
--  cancelación del boleto queda en historial_boleto con los valores
--  anteriores y nuevos. Los cambios rechazados por T2 y los cambios en
--  columnas que no se auditan no dejan registro.
--
--  Crea sus propios datos 30 días adelante y termina con ROLLBACK.
-- =====================================================================
BEGIN;

DO $$
DECLARE
    d   DATE := CURRENT_DATE + 30;
    c1  INT;  c2  INT;
    b   INT;  b2  INT;  e  INT;
BEGIN
    c1 := pg_temp.crear_corrida('MID-PDC', 'PRIMERA_CLASE', 'Convencional 40', d + TIME '07:00');
    c2 := pg_temp.crear_corrida('MID-PDC', 'PRIMERA_CLASE', 'Convencional 40', d + TIME '09:00');

    -- Emisión
    b := pg_temp.debe_pasar('Vender asiento 1, tramo 1→2',
        format('SELECT pg_temp.vender(%s, 1, 1, 2)', c1));
    PERFORM pg_temp.verificar('EMISION registrada, sin valores anteriores',
        EXISTS (SELECT 1 FROM historial_boleto
                 WHERE id_boleto = b AND tipo_cambio = 'EMISION'
                   AND id_asiento_ant IS NULL AND estado_ant IS NULL AND estado_nuevo = 'EMITIDO'));

    -- Cambio de asiento con motivo
    PERFORM pg_temp.debe_pasar('Cambiar al asiento 4 con motivo',
        format('UPDATE boleto SET id_asiento = pg_temp.asiento(%s, 4), observacion_cambio = %L WHERE id_boleto = %s RETURNING id_boleto',
               c1, 'El pasajero pidió ventana', b));
    PERFORM pg_temp.verificar('CAMBIO_ASIENTO guarda asiento anterior, nuevo y motivo',
        EXISTS (SELECT 1 FROM historial_boleto
                 WHERE id_boleto = b AND tipo_cambio = 'CAMBIO_ASIENTO'
                   AND id_asiento_ant = pg_temp.asiento(c1, 1) AND id_asiento_nuevo = pg_temp.asiento(c1, 4)
                   AND observacion = 'El pasajero pidió ventana'));

    -- Cambio de tramo sin motivo (el service manda NULL)
    PERFORM pg_temp.debe_pasar('Ampliar el tramo a 1→3 sin motivo',
        format('UPDATE boleto SET orden_escala_destino = 3, observacion_cambio = NULL WHERE id_boleto = %s RETURNING id_boleto', b));
    PERFORM pg_temp.verificar('CAMBIO_TRAMO guarda destino 2 → 3 y la observación por defecto',
        EXISTS (SELECT 1 FROM historial_boleto
                 WHERE id_boleto = b AND tipo_cambio = 'CAMBIO_TRAMO'
                   AND destino_ant = 2 AND destino_nuevo = 3
                   AND observacion = 'Cambio registrado automáticamente por trigger'));

    -- Cambio de estado
    PERFORM pg_temp.debe_pasar('Confirmar el boleto (EMITIDO → CONFIRMADO)',
        format('UPDATE boleto SET estado = %L WHERE id_boleto = %s RETURNING id_boleto', 'CONFIRMADO', b));
    PERFORM pg_temp.verificar('CAMBIO_ESTADO registrado',
        EXISTS (SELECT 1 FROM historial_boleto
                 WHERE id_boleto = b AND tipo_cambio = 'CAMBIO_ESTADO'
                   AND estado_ant = 'EMITIDO' AND estado_nuevo = 'CONFIRMADO'));

    -- Cambio de horario: el equipaje sigue al boleto
    e := pg_temp.documentar(b);
    PERFORM pg_temp.debe_pasar('Cambiar el boleto a la corrida de las 09:00',
        format('UPDATE boleto SET id_corrida = %s WHERE id_boleto = %s RETURNING id_boleto', c2, b));
    PERFORM pg_temp.verificar('CAMBIO_HORARIO guarda la corrida anterior y la nueva',
        EXISTS (SELECT 1 FROM historial_boleto
                 WHERE id_boleto = b AND tipo_cambio = 'CAMBIO_HORARIO'
                   AND id_corrida_ant = c1 AND id_corrida_nuevo = c2));
    PERFORM pg_temp.verificar('El equipaje del boleto se movió a la nueva corrida',
        (SELECT id_corrida FROM equipaje WHERE id_equipaje = e) = c2);

    -- Lo que no se registra
    b2 := pg_temp.vender(c2, 5, 1, 2);
    PERFORM pg_temp.debe_bloquear('Mover otro boleto al asiento 4 ocupado (lo rechaza T2)',
        format('UPDATE boleto SET id_asiento = pg_temp.asiento(%s, 4) WHERE id_boleto = %s', c2, b2),
        'trg_before_boleto_traslape');
    PERFORM pg_temp.verificar('El cambio rechazado no dejó registro (solo la EMISION)',
        (SELECT COUNT(*) FROM historial_boleto WHERE id_boleto = b2) = 1);
    PERFORM pg_temp.debe_pasar('Editar solo la observación del boleto',
        format('UPDATE boleto SET observacion_cambio = %L WHERE id_boleto = %s RETURNING id_boleto', 'Nota interna', b));
    PERFORM pg_temp.verificar('Editar una columna no auditada no agrega registro',
        (SELECT COUNT(*) FROM historial_boleto WHERE id_boleto = b) = 5);

    -- Cancelación
    PERFORM pg_temp.debe_pasar('Cancelar el boleto',
        format('UPDATE boleto SET estado = %L, fecha_cancelacion = now(), observacion_cambio = %L WHERE id_boleto = %s RETURNING id_boleto',
               'CANCELADO', 'Cancelado por el pasajero', b));
    PERFORM pg_temp.verificar('CANCELACION registrada con el motivo',
        EXISTS (SELECT 1 FROM historial_boleto
                 WHERE id_boleto = b AND tipo_cambio = 'CANCELACION'
                   AND estado_ant = 'CONFIRMADO' AND estado_nuevo = 'CANCELADO'
                   AND observacion = 'Cancelado por el pasajero'));
    PERFORM pg_temp.verificar('Historial completo en orden',
        (SELECT string_agg(tipo_cambio, ' → ' ORDER BY id_historial) FROM historial_boleto WHERE id_boleto = b)
          = 'EMISION → CAMBIO_ASIENTO → CAMBIO_TRAMO → CAMBIO_ESTADO → CAMBIO_HORARIO → CANCELACION');
END $$;

SELECT n, caso, esperado, resultado, detalle FROM tmp_resultado ORDER BY n;
SELECT pg_temp.resumen('T6 · trg_after_auditar_boleto') AS resumen;

ROLLBACK;
