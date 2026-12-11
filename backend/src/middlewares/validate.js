import { z } from 'zod';
import { ValidationError } from '../utils/errores.js';

// Mensajes de zod en español
z.config(z.locales.es());

/**
 * Valida `params`, `query` y `body` con esquemas de zod.
 *
 * Si todo es válido deja los datos ya convertidos en `req.validado`
 * (p. ej. req.validado.params.id es número). Si no, responde 400 con la
 * lista de campos inválidos.
 *
 * @example
 *   router.get('/rutas/:id', validar({ params: esquemas.idParam }), controller.obtenerRuta);
 */
export const validar = (esquemasPorParte) => (req, _res, next) => {
  const validado = {};
  const detalles = [];

  for (const parte of ['params', 'query', 'body']) {
    const esquema = esquemasPorParte[parte];
    if (!esquema) continue;

    const resultado = esquema.safeParse(req[parte] ?? {});
    if (resultado.success) {
      validado[parte] = resultado.data;
    } else {
      for (const issue of resultado.error.issues) {
        detalles.push({ campo: [parte, ...issue.path].join('.'), mensaje: issue.message });
      }
    }
  }

  if (detalles.length > 0) return next(new ValidationError(detalles));

  req.validado = validado;
  next();
};

/** Esquemas reutilizables */
export const esquemas = {
  id: z.coerce.number().int().positive(),
  idParam: z.object({ id: z.coerce.number().int().positive() }),
};
