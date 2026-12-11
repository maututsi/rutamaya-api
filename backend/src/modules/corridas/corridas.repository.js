// Repository de corridas: solo SQL.
// Cada función recibe `db` como primer argumento: el pool para lecturas sueltas
// o el `client` de withTransaction cuando forma parte de una transacción.

// ---------------------------------------------------------------------------
// Lecturas de apoyo para los services
// ---------------------------------------------------------------------------

/** Ruta con su duración total (minutos hasta la última escala) */
export async function obtenerRutaConDuracion(db, idRuta) {
  const { rows } = await db.query(`
    SELECT r.id_ruta, r.clave, r.activa,
           MAX(re.min_desde_origen)::INT AS duracion_min,
           MAX(re.orden)::INT            AS ultima_escala
      FROM ruta r
      JOIN ruta_escala re ON re.id_ruta = r.id_ruta
     WHERE r.id_ruta = $1
     GROUP BY r.id_ruta`, [idRuta]);
  return rows[0] ?? null;
}

export async function rutaTieneTarifas(db, idRuta, idTipoServicio) {
  const { rows } = await db.query(`
    SELECT EXISTS (SELECT 1 FROM tarifa_tramo WHERE id_ruta = $1 AND id_tipo_servicio = $2) AS existe`,
    [idRuta, idTipoServicio]);
  return rows[0].existe;
}

export async function fechaEsFutura(db, fechaHora) {
  const { rows } = await db.query('SELECT $1::TIMESTAMP > LOCALTIMESTAMP AS futura', [fechaHora]);
  return rows[0].futura;
}

/** Corrida sola; con `bloquear` toma un FOR UPDATE para serializar cambios de estado */
export async function obtenerCorrida(db, idCorrida, { bloquear = false } = {}) {
  const { rows } = await db.query(`
    SELECT c.*, r.clave AS ruta,
           (SELECT MAX(orden)::INT FROM corrida_escala WHERE id_corrida = c.id_corrida) AS ultima_escala
      FROM corrida c
      JOIN ruta r ON r.id_ruta = c.id_ruta
     WHERE c.id_corrida = $1
     ${bloquear ? 'FOR UPDATE OF c' : ''}`, [idCorrida]);
  return rows[0] ?? null;
}

export async function obtenerAutobus(db, idAutobus) {
  const { rows } = await db.query(`
    SELECT id_autobus, num_economico, id_distribucion, estado_mantenimiento
      FROM autobus WHERE id_autobus = $1`, [idAutobus]);
  return rows[0] ?? null;
}

export async function obtenerUnidadActiva(db, idCorrida) {
  const { rows } = await db.query(`
    SELECT au.id_asignacion_unidad, au.id_autobus, a.num_economico
      FROM asignacion_unidad au
      JOIN autobus a ON a.id_autobus = au.id_autobus
     WHERE au.id_corrida = $1 AND au.estado_asignacion = 'ASIGNADA'`, [idCorrida]);
  return rows[0] ?? null;
}

export async function obtenerEscala(db, idCorrida, orden) {
  const { rows } = await db.query(`
    SELECT ce.orden, ce.llegada_prog, ce.salida_prog, t.clave AS clave_terminal
      FROM corrida_escala ce
      JOIN ruta_escala re ON re.id_ruta = ce.id_ruta AND re.orden = ce.orden
      JOIN terminal t     ON t.id_terminal = re.id_terminal
     WHERE ce.id_corrida = $1 AND ce.orden = $2`, [idCorrida, orden]);
  return rows[0] ?? null;
}

// ---------------------------------------------------------------------------
// E1. Crear corrida + itinerario
// ---------------------------------------------------------------------------

export async function insertarCorrida(db, { idRuta, idTipoServicio, idDistribucion, salida, duracionMin }) {
  const { rows } = await db.query(`
    INSERT INTO corrida (id_ruta, id_tipo_servicio, id_distribucion, fecha_hora_salida_prog, fecha_hora_llegada_prog)
    VALUES ($1, $2, $3, $4::TIMESTAMP, $4::TIMESTAMP + make_interval(mins => $5))
    RETURNING *`, [idRuta, idTipoServicio, idDistribucion, salida, duracionMin]);
  return rows[0];
}

