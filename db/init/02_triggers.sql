-- =====================================================================
--  RutaMaya · 02_triggers.sql — Reglas de negocio e integridad
--
--  Triggers solicitados (PDF "Solicitudes_Triggers"):
--    T1  trg_after_cancelar_corrida     corrida            AFTER UPDATE
--    T2  trg_before_boleto_traslape     boleto             BEFORE INSERT/UPDATE
--    T3  trg_before_asignar_conductor   asignacion_conductor BEFORE INSERT/UPDATE
--    T4  trg_before_asignar_anden       asignacion_anden   BEFORE INSERT/UPDATE
--    T5  trg_after_update_equipaje      equipaje           AFTER INSERT/UPDATE
--  Triggers adicionales (justificados por la problemática):
--    T6  trg_after_auditar_boleto       boleto             AFTER INSERT/UPDATE  (P2: historial)
--    T7  trg_before_asignar_unidad      asignacion_unidad  BEFORE INSERT/UPDATE (P3: flotilla)
--
--  Convención: todo RAISE EXCEPTION lleva USING HINT = '<nombre del trigger>'
--  para que el backend sepa qué trigger bloqueó la operación (SQLSTATE P0001).
--
--  Concurrencia: los triggers que validan "contando filas" (T2, T3, T4, T7)
--  bloquean primero la fila padre con SELECT ... FOR UPDATE. Así dos
--  transacciones simultáneas no pueden pasar la validación al mismo tiempo
--  (p. ej. vender el mismo asiento dos veces en READ COMMITTED).
-- =====================================================================


-- =====================================================================
-- T1. Cancelación de corrida: liberación de recursos y cascada de estados
--     Regla: al pasar la corrida a CANCELADA se cancelan sus boletos activos
--     (sin borrarlos), se liberan conductores, unidad y andenes, y el
--     equipaje documentado queda pendiente de devolución.
--     Ajuste sobre el PDF: también registra fecha_liberacion en asignacion_unidad.
-- =====================================================================
CREATE OR REPLACE FUNCTION fn_al_cancelar_corrida()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.estado = 'CANCELADA' AND OLD.estado IS DISTINCT FROM 'CANCELADA' THEN
        -- 1. Cancelar boletos activos de la corrida (conservando historial; T6 los audita)
        UPDATE boleto
           SET estado = 'CANCELADO',
               fecha_cancelacion = CURRENT_TIMESTAMP,
               observacion_cambio = 'Cancelación automática por cancelación de la corrida'
         WHERE id_corrida = NEW.id_corrida
           AND estado IN ('EMITIDO', 'CONFIRMADO');

        -- 2. Liberar asignación de conductores de la corrida
        UPDATE asignacion_conductor
           SET estado_asignacion = 'LIBERADO',
               fecha_liberacion = CURRENT_TIMESTAMP
         WHERE id_corrida = NEW.id_corrida
           AND estado_asignacion = 'ASIGNADA';

        -- 3. Liberar asignación de unidad (autobús)
        UPDATE asignacion_unidad
           SET estado_asignacion = 'LIBERADO',
               fecha_liberacion = CURRENT_TIMESTAMP
         WHERE id_corrida = NEW.id_corrida
           AND estado_asignacion = 'ASIGNADA';

        -- 4. Liberar cupo/reserva de andén
        UPDATE asignacion_anden
           SET estado_ocupacion = 'CANCELADA'
         WHERE id_corrida = NEW.id_corrida
           AND estado_ocupacion IN ('PROGRAMADA', 'OCUPADA');

        -- 5. Marcar equipaje documentado como pendiente de devolución (T5 lo audita)
        UPDATE equipaje
           SET estado = 'DEVOLUCION_PENDIENTE',
               observacion_estado = 'Corrida cancelada: equipaje pendiente de devolución'
         WHERE id_corrida = NEW.id_corrida
           AND estado = 'DOCUMENTADO';
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_after_cancelar_corrida
AFTER UPDATE OF estado ON corrida
FOR EACH ROW
EXECUTE FUNCTION fn_al_cancelar_corrida();


