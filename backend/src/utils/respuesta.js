/**
 * Respuesta exitosa con la forma única de la API: { ok: true, data }.
 * Los errores los arma errorHandler: { ok: false, error: { code, message, trigger } }.
 */
export const responder = (res, data, status = 200) => res.status(status).json({ ok: true, data });