/** Genera corrida_escala con las horas programadas a partir de ruta_escala */
export async function generarItinerario(db, idCorrida) {
  const { rows } = await db.query(`
    INSERT INTO corrida_escala (id_corrida, id_ruta, orden, llegada_prog, salida_prog)
    SELECT c.id_corrida, re.id_ruta, re.orden,
           CASE WHEN re.orden = 1 THEN NULL
                ELSE c.fecha_hora_salida_prog + make_interval(mins => re.min_desde_origen) END,
           CASE WHEN re.orden = ult.orden THEN NULL
                ELSE c.fecha_hora_salida_prog + make_interval(mins => re.min_desde_origen + re.min_parada) END
      FROM corrida c
      JOIN ruta_escala re ON re.id_ruta = c.id_ruta
      JOIN LATERAL (SELECT MAX(orden) AS orden FROM ruta_escala WHERE id_ruta = c.id_ruta) ult ON TRUE
     WHERE c.id_corrida = $1
     ORDER BY re.orden
    RETURNING orden, llegada_prog, salida_prog`, [idCorrida]);
  return rows;
}

// ---------------------------------------------------------------------------
// E2. Cancelar corrida
// ---------------------------------------------------------------------------

/** Ids de lo que T1 va a tocar, tomados antes de cancelar */
export async function recursosActivos(db, idCorrida) {
  const { rows } = await db.query(`
    SELECT
      ARRAY(SELECT id_boleto FROM boleto
             WHERE id_corrida = $1 AND estado IN ('EMITIDO', 'CONFIRMADO'))                   AS boletos,
      ARRAY(SELECT id_asignacion_conductor FROM asignacion_conductor
             WHERE id_corrida = $1 AND estado_asignacion = 'ASIGNADA')                        AS conductores,
      ARRAY(SELECT id_asignacion_unidad FROM asignacion_unidad
             WHERE id_corrida = $1 AND estado_asignacion = 'ASIGNADA')                        AS unidades,
      ARRAY(SELECT id_asignacion_anden FROM asignacion_anden
             WHERE id_corrida = $1 AND estado_ocupacion IN ('PROGRAMADA', 'OCUPADA'))         AS andenes,
      ARRAY(SELECT id_equipaje FROM equipaje
             WHERE id_corrida = $1 AND estado = 'DOCUMENTADO')                                AS equipaje`,
    [idCorrida]);
  return rows[0];
}

export async function marcarCancelada(db, idCorrida) {
  const { rows } = await db.query(`
    UPDATE corrida SET estado = 'CANCELADA' WHERE id_corrida = $1 RETURNING *`, [idCorrida]);
  return rows[0];
}

