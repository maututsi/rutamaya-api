// Repository de boletos: solo SQL. `db` es el pool o el client de una transacción.

// ---------------------------------------------------------------------------
// Lecturas de apoyo
// ---------------------------------------------------------------------------

export async function obtenerPasajero(db, idPasajero) {
  const { rows } = await db.query(`
    SELECT id_pasajero, nombre || ' ' || apellidos AS pasajero,
           EXTRACT(YEAR FROM age(fecha_nacimiento))::INT AS edad
      FROM pasajero WHERE id_pasajero = $1`, [idPasajero]);
  return rows[0] ?? null;
}

export async function obtenerDescuento(db, idTipoDescuento) {
  const { rows } = await db.query(`
    SELECT id_tipo_descuento, clave, porcentaje
      FROM tipo_descuento WHERE id_tipo_descuento = $1`, [idTipoDescuento]);
  return rows[0] ?? null;
}

export async function obtenerCorrida(db, idCorrida) {
  const { rows } = await db.query(`
    SELECT c.id_corrida, c.id_ruta, c.id_tipo_servicio, c.id_distribucion, c.estado,
           c.fecha_hora_salida_prog, c.fecha_hora_llegada_prog,
           (SELECT MAX(orden)::INT FROM corrida_escala WHERE id_corrida = c.id_corrida) AS ultima_escala
      FROM corrida c WHERE c.id_corrida = $1`, [idCorrida]);
  return rows[0] ?? null;
}

export async function obtenerIdAsiento(db, idDistribucion, numero) {
  const { rows } = await db.query(`
    SELECT id_asiento FROM asiento WHERE id_distribucion = $1 AND numero = $2`, [idDistribucion, numero]);
  return rows[0]?.id_asiento ?? null;
}

/**
 * Precio base del tramo = suma de las tarifas de cada tramo consecutivo.
 * `tramos` permite comprobar que existan todas las tarifas entre origen y destino.
 */
export async function calcularPrecio(db, idCorrida, origen, destino) {
  const { rows } = await db.query(`
    SELECT COALESCE(SUM(tt.precio), 0) AS precio_base, COUNT(*)::INT AS tramos
      FROM corrida c
      JOIN tarifa_tramo tt ON tt.id_ruta = c.id_ruta AND tt.id_tipo_servicio = c.id_tipo_servicio
     WHERE c.id_corrida = $1 AND tt.orden_origen >= $2 AND tt.orden_origen < $3`,
    [idCorrida, origen, destino]);
  return rows[0];
}

/** Boleto con FOR UPDATE opcional, para cambios dentro de una transacción */
export async function obtenerBoleto(db, idBoleto, { bloquear = false } = {}) {
  const { rows } = await db.query(`
    SELECT * FROM boleto WHERE id_boleto = $1 ${bloquear ? 'FOR UPDATE' : ''}`, [idBoleto]);
  return rows[0] ?? null;
}

// ---------------------------------------------------------------------------
// E5. Venta
// ---------------------------------------------------------------------------

export async function insertarBoleto(db, b) {
  const { rows } = await db.query(`
    INSERT INTO boleto (folio, id_corrida, id_distribucion, id_asiento, id_pasajero,
                        orden_escala_origen, orden_escala_destino, id_tipo_descuento,
                        precio_base, monto_descuento, estado)
    VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, ROUND($9::NUMERIC * $10::NUMERIC / 100, 2), 'CONFIRMADO')
    RETURNING id_boleto`,
    [b.folio, b.idCorrida, b.idDistribucion, b.idAsiento, b.idPasajero,
     b.origen, b.destino, b.idTipoDescuento, b.precioBase, b.porcentaje]);
  return rows[0].id_boleto;
}

export async function vincularRegreso(db, idIda, idRegreso) {
  await db.query('UPDATE boleto SET id_boleto_regreso = $2 WHERE id_boleto = $1', [idIda, idRegreso]);
}

export async function insertarPago(db, { idBoleto, metodo }) {
  const { rows } = await db.query(`
    INSERT INTO pago (id_boleto, tipo, metodo, monto, referencia)
    SELECT id_boleto, 'PAGO', $2, total, 'PAGO-' || folio
      FROM boleto WHERE id_boleto = $1
    RETURNING id_pago, tipo, metodo, monto, fecha_pago`, [idBoleto, metodo]);
  return rows[0];
}

