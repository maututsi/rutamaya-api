import { query } from '../../db/pool.js';

// Repository: solo SQL. Cada función recibe datos ya validados y devuelve filas.

export async function listarTerminales() {
  const { rows } = await query(`
    SELECT id_terminal, clave, nombre, ciudad, entidad
      FROM terminal
     ORDER BY id_terminal`);
  return rows;
}

const SELECT_RUTA = `
  SELECT r.id_ruta, r.clave, r.nombre, r.activa,
         json_agg(json_build_object(
             'orden',            re.orden,
             'id_terminal',      t.id_terminal,
             'clave_terminal',   t.clave,
             'terminal',         t.nombre,
             'ciudad',           t.ciudad,
             'km_desde_origen',  re.km_desde_origen,
             'min_desde_origen', re.min_desde_origen,
             'min_parada',       re.min_parada
         ) ORDER BY re.orden) AS escalas
    FROM ruta r
    JOIN ruta_escala re ON re.id_ruta = r.id_ruta
    JOIN terminal t     ON t.id_terminal = re.id_terminal`;

export async function listarRutas() {
  const { rows } = await query(`${SELECT_RUTA} GROUP BY r.id_ruta ORDER BY r.id_ruta`);
  return rows;
}

export async function obtenerRuta(idRuta) {
  const { rows } = await query(`${SELECT_RUTA} WHERE r.id_ruta = $1 GROUP BY r.id_ruta`, [idRuta]);
  return rows[0] ?? null;
}

/** Tarifas de cada tramo consecutivo de la ruta, agrupadas por tipo de servicio */
export async function listarTarifasDeRuta(idRuta) {
  const { rows } = await query(`
    SELECT ts.id_tipo_servicio, ts.nombre AS tipo_servicio,
           json_agg(json_build_object(
               'orden_origen',  tt.orden_origen,
               'orden_destino', tt.orden_origen + 1,
               'precio',        tt.precio
           ) ORDER BY tt.orden_origen) AS tramos
      FROM tarifa_tramo tt
      JOIN tipo_servicio ts ON ts.id_tipo_servicio = tt.id_tipo_servicio
     WHERE tt.id_ruta = $1
     GROUP BY ts.id_tipo_servicio
     ORDER BY ts.id_tipo_servicio`, [idRuta]);
  return rows;
}

export async function listarTiposServicio() {
  const { rows } = await query(`
    SELECT id_tipo_servicio, nombre
      FROM tipo_servicio
     ORDER BY id_tipo_servicio`);
  return rows;
}

export async function listarDistribuciones() {
  const { rows } = await query(`
    SELECT d.id_distribucion, d.nombre, d.total_asientos,
           COUNT(a.id_asiento) FILTER (WHERE a.ubicacion = 'VENTANA')::INT AS ventanas
      FROM distribucion_asientos d
      LEFT JOIN asiento a ON a.id_distribucion = d.id_distribucion
     GROUP BY d.id_distribucion
     ORDER BY d.id_distribucion`);
  return rows;
}

export async function listarDescuentos() {
  const { rows } = await query(`
    SELECT id_tipo_descuento, clave, descripcion, porcentaje
      FROM tipo_descuento
     ORDER BY id_tipo_descuento`);
  return rows;
}

export async function listarConductores() {
  const { rows } = await query(`
    SELECT c.id_conductor, c.nombre, c.apellidos, c.num_licencia,
           tl.clave AS tipo_licencia, tl.descripcion AS descripcion_licencia,
           c.fecha_vencimiento_licencia,
           c.fecha_vencimiento_licencia >= CURRENT_DATE AS licencia_vigente,
           c.activo
      FROM conductor c
      JOIN tipo_licencia tl ON tl.id_tipo_licencia = c.id_tipo_licencia
     ORDER BY c.id_conductor`);
  return rows;
}

export async function listarAutobuses() {
  const { rows } = await query(`
    SELECT a.id_autobus, a.num_economico, a.placas, a.marca, a.modelo, a.anio,
           a.id_distribucion, d.nombre AS distribucion, d.total_asientos,
           tl.clave AS licencia_requerida,
           a.estado_mantenimiento
      FROM autobus a
      JOIN distribucion_asientos d ON d.id_distribucion = a.id_distribucion
      JOIN tipo_licencia tl        ON tl.id_tipo_licencia = a.id_tipo_licencia_requerida
     ORDER BY a.id_autobus`);
  return rows;
}

/** @param {number | undefined} idTerminal filtro opcional */
export async function listarAndenes(idTerminal) {
  const { rows } = await query(`
    SELECT an.id_anden, an.id_terminal, t.clave AS clave_terminal, t.nombre AS terminal,
           an.numero, an.tipo_operacion, an.cupo_maximo
      FROM anden an
      JOIN terminal t ON t.id_terminal = an.id_terminal
     WHERE $1::INT IS NULL OR an.id_terminal = $1
     ORDER BY an.id_terminal, an.numero`, [idTerminal ?? null]);
  return rows;
}

export async function listarPasajeros() {
  const { rows } = await query(`
    SELECT id_pasajero, nombre, apellidos, fecha_nacimiento,
           EXTRACT(YEAR FROM age(fecha_nacimiento))::INT AS edad,
           telefono, correo
      FROM pasajero
     ORDER BY id_pasajero`);
  return rows;
}
