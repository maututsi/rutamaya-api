import { pool } from '../../db/pool.js';
import { withTransaction } from '../../db/transaction.js';
import { ConflictError, NotFoundError, UnprocessableError } from '../../utils/errores.js';
import * as repo from './corridas.repository.js';

// Service de corridas: reglas de la aplicación y transacciones.
// Las reglas de negocio fuertes (traslapes, licencias, cupos, cascada) viven en
// los triggers; aquí se validan los datos que el trigger no podría explicar bien
// y se arma la respuesta.

const exigirCorrida = async (db, idCorrida, opciones) => {
  const corrida = await repo.obtenerCorrida(db, idCorrida, opciones);
  if (!corrida) throw new NotFoundError(`La corrida ${idCorrida} no existe.`);
  return corrida;
};

// ---------------------------------------------------------------------------
// E1. Crear corrida y su itinerario en una sola transacción
// ---------------------------------------------------------------------------
export function crearCorrida({ id_ruta, id_tipo_servicio, id_distribucion, fecha_hora_salida }) {
  return withTransaction(async (client) => {
    const ruta = await repo.obtenerRutaConDuracion(client, id_ruta);
    if (!ruta) throw new NotFoundError(`La ruta ${id_ruta} no existe.`);
    if (!ruta.activa) throw new UnprocessableError('RUTA_INACTIVA', `La ruta ${ruta.clave} está inactiva.`);

    if (!(await repo.rutaTieneTarifas(client, id_ruta, id_tipo_servicio))) {
      throw new UnprocessableError('SIN_TARIFA', `La ruta ${ruta.clave} no tiene tarifas para ese tipo de servicio.`);
    }
    if (!(await repo.fechaEsFutura(client, fecha_hora_salida))) {
      throw new UnprocessableError('FECHA_PASADA', 'La salida programada debe ser posterior a la fecha y hora actuales.');
    }

    const corrida = await repo.insertarCorrida(client, {
      idRuta: id_ruta,
      idTipoServicio: id_tipo_servicio,
      idDistribucion: id_distribucion,
      salida: fecha_hora_salida,
      duracionMin: ruta.duracion_min,
    });
    const escalas = await repo.generarItinerario(client, corrida.id_corrida);
    return { ...corrida, ruta: ruta.clave, escalas };
  });
}

// ---------------------------------------------------------------------------
// E2. Cancelar corrida: T1 hace la cascada; aquí se devuelve lo que cambió
// ---------------------------------------------------------------------------
export function cancelarCorrida(idCorrida) {
  return withTransaction(async (client) => {
    const corrida = await exigirCorrida(client, idCorrida, { bloquear: true });
    if (corrida.estado === 'CANCELADA') {
      throw new ConflictError('YA_CANCELADA', `La corrida ${idCorrida} ya está cancelada.`);
    }
    if (corrida.estado === 'FINALIZADA') {
      throw new ConflictError('ESTADO_INVALIDO', `La corrida ${idCorrida} ya finalizó y no se puede cancelar.`);
    }

    const afectados = await repo.recursosActivos(client, idCorrida);
    const cancelada = await repo.marcarCancelada(client, idCorrida);   // ← dispara trg_after_cancelar_corrida
    const cascada = await repo.resumenCascada(client, afectados);

    return { corrida: cancelada, cascada };
  });
}