-- =====================================================================
-- T2. Venta de boletos: disponibilidad de asiento por tramo
--     Regla: un boleto activo no puede traslapar sus escalas con otro boleto
--     activo del mismo asiento en la misma corrida. 1→2 y 2→4 conviven; 1→3 no.
--     Ajustes sobre el PDF: bloqueo de la corrida (concurrencia) y no se
--     venden boletos de corridas CANCELADA o FINALIZADA.
-- =====================================================================
CREATE OR REPLACE FUNCTION fn_validar_asiento_por_tramo()
RETURNS TRIGGER AS $$
DECLARE
    v_estado_corrida  VARCHAR(15);
    v_conflicto       INTEGER;
BEGIN
    IF NEW.estado IN ('EMITIDO', 'CONFIRMADO') THEN
        -- Serializa la venta por corrida y obtiene su estado
        SELECT estado INTO v_estado_corrida
          FROM corrida
         WHERE id_corrida = NEW.id_corrida
           FOR UPDATE;

        IF v_estado_corrida IN ('CANCELADA', 'FINALIZADA') THEN
            RAISE EXCEPTION 'La corrida % está % y no admite boletos activos.',
                NEW.id_corrida, v_estado_corrida
                USING HINT = 'trg_before_boleto_traslape';
        END IF;

        SELECT COUNT(*)
          INTO v_conflicto
          FROM boleto b
         WHERE b.id_corrida = NEW.id_corrida
           AND b.id_asiento = NEW.id_asiento
           AND b.estado IN ('EMITIDO', 'CONFIRMADO')
           AND b.id_boleto <> COALESCE(NEW.id_boleto, -1)
           AND NEW.orden_escala_origen  < b.orden_escala_destino
           AND NEW.orden_escala_destino > b.orden_escala_origen;

        IF v_conflicto > 0 THEN
            RAISE EXCEPTION 'El asiento % ya se encuentra ocupado en uno o más tramos solicitados de la corrida %.',
                NEW.id_asiento, NEW.id_corrida
                USING HINT = 'trg_before_boleto_traslape';
        END IF;
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_before_boleto_traslape
BEFORE INSERT OR UPDATE OF id_corrida, id_asiento, orden_escala_origen, orden_escala_destino, estado
ON boleto
FOR EACH ROW
EXECUTE FUNCTION fn_validar_asiento_por_tramo();


-- =====================================================================
-- T3. Asignación de conductores: licencia, traslapes y descanso mínimo
--     Regla (PDF): licencia vigente a la fecha del viaje, sin corridas
--     traslapadas y con al menos 8 h de descanso entre corridas.
--     Ajustes: conductor activo, corrida vigente, la corrida debe tener
--     autobús y la licencia debe ser la que exige ese autobús (P3).
--     El descanso se valida en ambos sentidos (corrida anterior y siguiente).
-- =====================================================================
CREATE OR REPLACE FUNCTION fn_validar_asignacion_conductor()
RETURNS TRIGGER AS $$
DECLARE
    v_licencia_vigente       DATE;
    v_tipo_licencia          INT;
    v_activo                 BOOLEAN;
    v_fecha_salida           TIMESTAMP;
    v_fecha_llegada          TIMESTAMP;
    v_estado_corrida         VARCHAR(15);
    v_licencia_requerida     INT;
    v_traslape               INTEGER;
    v_descanso_insuficiente  INTEGER;