// ---------------------------------------------------------------------------
// E6. Cambio de asiento
// ---------------------------------------------------------------------------

/** Siempre se manda la observación (aunque sea NULL) para que T6 no repita la anterior */
export async function actualizarAsiento(db, idBoleto, idAsiento, observacion) {
  await db.query(`
    UPDATE boleto SET id_asiento = $2, observacion_cambio = $3 WHERE id_boleto = $1`,
    [idBoleto, idAsiento, observacion]);
}

// ---------------------------------------------------------------------------
// Consultas
// ---------------------------------------------------------------------------

const SELECT_BOLETO = `
  SELECT b.id_boleto, b.folio, b.estado,
         b.id_corrida, r.clave AS ruta, c.fecha_hora_salida_prog, c.estado AS estado_corrida,
         b.id_asiento, a.numero AS asiento, a.ubicacion,
         b.orden_escala_origen, t_o.clave AS origen, b.orden_escala_destino, t_d.clave AS destino,
         b.id_pasajero, p.nombre || ' ' || p.apellidos AS pasajero,
         td.clave AS descuento, b.precio_base, b.monto_descuento, b.total,
         b.id_boleto_regreso, br.folio AS folio_regreso,
         b.fecha_emision, b.fecha_cancelacion
    FROM boleto b
    JOIN corrida c         ON c.id_corrida = b.id_corrida
    JOIN ruta r            ON r.id_ruta = c.id_ruta
    JOIN asiento a         ON a.id_asiento = b.id_asiento
    JOIN pasajero p        ON p.id_pasajero = b.id_pasajero
    JOIN tipo_descuento td ON td.id_tipo_descuento = b.id_tipo_descuento
    JOIN ruta_escala re_o  ON re_o.id_ruta = c.id_ruta AND re_o.orden = b.orden_escala_origen
    JOIN terminal t_o      ON t_o.id_terminal = re_o.id_terminal
    JOIN ruta_escala re_d  ON re_d.id_ruta = c.id_ruta AND re_d.orden = b.orden_escala_destino
    JOIN terminal t_d      ON t_d.id_terminal = re_d.id_terminal
    LEFT JOIN boleto br    ON br.id_boleto = b.id_boleto_regreso`;

export async function obtenerResumen(db, idBoleto) {
  const { rows } = await db.query(`${SELECT_BOLETO} WHERE b.id_boleto = $1`, [idBoleto]);
  return rows[0] ?? null;
}

export async function listarBoletos(db, { folio, idCorrida, idPasajero }) {
  const { rows } = await db.query(`
    ${SELECT_BOLETO}
     WHERE ($1::TEXT IS NULL OR b.folio = $1)
       AND ($2::INT  IS NULL OR b.id_corrida = $2)
       AND ($3::INT  IS NULL OR b.id_pasajero = $3)
     ORDER BY b.id_boleto DESC
     LIMIT 200`, [folio ?? null, idCorrida ?? null, idPasajero ?? null]);
  return rows;
}

export async function listarPagos(db, idBoleto) {
  const { rows } = await db.query(`
    SELECT id_pago, tipo, metodo, monto, referencia, fecha_pago
      FROM pago WHERE id_boleto = $1 ORDER BY id_pago`, [idBoleto]);
  return rows;
}

export async function listarEquipaje(db, idBoleto) {
  const { rows } = await db.query(`
    SELECT id_equipaje, codigo_talon, descripcion, peso_kg, estado, validado_por_talon, fecha_entrega
      FROM equipaje WHERE id_boleto = $1 ORDER BY id_equipaje`, [idBoleto]);
  return rows;
}

export async function historial(db, idBoleto) {
  const { rows } = await db.query(`
    SELECT h.id_historial, h.tipo_cambio, h.fecha_cambio, h.observacion,
           h.id_corrida_ant, h.id_corrida_nuevo,
           a_ant.numero AS asiento_ant, a_nuevo.numero AS asiento_nuevo,
           h.origen_ant, h.origen_nuevo, h.destino_ant, h.destino_nuevo,
           h.estado_ant, h.estado_nuevo
      FROM historial_boleto h
      LEFT JOIN asiento a_ant   ON a_ant.id_asiento = h.id_asiento_ant
      LEFT JOIN asiento a_nuevo ON a_nuevo.id_asiento = h.id_asiento_nuevo
     WHERE h.id_boleto = $1
     ORDER BY h.id_historial`, [idBoleto]);
  return rows;
}
