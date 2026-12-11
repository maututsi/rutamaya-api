-- =====================================================================
--  RutaMaya · db/tests/_helpers.sql — Utilidades para las pruebas
--
--  run_all antepone este archivo a cada script de prueba. Todo se crea en
--  el esquema temporal de la sesión (pg_temp), así que no deja nada en la
--  base al terminar.
--
--  Registro de resultados:
--    pg_temp.debe_pasar(caso, sql)            la sentencia debe ejecutarse; devuelve el id que regrese
--    pg_temp.debe_bloquear(caso, sql, trigger) la sentencia debe fallar con HINT = trigger
--                                              (si no falla, se deshace y se marca FALLA)
--    pg_temp.verificar(caso, condicion)       comprueba el estado de la base
--    pg_temp.resumen(titulo)                  totaliza; lanza error si hubo alguna FALLA
--
--  Atajos de dominio (equivalen a lo que harán los endpoints):
--    crear_corrida, asignar_unidad, asignar_conductor, asignar_anden,
--    asiento, vender, documentar
-- =====================================================================

SET client_min_messages = warning;

CREATE TEMP TABLE tmp_resultado (
    n          SERIAL PRIMARY KEY,
    caso       TEXT NOT NULL,
    esperado   TEXT NOT NULL,      -- Éxito | Bloqueo | Verificación
    resultado  TEXT NOT NULL,      -- OK | FALLA
    detalle    TEXT
);


-- ---------------------------------------------------------------------
-- Registro de resultados
-- ---------------------------------------------------------------------

CREATE FUNCTION pg_temp.debe_pasar(p_caso TEXT, p_sql TEXT)
RETURNS INT AS $$
DECLARE
    v_id   INT;
    v_msg  TEXT;
BEGIN
    EXECUTE p_sql INTO v_id;
    INSERT INTO tmp_resultado (caso, esperado, resultado)
    VALUES (p_caso, 'Éxito', 'OK');
    RETURN v_id;
EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT;
    INSERT INTO tmp_resultado (caso, esperado, resultado, detalle)
    VALUES (p_caso, 'Éxito', 'FALLA', v_msg);
    RETURN NULL;
END;
$$ LANGUAGE plpgsql;


CREATE FUNCTION pg_temp.debe_bloquear(p_caso TEXT, p_sql TEXT, p_trigger TEXT)
RETURNS VOID AS $$
DECLARE
    v_msg   TEXT;
    v_hint  TEXT;
BEGIN
    BEGIN
        EXECUTE p_sql;
        -- Si llegó aquí no hubo bloqueo: se lanza un error propio para deshacer la sentencia
        RAISE EXCEPTION 'sin bloqueo' USING ERRCODE = 'RMT01';
    EXCEPTION
        WHEN SQLSTATE 'RMT01' THEN
            INSERT INTO tmp_resultado (caso, esperado, resultado, detalle)
            VALUES (p_caso, 'Bloqueo', 'FALLA', 'La operación se ejecutó sin ser bloqueada');
            RETURN;
        WHEN OTHERS THEN
            GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT, v_hint = PG_EXCEPTION_HINT;
    END;

    INSERT INTO tmp_resultado (caso, esperado, resultado, detalle)
    VALUES (p_caso, 'Bloqueo',
            CASE WHEN v_hint = p_trigger THEN 'OK' ELSE 'FALLA' END,
            CASE WHEN v_hint = p_trigger THEN v_msg
                 ELSE format('Se esperaba %s y bloqueó %s: %s',
                             p_trigger, COALESCE(NULLIF(v_hint, ''), 'otra regla'), v_msg) END);
END;
$$ LANGUAGE plpgsql;


CREATE FUNCTION pg_temp.verificar(p_caso TEXT, p_condicion BOOLEAN)
RETURNS VOID AS $$
    INSERT INTO tmp_resultado (caso, esperado, resultado)
    VALUES (p_caso, 'Verificación', CASE WHEN COALESCE(p_condicion, FALSE) THEN 'OK' ELSE 'FALLA' END);
$$ LANGUAGE sql;


CREATE FUNCTION pg_temp.resumen(p_titulo TEXT)
RETURNS TEXT AS $$
DECLARE
    v_total   INT;
    v_fallas  INT;
BEGIN
    SELECT COUNT(*), COUNT(*) FILTER (WHERE resultado = 'FALLA')
      INTO v_total, v_fallas
      FROM tmp_resultado;

    IF v_fallas > 0 THEN
        RAISE EXCEPTION '%: % de % casos con FALLA', p_titulo, v_fallas, v_total;
    END IF;

    RETURN format('%s: %s de %s casos OK', p_titulo, v_total, v_total);
END;
$$ LANGUAGE plpgsql;


-- ---------------------------------------------------------------------
-- Atajos de dominio
-- ---------------------------------------------------------------------

-- Crea la corrida y su itinerario (corrida_escala) a partir de ruta_escala, como hará E1
CREATE FUNCTION pg_temp.crear_corrida(p_ruta TEXT, p_servicio TEXT, p_distribucion TEXT, p_salida TIMESTAMP)
RETURNS INT AS $$
DECLARE
    v_ruta     INT;
    v_minutos  INT;
    v_ultima   SMALLINT;
    v_id       INT;