/** Estado final de los registros que tocó T1 */
export async function resumenCascada(db, ids) {
  const [boletos, conductores, unidades, andenes, equipaje] = await Promise.all([
    db.query(`SELECT id_boleto, folio, estado, fecha_cancelacion
                FROM boleto WHERE id_boleto = ANY($1) ORDER BY id_boleto`, [ids.boletos]),
    db.query(`SELECT ac.id_asignacion_conductor, co.nombre || ' ' || co.apellidos AS conductor, ac.rol,
                     ac.estado_asignacion, ac.fecha_liberacion
                FROM asignacion_conductor ac JOIN conductor co ON co.id_conductor = ac.id_conductor
               WHERE ac.id_asignacion_conductor = ANY($1) ORDER BY ac.id_asignacion_conductor`, [ids.conductores]),
    db.query(`SELECT au.id_asignacion_unidad, a.num_economico, au.estado_asignacion, au.fecha_liberacion
                FROM asignacion_unidad au JOIN autobus a ON a.id_autobus = au.id_autobus
               WHERE au.id_asignacion_unidad = ANY($1)`, [ids.unidades]),
    db.query(`SELECT aa.id_asignacion_anden, t.clave || '-' || an.numero AS anden, aa.tipo_movimiento,
                     aa.estado_ocupacion
                FROM asignacion_anden aa
                JOIN anden an   ON an.id_anden = aa.id_anden
                JOIN terminal t ON t.id_terminal = an.id_terminal
               WHERE aa.id_asignacion_anden = ANY($1) ORDER BY aa.id_asignacion_anden`, [ids.andenes]),
    db.query(`SELECT id_equipaje, codigo_talon, estado
                FROM equipaje WHERE id_equipaje = ANY($1) ORDER BY id_equipaje`, [ids.equipaje]),
  ]);
  return {
    boletos_cancelados: boletos.rows,
    conductores_liberados: conductores.rows,
    unidades_liberadas: unidades.rows,
    andenes_cancelados: andenes.rows,
    equipaje_pendiente_devolucion: equipaje.rows,
  };
}

// ---------------------------------------------------------------------------
// Asignaciones (unidad, E3 conductor, E4 andén)
// ---------------------------------------------------------------------------

export async function marcarUnidadReemplazada(db, idAsignacionUnidad, motivo) {
  await db.query(`
    UPDATE asignacion_unidad
       SET estado_asignacion = 'REEMPLAZADA', fecha_liberacion = LOCALTIMESTAMP, motivo = $2
     WHERE id_asignacion_unidad = $1`, [idAsignacionUnidad, motivo]);
}

export async function insertarAsignacionUnidad(db, { idCorrida, idAutobus, idDistribucion, motivo }) {
  const { rows } = await db.query(`
    INSERT INTO asignacion_unidad (id_corrida, id_autobus, id_distribucion, motivo)
    VALUES ($1, $2, $3, $4)
    RETURNING *`, [idCorrida, idAutobus, idDistribucion, motivo]);
  return rows[0];
}

export async function insertarAsignacionConductor(db, { idCorrida, idConductor, rol, motivo }) {
  const { rows } = await db.query(`
    WITH nueva AS (
      INSERT INTO asignacion_conductor (id_corrida, id_conductor, rol, motivo)
      VALUES ($1, $2, $3, $4)
      RETURNING *
    )
    SELECT nueva.*, co.nombre || ' ' || co.apellidos AS conductor
      FROM nueva JOIN conductor co ON co.id_conductor = nueva.id_conductor`,
    [idCorrida, idConductor, rol, motivo]);
  return rows[0];
}

export async function insertarAsignacionAnden(db, { idCorrida, orden, idAnden, tipoMovimiento, minutos }) {
  const { rows } = await db.query(`
    WITH nueva AS (
      INSERT INTO asignacion_anden (id_corrida, orden_escala, id_anden, tipo_movimiento, hora_inicio_prog, hora_fin_prog)
      SELECT ce.id_corrida, ce.orden, $3, $4::VARCHAR,
             CASE $4::VARCHAR WHEN 'SALIDA' THEN ce.salida_prog - make_interval(mins => $5) ELSE ce.llegada_prog END,
             CASE $4::VARCHAR WHEN 'SALIDA' THEN ce.salida_prog ELSE ce.llegada_prog + make_interval(mins => $5) END
        FROM corrida_escala ce
       WHERE ce.id_corrida = $1 AND ce.orden = $2
      RETURNING *
    )
    SELECT nueva.*, t.clave || '-' || an.numero AS anden, an.tipo_operacion, an.cupo_maximo
      FROM nueva
      JOIN anden an   ON an.id_anden = nueva.id_anden
      JOIN terminal t ON t.id_terminal = an.id_terminal`,
    [idCorrida, orden, idAnden, tipoMovimiento, minutos]);
  return rows[0];
}

// ---------------------------------------------------------------------------
// Consultas para el frontend
// ---------------------------------------------------------------------------