BEGIN
    SELECT fecha_hora_salida_prog, fecha_hora_llegada_prog, estado
      INTO v_fecha_salida, v_fecha_llegada, v_estado_corrida
      FROM corrida
     WHERE id_corrida = NEW.id_corrida;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'La corrida % no existe.', NEW.id_corrida
            USING HINT = 'trg_before_asignar_conductor';
    END IF;

    IF v_estado_corrida IN ('CANCELADA', 'FINALIZADA') THEN
        RAISE EXCEPTION 'La corrida % está % y no admite asignaciones.',
            NEW.id_corrida, v_estado_corrida
            USING HINT = 'trg_before_asignar_conductor';
    END IF;

    -- Bloquea al conductor para que dos asignaciones simultáneas no se crucen
    SELECT fecha_vencimiento_licencia, id_tipo_licencia, activo
      INTO v_licencia_vigente, v_tipo_licencia, v_activo
      FROM conductor
     WHERE id_conductor = NEW.id_conductor
       FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'El conductor % no existe.', NEW.id_conductor
            USING HINT = 'trg_before_asignar_conductor';
    END IF;

    IF NOT v_activo THEN
        RAISE EXCEPTION 'El conductor % está dado de baja.', NEW.id_conductor
            USING HINT = 'trg_before_asignar_conductor';
    END IF;

    IF v_licencia_vigente IS NULL OR v_licencia_vigente < v_fecha_llegada::DATE THEN
        RAISE EXCEPTION 'El conductor % no cuenta con licencia vigente para la corrida %.',
            NEW.id_conductor, NEW.id_corrida
            USING HINT = 'trg_before_asignar_conductor';
    END IF;

    -- Compatibilidad licencia ↔ unidad asignada
    SELECT a.id_tipo_licencia_requerida
      INTO v_licencia_requerida
      FROM asignacion_unidad au
      JOIN autobus a ON a.id_autobus = au.id_autobus
     WHERE au.id_corrida = NEW.id_corrida
       AND au.estado_asignacion = 'ASIGNADA';

    IF NOT FOUND THEN
        RAISE EXCEPTION 'La corrida % no tiene autobús asignado; asigne la unidad antes que los conductores.',
            NEW.id_corrida
            USING HINT = 'trg_before_asignar_conductor';
    END IF;

    IF v_tipo_licencia <> v_licencia_requerida THEN
        RAISE EXCEPTION 'La licencia del conductor % no es compatible con el autobús asignado a la corrida %.',
            NEW.id_conductor, NEW.id_corrida
            USING HINT = 'trg_before_asignar_conductor';
    END IF;

    SELECT COUNT(*)
      INTO v_traslape
      FROM asignacion_conductor ac
      JOIN corrida c ON c.id_corrida = ac.id_corrida
     WHERE ac.id_conductor = NEW.id_conductor
       AND ac.estado_asignacion = 'ASIGNADA'
       AND c.estado <> 'CANCELADA'
       AND c.id_corrida <> NEW.id_corrida
       AND v_fecha_salida  < c.fecha_hora_llegada_prog
       AND v_fecha_llegada > c.fecha_hora_salida_prog;

    IF v_traslape > 0 THEN
        RAISE EXCEPTION 'El conductor % ya tiene una corrida asignada en horario traslapado.',
            NEW.id_conductor
            USING HINT = 'trg_before_asignar_conductor';
    END IF;

    SELECT COUNT(*)
      INTO v_descanso_insuficiente
      FROM asignacion_conductor ac
      JOIN corrida c ON c.id_corrida = ac.id_corrida
     WHERE ac.id_conductor = NEW.id_conductor
       AND ac.estado_asignacion = 'ASIGNADA'
       AND c.estado <> 'CANCELADA'
       AND c.id_corrida <> NEW.id_corrida
       AND (
             -- corrida anterior: llegó menos de 8 h antes de esta salida
             (c.fecha_hora_llegada_prog <= v_fecha_salida
              AND v_fecha_salida - c.fecha_hora_llegada_prog < INTERVAL '8 hours')
          OR -- corrida siguiente: sale menos de 8 h después de esta llegada
             (c.fecha_hora_salida_prog >= v_fecha_llegada
              AND c.fecha_hora_salida_prog - v_fecha_llegada < INTERVAL '8 hours')
           );

    IF v_descanso_insuficiente > 0 THEN
        RAISE EXCEPTION 'El conductor % no cumple el mínimo de 8 horas de descanso.',
            NEW.id_conductor
            USING HINT = 'trg_before_asignar_conductor';
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_before_asignar_conductor
BEFORE INSERT OR UPDATE OF id_conductor, id_corrida, estado_asignacion ON asignacion_conductor
FOR EACH ROW
WHEN (NEW.estado_asignacion = 'ASIGNADA')
EXECUTE FUNCTION fn_validar_asignacion_conductor();


