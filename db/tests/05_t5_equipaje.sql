-- =====================================================================
--  T5 · trg_after_update_equipaje
--  Para marcar ENTREGADO se exige talón validado y fecha de entrega.
--  Cada cambio de estado (y la documentación inicial) queda en
--  historial_equipaje; los cambios rechazados no dejan rastro.
--
--  Crea sus propios datos 30 días adelante y termina con ROLLBACK.
-- =====================================================================
BEGIN;

DO $$
DECLARE
    d   DATE := CURRENT_DATE + 30;
    c1  INT;
    b1  INT;  b2  INT;
    e1  INT;  e2  INT;
BEGIN
    c1 := pg_temp.crear_corrida('MID-PDC', 'PRIMERA_CLASE', 'Convencional 40', d + TIME '07:00');
    b1 := pg_temp.vender(c1, 1, 1, 4, 'CONFIRMADO');
    b2 := pg_temp.vender(c1, 2, 1, 4, 'CONFIRMADO');

    -- Documentación inicial
    e1 := pg_temp.debe_pasar('Documentar una maleta',
        format('SELECT pg_temp.documentar(%s)', b1));
    PERFORM pg_temp.verificar('El historial registra el DOCUMENTADO inicial (sin estado anterior)',
        (SELECT COUNT(*) FROM historial_equipaje
          WHERE id_equipaje = e1 AND estado_anterior IS NULL AND estado_nuevo = 'DOCUMENTADO') = 1);

    -- Recorrido normal hasta la entrega
    PERFORM pg_temp.debe_pasar('Pasar a EN_TRANSITO con observación',
        format('UPDATE equipaje SET estado = %L, observacion_estado = %L WHERE id_equipaje = %s RETURNING id_equipaje',
               'EN_TRANSITO', 'Cargada en bodega', e1));
    PERFORM pg_temp.debe_pasar('Pasar a DESCARGADO',
        format('UPDATE equipaje SET estado = %L, observacion_estado = NULL WHERE id_equipaje = %s RETURNING id_equipaje',
               'DESCARGADO', e1));
    PERFORM pg_temp.debe_bloquear('ENTREGADO sin validar el talón ni registrar fecha',
        format('UPDATE equipaje SET estado = %L WHERE id_equipaje = %s', 'ENTREGADO', e1),
        'trg_after_update_equipaje');
    PERFORM pg_temp.debe_bloquear('ENTREGADO con talón validado pero sin fecha de entrega',
        format('UPDATE equipaje SET estado = %L, validado_por_talon = TRUE WHERE id_equipaje = %s', 'ENTREGADO', e1),
        'trg_after_update_equipaje');
    PERFORM pg_temp.debe_pasar('ENTREGADO con talón validado y fecha de entrega',
        format('UPDATE equipaje SET estado = %L, validado_por_talon = TRUE, fecha_entrega = now() WHERE id_equipaje = %s RETURNING id_equipaje',
               'ENTREGADO', e1));

    PERFORM pg_temp.verificar('El historial tiene la secuencia DOCUMENTADO → EN_TRANSITO → DESCARGADO → ENTREGADO',
        (SELECT string_agg(estado_nuevo, ' → ' ORDER BY id_historial) FROM historial_equipaje WHERE id_equipaje = e1)
          = 'DOCUMENTADO → EN_TRANSITO → DESCARGADO → ENTREGADO');
    PERFORM pg_temp.verificar('Cada registro guarda el estado anterior correcto',
        (SELECT string_agg(COALESCE(estado_anterior, '∅'), ' → ' ORDER BY id_historial) FROM historial_equipaje WHERE id_equipaje = e1)
          = '∅ → DOCUMENTADO → EN_TRANSITO → DESCARGADO');
    PERFORM pg_temp.verificar('Los dos intentos rechazados no dejaron registro (4 en total)',
        (SELECT COUNT(*) FROM historial_equipaje WHERE id_equipaje = e1) = 4);
    PERFORM pg_temp.verificar('La observación enviada queda en el historial',
        EXISTS (SELECT 1 FROM historial_equipaje
                 WHERE id_equipaje = e1 AND estado_nuevo = 'EN_TRANSITO' AND observacion = 'Cargada en bodega'));

    -- Cambios que no son de estado
    e2 := pg_temp.debe_pasar('Documentar una segunda maleta',
        format('SELECT pg_temp.documentar(%s)', b2));
    PERFORM pg_temp.debe_pasar('Validar el talón sin cambiar el estado',
        format('UPDATE equipaje SET validado_por_talon = TRUE WHERE id_equipaje = %s RETURNING id_equipaje', e2));
    PERFORM pg_temp.verificar('Sin cambio de estado no se agrega registro al historial',
        (SELECT COUNT(*) FROM historial_equipaje WHERE id_equipaje = e2) = 1);

    -- La regla también aplica al insertar
    PERFORM pg_temp.debe_bloquear('Documentar una pieza directamente como ENTREGADO',
        format('SELECT pg_temp.documentar(%s, %L)', b2, 'ENTREGADO'), 'trg_after_update_equipaje');
END $$;

SELECT n, caso, esperado, resultado, detalle FROM tmp_resultado ORDER BY n;
SELECT pg_temp.resumen('T5 · trg_after_update_equipaje') AS resumen;

ROLLBACK;