export async function listarCorridas(db, { estado, desde, hasta, idRuta }) {
  const { rows } = await db.query(`
    SELECT c.id_corrida, c.estado, c.fecha_hora_salida_prog, c.fecha_hora_llegada_prog,
           r.id_ruta, r.clave AS ruta, r.nombre AS nombre_ruta,
           ts.nombre AS tipo_servicio, d.nombre AS distribucion, d.total_asientos,
           (SELECT a.num_economico
              FROM asignacion_unidad au JOIN autobus a ON a.id_autobus = au.id_autobus
             WHERE au.id_corrida = c.id_corrida AND au.estado_asignacion = 'ASIGNADA') AS autobus,
           COALESCE((SELECT json_agg(json_build_object('rol', ac.rol, 'conductor', co.nombre || ' ' || co.apellidos)
                                     ORDER BY ac.rol DESC)
                       FROM asignacion_conductor ac JOIN conductor co ON co.id_conductor = ac.id_conductor
                      WHERE ac.id_corrida = c.id_corrida AND ac.estado_asignacion = 'ASIGNADA'), '[]') AS conductores,
           (SELECT COUNT(*)::INT FROM boleto b
             WHERE b.id_corrida = c.id_corrida AND b.estado IN ('EMITIDO', 'CONFIRMADO', 'USADO')) AS boletos_vendidos
      FROM corrida c
      JOIN ruta r                  ON r.id_ruta = c.id_ruta
      JOIN tipo_servicio ts        ON ts.id_tipo_servicio = c.id_tipo_servicio
      JOIN distribucion_asientos d ON d.id_distribucion = c.id_distribucion
     WHERE ($1::TEXT IS NULL OR c.estado = $1)
       AND ($2::DATE IS NULL OR c.fecha_hora_salida_prog >= $2::DATE)
       AND ($3::DATE IS NULL OR c.fecha_hora_salida_prog <  $3::DATE + 1)
       AND ($4::INT  IS NULL OR c.id_ruta = $4)
     ORDER BY c.fecha_hora_salida_prog, c.id_corrida`,
    [estado ?? null, desde ?? null, hasta ?? null, idRuta ?? null]);
  return rows;
}