-- =====================================================================
-- T4. Control de andenes: cupo máximo por ventana horaria
--     Regla (PDF): no exceder cupo_maximo de asignaciones activas que se
--     cruzan en la misma franja horaria.
--     Ajustes: el andén debe estar en la terminal de esa escala y su tipo
--     debe corresponder al movimiento (SALIDA → ABORDAJE/PASO,
--     LLEGADA → DESCENSO/PASO).
-- =====================================================================
CREATE OR REPLACE FUNCTION fn_validar_cupo_anden()
RETURNS TRIGGER AS $$
DECLARE
    v_cupo_max          INTEGER;
    v_terminal_anden    INT;
    v_tipo_operacion    VARCHAR(10);
    v_terminal_escala   INT;
    v_ocupados          INTEGER;
BEGIN
    -- Bloquea el andén para que dos reservas simultáneas no rebasen el cupo
    SELECT cupo_maximo, id_terminal, tipo_operacion
      INTO v_cupo_max, v_terminal_anden, v_tipo_operacion
      FROM anden
     WHERE id_anden = NEW.id_anden
       FOR UPDATE;

    SELECT re.id_terminal
      INTO v_terminal_escala
      FROM corrida_escala ce
      JOIN ruta_escala re ON re.id_ruta = ce.id_ruta AND re.orden = ce.orden
     WHERE ce.id_corrida = NEW.id_corrida
       AND ce.orden = NEW.orden_escala;

    IF v_terminal_anden <> v_terminal_escala THEN
        RAISE EXCEPTION 'El andén % no pertenece a la terminal de la escala % de la corrida %.',
            NEW.id_anden, NEW.orden_escala, NEW.id_corrida
            USING HINT = 'trg_before_asignar_anden';
    END IF;

    IF (NEW.tipo_movimiento = 'SALIDA'  AND v_tipo_operacion NOT IN ('ABORDAJE', 'PASO'))
    OR (NEW.tipo_movimiento = 'LLEGADA' AND v_tipo_operacion NOT IN ('DESCENSO', 'PASO')) THEN
        RAISE EXCEPTION 'El andén % es de tipo % y no admite movimientos de %.',
            NEW.id_anden, v_tipo_operacion, NEW.tipo_movimiento
            USING HINT = 'trg_before_asignar_anden';
    END IF;

    SELECT COUNT(*)
      INTO v_ocupados
      FROM asignacion_anden aa
     WHERE aa.id_anden = NEW.id_anden
       AND aa.estado_ocupacion IN ('PROGRAMADA', 'OCUPADA')
       AND aa.id_asignacion_anden <> COALESCE(NEW.id_asignacion_anden, -1)
       AND NEW.hora_inicio_prog < aa.hora_fin_prog
       AND NEW.hora_fin_prog    > aa.hora_inicio_prog;

    IF v_ocupados >= v_cupo_max THEN
        RAISE EXCEPTION 'Cupo máximo (%) alcanzado para el andén % en el horario solicitado.',
            v_cupo_max, NEW.id_anden
            USING HINT = 'trg_before_asignar_anden';
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_before_asignar_anden
BEFORE INSERT OR UPDATE OF id_anden, hora_inicio_prog, hora_fin_prog, estado_ocupacion ON asignacion_anden
FOR EACH ROW
WHEN (NEW.estado_ocupacion IN ('PROGRAMADA', 'OCUPADA'))
EXECUTE FUNCTION fn_validar_cupo_anden();