// ---------------------------------------------------------------------------
// Asignar unidad (autobús). Con `reemplazar` marca la actual como REEMPLAZADA
// en la misma transacción: si T7 rechaza el nuevo autobús, nada cambia.
// ---------------------------------------------------------------------------
export function asignarUnidad(idCorrida, { id_autobus, motivo, reemplazar }) {
  return withTransaction(async (client) => {
    const corrida = await exigirCorrida(client, idCorrida, { bloquear: true });
    const autobus = await repo.obtenerAutobus(client, id_autobus);
    if (!autobus) throw new NotFoundError(`El autobús ${id_autobus} no existe.`);

    if (autobus.id_distribucion !== corrida.id_distribucion) {
      throw new UnprocessableError('DISTRIBUCION_INCOMPATIBLE',
        `El autobús ${autobus.num_economico} tiene otra distribución de asientos que la corrida ${idCorrida}.`);
    }

    const actual = await repo.obtenerUnidadActiva(client, idCorrida);
    if (actual && actual.id_autobus === id_autobus) {
      throw new ConflictError('SIN_CAMBIOS', `El autobús ${autobus.num_economico} ya está asignado a la corrida ${idCorrida}.`);
    }
    if (actual && !reemplazar) {
      throw new ConflictError('UNIDAD_YA_ASIGNADA',
        `La corrida ${idCorrida} ya tiene el autobús ${actual.num_economico}. Envíe "reemplazar": true para cambiarlo.`);
    }
    if (actual) {
      await repo.marcarUnidadReemplazada(client, actual.id_asignacion_unidad, motivo ?? 'Reemplazo de unidad');
    }

    const asignacion = await repo.insertarAsignacionUnidad(client, {   // ← dispara trg_before_asignar_unidad
      idCorrida,
      idAutobus: id_autobus,
      idDistribucion: autobus.id_distribucion,
      motivo,
    });
    return { ...asignacion, num_economico: autobus.num_economico, reemplazo_de: actual?.num_economico ?? null };
  });
}

// ---------------------------------------------------------------------------
// E3. Asignar conductor (titular o relevo)
// ---------------------------------------------------------------------------
export async function asignarConductor(idCorrida, { id_conductor, rol, motivo }) {
  await exigirCorrida(pool, idCorrida);
  return repo.insertarAsignacionConductor(pool, {   // ← dispara trg_before_asignar_conductor
    idCorrida,
    idConductor: id_conductor,
    rol,
    motivo,
  });
}

// ---------------------------------------------------------------------------
// E4. Asignar andén a una escala. La ventana se calcula con el itinerario:
//     SALIDA = los `minutos` previos a la salida; LLEGADA = los `minutos` posteriores a la llegada.
// ---------------------------------------------------------------------------
export async function asignarAnden(idCorrida, { orden_escala, id_anden, tipo_movimiento, minutos }) {
  await exigirCorrida(pool, idCorrida);

  const escala = await repo.obtenerEscala(pool, idCorrida, orden_escala);
  if (!escala) {
    throw new UnprocessableError('ESCALA_INEXISTENTE', `La corrida ${idCorrida} no tiene escala ${orden_escala}.`);
  }
  if (tipo_movimiento === 'SALIDA' && !escala.salida_prog) {
    throw new UnprocessableError('SIN_SALIDA', `La escala ${orden_escala} (${escala.clave_terminal}) es el destino final: no tiene salida.`);
  }
  if (tipo_movimiento === 'LLEGADA' && !escala.llegada_prog) {
    throw new UnprocessableError('SIN_LLEGADA', `La escala ${orden_escala} (${escala.clave_terminal}) es el origen: no tiene llegada.`);
  }

  return repo.insertarAsignacionAnden(pool, {   // ← dispara trg_before_asignar_anden
    idCorrida,
    orden: orden_escala,
    idAnden: id_anden,
    tipoMovimiento: tipo_movimiento,
    minutos,
  });
}

// ---------------------------------------------------------------------------
// Consultas
// ---------------------------------------------------------------------------
export const listarCorridas = (filtros) => repo.listarCorridas(pool, filtros);

export async function obtenerCorrida(idCorrida) {
  const detalle = await repo.obtenerDetalleCorrida(pool, idCorrida);
  if (!detalle) throw new NotFoundError(`La corrida ${idCorrida} no existe.`);
  return detalle;
}

/** Mapa de asientos para un tramo; sin tramo usa el recorrido completo */
export async function asientosPorTramo(idCorrida, { origen, destino }) {
  const corrida = await exigirCorrida(pool, idCorrida);
  const o = origen ?? 1;
  const d = destino ?? corrida.ultima_escala;

  if (o >= d || d > corrida.ultima_escala) {
    throw new UnprocessableError('TRAMO_INVALIDO',
      `El tramo ${o}→${d} no es válido: la corrida tiene escalas 1 a ${corrida.ultima_escala}.`);
  }

  const asientos = await repo.asientosPorTramo(pool, idCorrida, o, d);
  return {
    id_corrida: idCorrida,
    origen: o,
    destino: d,
    total: asientos.length,
    disponibles: asientos.filter((a) => a.disponible).length,
    asientos,
  };
}
