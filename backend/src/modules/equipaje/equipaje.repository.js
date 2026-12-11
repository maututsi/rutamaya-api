// Repository de equipaje: solo SQL. `db` es el pool o el client de una transacción.

export async function obtenerBoleto(db, idBoleto) {
  const { rows } = await db.query(`
    SELECT id_boleto, id_corrida, folio, estado FROM boleto WHERE id_boleto = $1`, [idBoleto]);
  return rows[0] ?? null;
}

export async function insertarEquipaje(db, { idBoleto, idCorrida, talon, descripcion, pesoKg, observacion }) {
  const { rows } = await db.query(`
    INSERT INTO equipaje (id_boleto, id_corrida, codigo_talon, descripcion, peso_kg, observacion_estado)
    VALUES ($1, $2, $3, $4, $5, $6)
    RETURNING id_equipaje`, [idBoleto, idCorrida, talon, descripcion, pesoKg, observacion]);
  return rows[0].id_equipaje;
}

export async function obtenerEquipaje(db, idEquipaje, { bloquear = false } = {}) {
  const { rows } = await db.query(`
    SELECT * FROM equipaje WHERE id_equipaje = $1 ${bloquear ? 'FOR UPDATE' : ''}`, [idEquipaje]);
  return rows[0] ?? null;
}

/**
 * Cambia el estado. fecha_entrega se registra al pasar a ENTREGADO.
 * La observación siempre se manda (aunque sea NULL) para que T5 no repita la anterior.
 */
export async function actualizarEstado(db, idEquipaje, { estado, validadoPorTalon, observacion }) {
  await db.query(`
    UPDATE equipaje
       SET estado             = $2::VARCHAR,
           validado_por_talon = $3,
           fecha_entrega      = CASE WHEN $2::VARCHAR = 'ENTREGADO' THEN LOCALTIMESTAMP ELSE fecha_entrega END,
           observacion_estado = $4
     WHERE id_equipaje = $1`, [idEquipaje, estado, validadoPorTalon, observacion]);
}

const SELECT_EQUIPAJE = `
  SELECT e.id_equipaje, e.codigo_talon, e.descripcion, e.peso_kg, e.estado,
         e.validado_por_talon, e.fecha_documentacion, e.fecha_entrega, e.observacion_estado,
         e.id_boleto, b.folio, b.estado AS estado_boleto,
         p.nombre || ' ' || p.apellidos AS pasajero,
         e.id_corrida, r.clave AS ruta, c.fecha_hora_salida_prog, c.estado AS estado_corrida
    FROM equipaje e
    JOIN boleto b   ON b.id_boleto = e.id_boleto
    JOIN pasajero p ON p.id_pasajero = b.id_pasajero
    JOIN corrida c  ON c.id_corrida = e.id_corrida
    JOIN ruta r     ON r.id_ruta = c.id_ruta`;

export async function obtenerDetalle(db, idEquipaje) {
  const { rows } = await db.query(`${SELECT_EQUIPAJE} WHERE e.id_equipaje = $1`, [idEquipaje]);
  return rows[0] ?? null;
}

export async function listar(db, { codigoTalon, idBoleto, idCorrida }) {
  const { rows } = await db.query(`
    ${SELECT_EQUIPAJE}
     WHERE ($1::TEXT IS NULL OR e.codigo_talon = $1)
       AND ($2::INT  IS NULL OR e.id_boleto = $2)
       AND ($3::INT  IS NULL OR e.id_corrida = $3)
     ORDER BY e.id_equipaje DESC
     LIMIT 200`, [codigoTalon ?? null, idBoleto ?? null, idCorrida ?? null]);
  return rows;
}

export async function historial(db, idEquipaje) {
  const { rows } = await db.query(`
    SELECT id_historial, estado_anterior, estado_nuevo, fecha_cambio, observacion
      FROM historial_equipaje
     WHERE id_equipaje = $1
     ORDER BY id_historial`, [idEquipaje]);
  return rows;
}