-- =====================================================================
-- T5. Equipaje: validación de entrega y auditoría de estados
--     Regla (PDF): para marcar ENTREGADO debe validarse el talón y registrar
--     fecha_entrega; cada cambio de estado se guarda en historial_equipaje.
--     Ajuste: también se dispara en INSERT, para que el historial incluya
--     el estado inicial DOCUMENTADO (en INSERT, OLD es NULL).
-- =====================================================================
CREATE OR REPLACE FUNCTION fn_auditar_y_validar_equipaje()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.estado = 'ENTREGADO'
       AND (NEW.validado_por_talon IS DISTINCT FROM TRUE OR NEW.fecha_entrega IS NULL) THEN
        RAISE EXCEPTION 'Para marcar el equipaje % como ENTREGADO debe validarse el talón y registrar fecha_entrega.',
            NEW.id_equipaje
            USING HINT = 'trg_after_update_equipaje';
    END IF;

    IF TG_OP = 'INSERT' OR NEW.estado IS DISTINCT FROM OLD.estado THEN
        INSERT INTO historial_equipaje (id_equipaje, estado_anterior, estado_nuevo, fecha_cambio, observacion)
        VALUES (
            NEW.id_equipaje,
            CASE WHEN TG_OP = 'UPDATE' THEN OLD.estado END,
            NEW.estado,
            CURRENT_TIMESTAMP,
            COALESCE(NEW.observacion_estado, 'Cambio de estado automático por trigger')
        );
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_after_update_equipaje
AFTER INSERT OR UPDATE OF estado, validado_por_talon, fecha_entrega ON equipaje
FOR EACH ROW
EXECUTE FUNCTION fn_auditar_y_validar_equipaje();


-- =====================================================================
-- T6. Historial de boletos (adicional, P2)
--     Registra emisión, cambios de asiento/tramo/horario y cancelaciones,
--     vengan del backend, de T1 o de una edición directa en la BD.
--     Es AFTER: si T2 rechaza el cambio, aquí no se registra nada.
-- =====================================================================
CREATE OR REPLACE FUNCTION fn_auditar_boleto()
RETURNS TRIGGER AS $$
DECLARE
    v_tipo VARCHAR(20);
BEGIN
    IF TG_OP = 'INSERT' THEN
        v_tipo := 'EMISION';
    ELSIF NEW.estado = 'CANCELADO' AND OLD.estado IS DISTINCT FROM 'CANCELADO' THEN
        v_tipo := 'CANCELACION';
    ELSIF NEW.id_corrida IS DISTINCT FROM OLD.id_corrida THEN
        v_tipo := 'CAMBIO_HORARIO';
    ELSIF NEW.id_asiento IS DISTINCT FROM OLD.id_asiento THEN
        v_tipo := 'CAMBIO_ASIENTO';
    ELSIF (NEW.orden_escala_origen, NEW.orden_escala_destino)
          IS DISTINCT FROM (OLD.orden_escala_origen, OLD.orden_escala_destino) THEN
        v_tipo := 'CAMBIO_TRAMO';
    ELSIF NEW.estado IS DISTINCT FROM OLD.estado THEN
        v_tipo := 'CAMBIO_ESTADO';
    ELSE
        RETURN NEW;   -- cambió una columna que no se audita
    END IF;

    INSERT INTO historial_boleto (
        id_boleto, tipo_cambio,
        id_corrida_ant, id_corrida_nuevo,
        id_asiento_ant, id_asiento_nuevo,
        origen_ant,     origen_nuevo,
        destino_ant,    destino_nuevo,
        estado_ant,     estado_nuevo,
        observacion)
    VALUES (
        NEW.id_boleto, v_tipo,
        OLD.id_corrida,           NEW.id_corrida,
        OLD.id_asiento,           NEW.id_asiento,
        OLD.orden_escala_origen,  NEW.orden_escala_origen,
        OLD.orden_escala_destino, NEW.orden_escala_destino,
        OLD.estado,               NEW.estado,
        COALESCE(NEW.observacion_cambio, 'Cambio registrado automáticamente por trigger'));

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_after_auditar_boleto
AFTER INSERT OR UPDATE OF id_corrida, id_asiento, orden_escala_origen, orden_escala_destino, estado
ON boleto
FOR EACH ROW
EXECUTE FUNCTION fn_auditar_boleto();