export async function obtenerDetalleCorrida(db, idCorrida) {
  const { rows } = await db.query(`
    SELECT c.id_corrida, c.estado, c.fecha_hora_salida_prog, c.fecha_hora_llegada_prog, c.fecha_creacion,
           r.id_ruta, r.clave AS ruta, r.nombre AS nombre_ruta,
           c.id_tipo_servicio, ts.nombre AS tipo_servicio,
           c.id_distribucion, d.nombre AS distribucion, d.total_asientos
      FROM corrida c
      JOIN ruta r                  ON r.id_ruta = c.id_ruta
      JOIN tipo_servicio ts        ON ts.id_tipo_servicio = c.id_tipo_servicio
      JOIN distribucion_asientos d ON d.id_distribucion = c.id_distribucion
     WHERE c.id_corrida = $1`, [idCorrida]);
  if (!rows[0]) return null;

  const [escalas, unidades, conductores, andenes, boletos] = await Promise.all([
    db.query(`
      SELECT ce.orden, t.id_terminal, t.clave AS clave_terminal, t.nombre AS terminal,
             ce.llegada_prog, ce.salida_prog, ce.llegada_real, ce.salida_real
        FROM corrida_escala ce
        JOIN ruta_escala re ON re.id_ruta = ce.id_ruta AND re.orden = ce.orden
        JOIN terminal t     ON t.id_terminal = re.id_terminal
       WHERE ce.id_corrida = $1 ORDER BY ce.orden`, [idCorrida]),
    db.query(`
      SELECT au.id_asignacion_unidad, a.id_autobus, a.num_economico, a.placas, tl.clave AS licencia_requerida,
             au.estado_asignacion, au.motivo, au.fecha_asignacion, au.fecha_liberacion
        FROM asignacion_unidad au
        JOIN autobus a        ON a.id_autobus = au.id_autobus
        JOIN tipo_licencia tl ON tl.id_tipo_licencia = a.id_tipo_licencia_requerida
       WHERE au.id_corrida = $1 ORDER BY au.id_asignacion_unidad`, [idCorrida]),
    db.query(`
      SELECT ac.id_asignacion_conductor, co.id_conductor, co.nombre || ' ' || co.apellidos AS conductor,
             tl.clave AS tipo_licencia, ac.rol, ac.estado_asignacion, ac.motivo, ac.fecha_asignacion, ac.fecha_liberacion
        FROM asignacion_conductor ac
        JOIN conductor co     ON co.id_conductor = ac.id_conductor
        JOIN tipo_licencia tl ON tl.id_tipo_licencia = co.id_tipo_licencia
       WHERE ac.id_corrida = $1 ORDER BY ac.id_asignacion_conductor`, [idCorrida]),
    db.query(`
      SELECT aa.id_asignacion_anden, aa.orden_escala, t.clave AS clave_terminal, an.numero AS numero_anden,
             t.clave || '-' || an.numero AS anden, an.tipo_operacion, aa.tipo_movimiento,
             aa.hora_inicio_prog, aa.hora_fin_prog, aa.estado_ocupacion
        FROM asignacion_anden aa
        JOIN anden an   ON an.id_anden = aa.id_anden
        JOIN terminal t ON t.id_terminal = an.id_terminal
       WHERE aa.id_corrida = $1 ORDER BY aa.orden_escala, aa.hora_inicio_prog`, [idCorrida]),
    db.query(`
      SELECT b.id_boleto, b.folio, a.numero AS asiento, b.orden_escala_origen, b.orden_escala_destino,
             p.nombre || ' ' || p.apellidos AS pasajero, td.clave AS descuento,
             b.total, b.estado,
             (SELECT COUNT(*)::INT FROM equipaje e WHERE e.id_boleto = b.id_boleto) AS piezas_equipaje
        FROM boleto b
        JOIN asiento a         ON a.id_asiento = b.id_asiento
        JOIN pasajero p        ON p.id_pasajero = b.id_pasajero
        JOIN tipo_descuento td ON td.id_tipo_descuento = b.id_tipo_descuento
       WHERE b.id_corrida = $1 ORDER BY a.numero, b.orden_escala_origen`, [idCorrida]),
  ]);

  return {
    ...rows[0],
    escalas: escalas.rows,
    unidades: unidades.rows,
    conductores: conductores.rows,
    andenes: andenes.rows,
    boletos: boletos.rows,
  };
}

/** Todos los asientos de la distribución, con su disponibilidad para el tramo origen→destino */
export async function asientosPorTramo(db, idCorrida, origen, destino) {
  const { rows } = await db.query(`
    SELECT a.id_asiento, a.numero, a.ubicacion,
           NOT EXISTS (
             SELECT 1 FROM boleto b
              WHERE b.id_corrida = c.id_corrida AND b.id_asiento = a.id_asiento
                AND b.estado IN ('EMITIDO', 'CONFIRMADO')
                AND $2 < b.orden_escala_destino AND $3 > b.orden_escala_origen
           ) AS disponible,
           COALESCE((
             SELECT json_agg(json_build_object('id_boleto', b.id_boleto, 'folio', b.folio,
                                               'origen', b.orden_escala_origen, 'destino', b.orden_escala_destino)
                             ORDER BY b.orden_escala_origen)
               FROM boleto b
              WHERE b.id_corrida = c.id_corrida AND b.id_asiento = a.id_asiento
                AND b.estado IN ('EMITIDO', 'CONFIRMADO')
           ), '[]') AS ocupado_en
      FROM corrida c
      JOIN asiento a ON a.id_distribucion = c.id_distribucion
     WHERE c.id_corrida = $1
     ORDER BY a.numero`, [idCorrida, origen, destino]);
  return rows;
}
