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

export class ValidationError extends AppError {
  /** @param {{ campo: string, mensaje: string }[]} detalles */
  constructor(detalles) {
    super(400, 'VALIDACION', 'Los datos enviados no son válidos.', detalles);
  }
}
