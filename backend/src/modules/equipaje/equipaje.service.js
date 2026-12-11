import { pool } from '../../db/pool.js';
import { withTransaction } from '../../db/transaction.js';
import { ConflictError, NotFoundError, UnprocessableError } from '../../utils/errores.js';
import { generarTalon } from '../../utils/folios.js';
import * as repo from './equipaje.repository.js';

/**
 * Recorrido permitido de una pieza. ENTREGADO y DEVUELTO son finales.
 * La regla del talón para ENTREGADO la aplica trg_after_update_equipaje (T5).
 */
const TRANSICIONES = {
  DOCUMENTADO: ['EN_TRANSITO', 'DEVOLUCION_PENDIENTE'],
  EN_TRANSITO: ['DESCARGADO'],
  DESCARGADO: ['ENTREGADO', 'DEVOLUCION_PENDIENTE'],
  DEVOLUCION_PENDIENTE: ['DEVUELTO'],
  ENTREGADO: [],
  DEVUELTO: [],
};

async function detalleConHistorial(db, idEquipaje) {
  const [detalle, historial] = await Promise.all([repo.obtenerDetalle(db, idEquipaje), repo.historial(db, idEquipaje)]);
  return { ...detalle, historial };
}

// ---------------------------------------------------------------------------
// E7. Documentar equipaje: genera el talón; T5 registra el DOCUMENTADO inicial
// ---------------------------------------------------------------------------
export function documentarEquipaje(idBoleto, { descripcion, peso_kg, observacion_estado }) {
  return withTransaction(async (client) => {
    const boleto = await repo.obtenerBoleto(client, idBoleto);
    if (!boleto) throw new NotFoundError(`El boleto ${idBoleto} no existe.`);
    if (!['EMITIDO', 'CONFIRMADO'].includes(boleto.estado)) {
      throw new ConflictError('ESTADO_INVALIDO', `El boleto ${boleto.folio} está ${boleto.estado}; solo se documenta equipaje de boletos activos.`);
    }

    const idEquipaje = await repo.insertarEquipaje(client, {   // ← dispara trg_after_update_equipaje (INSERT)
      idBoleto,
      idCorrida: boleto.id_corrida,
      talon: generarTalon(),
      descripcion,
      pesoKg: peso_kg,
      observacion: observacion_estado ?? 'Documentado en mostrador',
    });
    return detalleConHistorial(client, idEquipaje);
  });
}

// ---------------------------------------------------------------------------
// E8. Cambiar estado. Para entregar, el pasajero presenta su talón: si coincide
//     se marca validado_por_talon. Si se intenta ENTREGADO sin talón validado,
//     el UPDATE llega a la BD y T5 lo rechaza.
// ---------------------------------------------------------------------------
export function cambiarEstado(idEquipaje, { estado, codigo_talon, observacion_estado }) {
  return withTransaction(async (client) => {
    const pieza = await repo.obtenerEquipaje(client, idEquipaje, { bloquear: true });
    if (!pieza) throw new NotFoundError(`El equipaje ${idEquipaje} no existe.`);

    if (!TRANSICIONES[pieza.estado].includes(estado)) {
      const permitidos = TRANSICIONES[pieza.estado];
      throw new UnprocessableError('TRANSICION_INVALIDA',
        `No se puede pasar de ${pieza.estado} a ${estado}. ` +
        (permitidos.length ? `Estados permitidos: ${permitidos.join(', ')}.` : `${pieza.estado} es un estado final.`));
    }

    let validado = pieza.validado_por_talon;
    if (codigo_talon !== undefined) {
      if (codigo_talon !== pieza.codigo_talon) {
        throw new UnprocessableError('TALON_NO_COINCIDE', `El talón presentado no corresponde a la pieza ${idEquipaje}.`);
      }
      validado = true;
    }

    await repo.actualizarEstado(client, idEquipaje, {   // ← dispara trg_after_update_equipaje (UPDATE)
      estado,
      validadoPorTalon: validado,
      observacion: observacion_estado,
    });
    return detalleConHistorial(client, idEquipaje);
  });
}

// ---------------------------------------------------------------------------
// Consultas
// ---------------------------------------------------------------------------
export const listarEquipaje = (filtros) => repo.listar(pool, filtros);

export async function obtenerEquipaje(idEquipaje) {
  const detalle = await repo.obtenerDetalle(pool, idEquipaje);
  if (!detalle) throw new NotFoundError(`El equipaje ${idEquipaje} no existe.`);
  return { ...detalle, estados_siguientes: TRANSICIONES[detalle.estado] };
}

export async function historialEquipaje(idEquipaje) {
  const pieza = await repo.obtenerEquipaje(pool, idEquipaje);
  if (!pieza) throw new NotFoundError(`El equipaje ${idEquipaje} no existe.`);
  return repo.historial(pool, idEquipaje);
}