-- =====================================================================
-- T7. Asignación de unidad (adicional, P3)
--     Regla: solo autobuses OPERATIVO, sin otra corrida traslapada y
--     compatibles con la licencia de los conductores ya asignados
--     (cubre la reasignación por falla mecánica).
-- =====================================================================
CREATE OR REPLACE FUNCTION fn_validar_asignacion_unidad()
RETURNS TRIGGER AS $$
DECLARE
    v_fecha_salida        TIMESTAMP;
    v_fecha_llegada       TIMESTAMP;
    v_estado_corrida      VARCHAR(15);
    v_estado_mant         VARCHAR(20);
    v_licencia_requerida  INT;
    v_traslape            INTEGER;
    v_incompatibles       INTEGER;
BEGIN
    SELECT fecha_hora_salida_prog, fecha_hora_llegada_prog, estado
      INTO v_fecha_salida, v_fecha_llegada, v_estado_corrida
      FROM corrida
     WHERE id_corrida = NEW.id_corrida;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'La corrida % no existe.', NEW.id_corrida
            USING HINT = 'trg_before_asignar_unidad';
    END IF;

    IF v_estado_corrida IN ('CANCELADA', 'FINALIZADA') THEN
        RAISE EXCEPTION 'La corrida % está % y no admite asignaciones.',
            NEW.id_corrida, v_estado_corrida
            USING HINT = 'trg_before_asignar_unidad';
    END IF;

    -- Bloquea el autobús para que no se asigne dos veces en paralelo
    SELECT estado_mantenimiento, id_tipo_licencia_requerida
      INTO v_estado_mant, v_licencia_requerida
      FROM autobus
     WHERE id_autobus = NEW.id_autobus
       FOR UPDATE;

    IF v_estado_mant <> 'OPERATIVO' THEN
        RAISE EXCEPTION 'El autobús % está en estado % y no puede asignarse.',
            NEW.id_autobus, v_estado_mant
            USING HINT = 'trg_before_asignar_unidad';
    END IF;

    SELECT COUNT(*)
      INTO v_traslape
      FROM asignacion_unidad au
      JOIN corrida c ON c.id_corrida = au.id_corrida
     WHERE au.id_autobus = NEW.id_autobus
       AND au.estado_asignacion = 'ASIGNADA'
       AND au.id_asignacion_unidad <> COALESCE(NEW.id_asignacion_unidad, -1)
       AND c.estado <> 'CANCELADA'
       AND c.id_corrida <> NEW.id_corrida
       AND v_fecha_salida  < c.fecha_hora_llegada_prog
       AND v_fecha_llegada > c.fecha_hora_salida_prog;

    IF v_traslape > 0 THEN
        RAISE EXCEPTION 'El autobús % ya está asignado a otra corrida en horario traslapado.',
            NEW.id_autobus
            USING HINT = 'trg_before_asignar_unidad';
    END IF;

    SELECT COUNT(*)
      INTO v_incompatibles
      FROM asignacion_conductor ac
      JOIN conductor co ON co.id_conductor = ac.id_conductor
     WHERE ac.id_corrida = NEW.id_corrida
       AND ac.estado_asignacion = 'ASIGNADA'
       AND co.id_tipo_licencia <> v_licencia_requerida;

    IF v_incompatibles > 0 THEN
        RAISE EXCEPTION 'El autobús % requiere una licencia distinta a la de los conductores asignados a la corrida %.',
            NEW.id_autobus, NEW.id_corrida
            USING HINT = 'trg_before_asignar_unidad';
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_before_asignar_unidad
BEFORE INSERT OR UPDATE OF id_autobus, id_corrida, estado_asignacion ON asignacion_unidad
FOR EACH ROW
WHEN (NEW.estado_asignacion = 'ASIGNADA')
EXECUTE FUNCTION fn_validar_asignacion_unidad();
