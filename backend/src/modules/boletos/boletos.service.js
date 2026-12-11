import { pool } from '../../db/pool.js';
import { withTransaction } from '../../db/transaction.js';
import { ConflictError, NotFoundError, UnprocessableError } from '../../utils/errores.js';
import { generarFolio } from '../../utils/folios.js';
import * as repo from './boletos.repository.js';

const ACTIVOS = ['EMITIDO', 'CONFIRMADO'];

// ---------------------------------------------------------------------------
// Reglas de apoyo
// ---------------------------------------------------------------------------

/** Requisitos de cada descuento (la credencial de estudiante se revisa en taquilla) */
function validarDescuento(descuento, pasajero, conRegreso) {
  const { clave } = descuento;
  if (clave === 'MENOR' && !(pasajero.edad < 12)) {
    throw new UnprocessableError('DESCUENTO_NO_APLICA', `El descuento MENOR es para menores de 12 años; ${pasajero.pasajero} tiene ${pasajero.edad ?? 'edad desconocida'}.`);
  }
  if (clave === 'INAPAM' && !(pasajero.edad >= 60)) {
    throw new UnprocessableError('DESCUENTO_NO_APLICA', `El descuento INAPAM es para personas de 60 años o más; ${pasajero.pasajero} tiene ${pasajero.edad ?? 'edad desconocida'}.`);
  }
  if (clave === 'REDONDO' && !conRegreso) {
    throw new UnprocessableError('DESCUENTO_NO_APLICA', 'El descuento REDONDO solo aplica al vender ida y regreso juntos.');
  }
}

/** Corrida, asiento y precio de un tramo; lanza 404/422 con un mensaje claro si algo no cuadra */
async function prepararTramo(db, { id_corrida, numero_asiento, origen, destino }, etiqueta) {
  const corrida = await repo.obtenerCorrida(db, id_corrida);
  if (!corrida) throw new NotFoundError(`La corrida ${id_corrida} (${etiqueta}) no existe.`);

  if (destino > corrida.ultima_escala) {
    throw new UnprocessableError('TRAMO_INVALIDO',
      `El tramo ${origen}→${destino} (${etiqueta}) no existe: la corrida tiene escalas 1 a ${corrida.ultima_escala}.`);
  }

  const idAsiento = await repo.obtenerIdAsiento(db, corrida.id_distribucion, numero_asiento);
  if (!idAsiento) {
    throw new UnprocessableError('ASIENTO_INEXISTENTE', `El autobús de la corrida ${id_corrida} no tiene asiento ${numero_asiento}.`);
  }

  const { precio_base: precioBase, tramos } = await repo.calcularPrecio(db, id_corrida, origen, destino);
  if (tramos !== destino - origen) {
    throw new UnprocessableError('SIN_TARIFA', `Falta la tarifa de algún tramo entre ${origen} y ${destino} (${etiqueta}).`);
  }

  return { corrida, idAsiento, precioBase };
}

// ---------------------------------------------------------------------------
// E5. Vender boleto (y opcionalmente el regreso) con su pago, todo o nada
// ---------------------------------------------------------------------------
export function venderBoleto(datos) {
  const { id_pasajero, id_tipo_descuento, metodo_pago, regreso } = datos;

  return withTransaction(async (client) => {
    const pasajero = await repo.obtenerPasajero(client, id_pasajero);
    if (!pasajero) throw new NotFoundError(`El pasajero ${id_pasajero} no existe.`);
    const descuento = await repo.obtenerDescuento(client, id_tipo_descuento);
    if (!descuento) throw new NotFoundError(`El tipo de descuento ${id_tipo_descuento} no existe.`);
    validarDescuento(descuento, pasajero, Boolean(regreso));

    const tramos = [{ ...datos, etiqueta: 'ida' }];
    if (regreso) tramos.push({ ...regreso, etiqueta: 'regreso' });

    const ids = [];
    let llegadaIda = null;
    for (const tramo of tramos) {
      const { corrida, idAsiento, precioBase } = await prepararTramo(client, tramo, tramo.etiqueta);

      if (tramo.etiqueta === 'regreso' && corrida.fecha_hora_salida_prog <= llegadaIda) {
        throw new UnprocessableError('REGRESO_INVALIDO', 'La corrida de regreso debe salir después de la llegada de la ida.');
      }
      llegadaIda ??= corrida.fecha_hora_llegada_prog;

      const idBoleto = await repo.insertarBoleto(client, {   // ← dispara trg_before_boleto_traslape y trg_after_auditar_boleto
        folio: generarFolio(),
        idCorrida: tramo.id_corrida,
        idDistribucion: corrida.id_distribucion,
        idAsiento,
        idPasajero: id_pasajero,
        origen: tramo.origen,
        destino: tramo.destino,
        idTipoDescuento: id_tipo_descuento,
        precioBase,
        porcentaje: descuento.porcentaje,
      });
      await repo.insertarPago(client, { idBoleto, metodo: metodo_pago });
      ids.push(idBoleto);
    }

    if (ids.length === 2) await repo.vincularRegreso(client, ids[0], ids[1]);

    const boletos = await Promise.all(ids.map((id) => repo.obtenerResumen(client, id)));
    const totalPagado = boletos.reduce((suma, b) => suma + b.total, 0);
    return { boletos, total_pagado: Math.round(totalPagado * 100) / 100 };
  });
}