BEGIN
    SELECT id_ruta INTO v_ruta FROM ruta WHERE clave = p_ruta;
    SELECT MAX(min_desde_origen), MAX(orden) INTO v_minutos, v_ultima
      FROM ruta_escala WHERE id_ruta = v_ruta;

    INSERT INTO corrida (id_ruta, id_tipo_servicio, id_distribucion, fecha_hora_salida_prog, fecha_hora_llegada_prog)
    VALUES (v_ruta,
            (SELECT id_tipo_servicio FROM tipo_servicio WHERE nombre = p_servicio),
            (SELECT id_distribucion FROM distribucion_asientos WHERE nombre = p_distribucion),
            p_salida,
            p_salida + make_interval(mins => v_minutos))
    RETURNING id_corrida INTO v_id;

    INSERT INTO corrida_escala (id_corrida, id_ruta, orden, llegada_prog, salida_prog)
    SELECT v_id, re.id_ruta, re.orden,
           CASE WHEN re.orden = 1 THEN NULL
                ELSE p_salida + make_interval(mins => re.min_desde_origen) END,
           CASE WHEN re.orden = v_ultima THEN NULL
                ELSE p_salida + make_interval(mins => re.min_desde_origen + re.min_parada) END
      FROM ruta_escala re
     WHERE re.id_ruta = v_ruta;

    RETURN v_id;
END;
$$ LANGUAGE plpgsql;


CREATE FUNCTION pg_temp.asignar_unidad(p_corrida INT, p_num_economico TEXT)
RETURNS INT AS $$
    INSERT INTO asignacion_unidad (id_corrida, id_autobus, id_distribucion, motivo)
    SELECT p_corrida, id_autobus, id_distribucion, 'Prueba'
      FROM autobus WHERE num_economico = p_num_economico
    RETURNING id_asignacion_unidad;
$$ LANGUAGE sql;


CREATE FUNCTION pg_temp.asignar_conductor(p_corrida INT, p_num_licencia TEXT, p_rol TEXT DEFAULT 'TITULAR')
RETURNS INT AS $$
    INSERT INTO asignacion_conductor (id_corrida, id_conductor, rol, motivo)
    SELECT p_corrida, id_conductor, p_rol, 'Prueba'
      FROM conductor WHERE num_licencia = p_num_licencia
    RETURNING id_asignacion_conductor;
$$ LANGUAGE sql;


-- SALIDA ocupa los 20 min previos a la salida de la escala; LLEGADA los 20 min posteriores a la llegada
CREATE FUNCTION pg_temp.asignar_anden(p_corrida INT, p_orden INT, p_terminal TEXT, p_numero INT, p_movimiento TEXT)
RETURNS INT AS $$
    INSERT INTO asignacion_anden (id_corrida, orden_escala, id_anden, tipo_movimiento, hora_inicio_prog, hora_fin_prog)
    SELECT ce.id_corrida, ce.orden, an.id_anden, p_movimiento,
           CASE p_movimiento WHEN 'SALIDA' THEN ce.salida_prog - INTERVAL '20 minutes' ELSE ce.llegada_prog END,
           CASE p_movimiento WHEN 'SALIDA' THEN ce.salida_prog ELSE ce.llegada_prog + INTERVAL '20 minutes' END
      FROM corrida_escala ce
      JOIN terminal t ON t.clave = p_terminal
      JOIN anden an   ON an.id_terminal = t.id_terminal AND an.numero = p_numero
     WHERE ce.id_corrida = p_corrida AND ce.orden = p_orden
    RETURNING id_asignacion_anden;
$$ LANGUAGE sql;


-- id_asiento del número de asiento en la distribución de la corrida
CREATE FUNCTION pg_temp.asiento(p_corrida INT, p_numero INT)
RETURNS INT AS $$
    SELECT a.id_asiento
      FROM corrida c
      JOIN asiento a ON a.id_distribucion = c.id_distribucion AND a.numero = p_numero
     WHERE c.id_corrida = p_corrida;
$$ LANGUAGE sql;


-- Vende un boleto sin descuento al primer pasajero; precio = suma de los tramos
CREATE FUNCTION pg_temp.vender(p_corrida INT, p_num_asiento INT, p_origen INT, p_destino INT,
                               p_estado TEXT DEFAULT 'EMITIDO')
RETURNS INT AS $$
    INSERT INTO boleto (folio, id_corrida, id_distribucion, id_asiento, id_pasajero,
                        orden_escala_origen, orden_escala_destino, id_tipo_descuento,
                        precio_base, estado)
    SELECT 'TEST-' || substr(md5(random()::TEXT), 1, 12),
           c.id_corrida, c.id_distribucion, pg_temp.asiento(c.id_corrida, p_num_asiento),
           (SELECT MIN(id_pasajero) FROM pasajero),
           p_origen, p_destino,
           (SELECT id_tipo_descuento FROM tipo_descuento WHERE clave = 'NINGUNO'),
           (SELECT SUM(tt.precio) FROM tarifa_tramo tt
             WHERE tt.id_ruta = c.id_ruta AND tt.id_tipo_servicio = c.id_tipo_servicio
               AND tt.orden_origen >= p_origen AND tt.orden_origen < p_destino),
           p_estado
      FROM corrida c
     WHERE c.id_corrida = p_corrida
    RETURNING id_boleto;
$$ LANGUAGE sql;


CREATE FUNCTION pg_temp.documentar(p_boleto INT, p_estado TEXT DEFAULT 'DOCUMENTADO')
RETURNS INT AS $$
    INSERT INTO equipaje (id_boleto, id_corrida, codigo_talon, descripcion, peso_kg, estado)
    SELECT b.id_boleto, b.id_corrida, 'TT-' || substr(md5(random()::TEXT), 1, 12),
           'Maleta de prueba', 15, p_estado
      FROM boleto b
     WHERE b.id_boleto = p_boleto
    RETURNING id_equipaje;
$$ LANGUAGE sql;
