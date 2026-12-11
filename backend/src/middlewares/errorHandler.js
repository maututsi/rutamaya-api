import { AppError, NotFoundError } from '../utils/errores.js';

/**
 * Errores de Postgres que se traducen a una respuesta HTTP.
 * https://www.postgresql.org/docs/16/errcodes-appendix.html
 */
const ERRORES_PG = {
  // RAISE EXCEPTION de un trigger: el mensaje y el HINT (nombre del trigger) se envían tal cual
  P0001: { status: 409, code: 'REGLA_NEGOCIO' },
  23505: { status: 409, code: 'DUPLICADO', message: 'Ya existe un registro con esos datos.' },
  23503: { status: 422, code: 'REFERENCIA_INVALIDA', message: 'Alguno de los datos hace referencia a un registro que no existe.' },
  23514: { status: 400, code: 'RESTRICCION_VIOLADA', message: 'Los datos no cumplen una regla de la base de datos.' },
  23502: { status: 400, code: 'DATO_FALTANTE', message: 'Falta un dato obligatorio.' },
  '22P02': { status: 400, code: 'DATO_INVALIDO', message: 'Uno de los datos no tiene el formato correcto.' },
};

/** Mensajes más claros para las restricciones que el usuario puede provocar desde la interfaz */
const MENSAJES_RESTRICCION = {
  ux_unidad_activa_por_corrida: 'La corrida ya tiene un autobús asignado.',
  ux_rol_activo_por_corrida: 'La corrida ya tiene un conductor activo con ese rol.',
  ux_conductor_activo_por_corrida: 'El conductor ya está asignado a esta corrida.',
  boleto_folio_key: 'Se generó un folio repetido; intente de nuevo.',
  equipaje_codigo_talon_key: 'Se generó un talón repetido; intente de nuevo.',
};

const enviarError =(res, status, error) => res.status(status).json({ ok: false, error });

/** 404 para cualquier URL que no tenga endpoint */
export const noEncontrado = (req, _res, next) =>
  next(new NotFoundError(`No existe el endpoint ${req.method} ${req.originalUrl}.`));

/**
 * Manejador central de errores. Toda respuesta de error tiene la forma:
 *   { ok: false, error: { code, message, trigger, ... } }
 */
// eslint-disable-next-line no-unused-vars
export function errorHandler(err, req, res, next) {
  if (res.headersSent) return next(err);

  // Cuerpo con JSON mal formado (lo detecta express.json)
  if (err.type === 'entity.parse.failed') {
    return enviarError(res, 400, { code: 'JSON_INVALIDO', message: 'El cuerpo de la petición no es un JSON válido.', trigger: null });
  }

  // Errores propios (validación, no encontrado, reglas del service)
  if (err instanceof AppError) {
    return enviarError(res, err.status, {
      code: err.code,
      message: err.message,
      trigger: null,
      ...(err.detalles && { detalles: err.detalles }),
    });
  }

  // Errores de Postgres
  const mapeo = ERRORES_PG[err.code];
  if (mapeo) {
    if (err.code === 'P0001') {
      return enviarError(res, mapeo.status, { code: mapeo.code, message: err.message, trigger: err.hint ?? null });
    }
    return enviarError(res, mapeo.status, {
      code: mapeo.code,
      message: MENSAJES_RESTRICCION[err.constraint] ?? mapeo.message,
      trigger: null,
      restriccion: err.constraint ?? null,
      detalle: err.detail ?? err.message,
    });
  }

  // Cualquier otro error: se registra y se responde 500 sin detalles internos
  console.error(`[api] ${req.method} ${req.originalUrl}`, err);
  return enviarError(res, 500, { code: 'ERROR_INTERNO', message: 'Ocurrió un error inesperado en el servidor.', trigger: null });
}