// ---------------------------------------------------------------------------
// E6. Cambiar asiento (T2 valida la disponibilidad; T6 lo registra en el historial)
// ---------------------------------------------------------------------------
export function cambiarAsiento(idBoleto, { numero_asiento, observacion_cambio }) {
  return withTransaction(async (client) => {
    const boleto = await repo.obtenerBoleto(client, idBoleto, { bloquear: true });
    if (!boleto) throw new NotFoundError(`El boleto ${idBoleto} no existe.`);
    if (!ACTIVOS.includes(boleto.estado)) {
      throw new ConflictError('ESTADO_INVALIDO', `El boleto ${boleto.folio} está ${boleto.estado}; solo se cambian boletos activos.`);
    }

    const idAsiento = await repo.obtenerIdAsiento(client, boleto.id_distribucion, numero_asiento);
    if (!idAsiento) {
      throw new UnprocessableError('ASIENTO_INEXISTENTE', `El autobús de la corrida ${boleto.id_corrida} no tiene asiento ${numero_asiento}.`);
    }
    if (idAsiento === boleto.id_asiento) {
      throw new UnprocessableError('SIN_CAMBIOS', `El boleto ${boleto.folio} ya tiene el asiento ${numero_asiento}.`);
    }

    await repo.actualizarAsiento(client, idBoleto, idAsiento, observacion_cambio);   // ← dispara T2 y T6
    const [resumen, historial] = await Promise.all([
      repo.obtenerResumen(client, idBoleto),
      repo.historial(client, idBoleto),
    ]);
    return { ...resumen, ultimo_cambio: historial.at(-1) };
  });
}

// ---------------------------------------------------------------------------
// Consultas
// ---------------------------------------------------------------------------

/** Precio de un tramo con descuento, para mostrarlo antes de vender */
export async function cotizar({ id_corrida, origen, destino, id_tipo_descuento }) {
  if (origen >= destino) throw new UnprocessableError('TRAMO_INVALIDO', 'El destino debe ser posterior al origen.');
  const { precioBase } = await prepararTramo(pool, { id_corrida, numero_asiento: 1, origen, destino }, 'cotización');

  let porcentaje = 0;
  if (id_tipo_descuento) {
    const descuento = await repo.obtenerDescuento(pool, id_tipo_descuento);
    if (!descuento) throw new NotFoundError(`El tipo de descuento ${id_tipo_descuento} no existe.`);
    porcentaje = descuento.porcentaje;
  }
  const montoDescuento = Math.round(precioBase * porcentaje) / 100;
  return {
    id_corrida, origen, destino,
    precio_base: precioBase,
    porcentaje_descuento: porcentaje,
    monto_descuento: montoDescuento,
    total: Math.round((precioBase - montoDescuento) * 100) / 100,
  };
}

export const listarBoletos = (filtros) => repo.listarBoletos(pool, filtros);

export async function obtenerBoleto(idBoleto) {
  const boleto = await repo.obtenerResumen(pool, idBoleto);
  if (!boleto) throw new NotFoundError(`El boleto ${idBoleto} no existe.`);
  const [pagos, equipaje] = await Promise.all([repo.listarPagos(pool, idBoleto), repo.listarEquipaje(pool, idBoleto)]);
  return { ...boleto, pagos, equipaje };
}

export async function historialBoleto(idBoleto) {
  const boleto = await repo.obtenerBoleto(pool, idBoleto);
  if (!boleto) throw new NotFoundError(`El boleto ${idBoleto} no existe.`);
  return repo.historial(pool, idBoleto);
}
