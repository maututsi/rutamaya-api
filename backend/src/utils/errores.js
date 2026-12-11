/**
 * Error de la aplicación con estado HTTP y código propios.
 * Lo lanzan los services y middlewares; errorHandler lo convierte en la
 * respuesta JSON.
 */
export class AppError extends Error {
  constructor(status, code, message, detalles) {
    super(message);
    this.name = 'AppError';
    this.status = status;
    this.code = code;
    this.detalles = detalles;
  }
}

export class NotFoundError extends AppError {
  constructor(message = 'Recurso no encontrado.') {
    super(404, 'NO_ENCONTRADO', message);
  }
}

/** 409: la operación choca con el estado actual (p. ej. cancelar una corrida ya cancelada) */
export class ConflictError extends AppError {
  constructor(code, message) {
    super(409, code, message);
  }
}

/** 422: los datos tienen buen formato pero no tienen sentido para el negocio */
export class UnprocessableError extends AppError {
  constructor(code, message) {
    super(422, code, message);
  }
}

export class ValidationError extends AppError {
  /** @param {{ campo: string, mensaje: string }[]} detalles */
  constructor(detalles) {
    super(400, 'VALIDACION', 'Los datos enviados no son válidos.', detalles);
  }
}
