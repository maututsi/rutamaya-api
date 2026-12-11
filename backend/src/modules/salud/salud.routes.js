import { Router } from 'express';
import { query } from '../../db/pool.js';
import { AppError } from '../../utils/errores.js';
import { responder } from '../../utils/respuesta.js';

const router = Router();

/**
 * GET /api/health — confirma que la API responde y que hay conexión con la BD.
 * Lo usan el healthcheck de Docker y el frontend.
 */
router.get('/health', async (_req, res) => {
  let bd;
  try {
    const { rows } = await query(`
      SELECT to_char(now(), 'YYYY-MM-DD"T"HH24:MI:SS') AS hora_bd,
             current_setting('TimeZone')                 AS zona_bd`);
    bd = rows[0];
  } catch (err) {
    throw new AppError(503, 'BD_NO_DISPONIBLE', `No hay conexión con la base de datos: ${err.message}`);
  }
  responder(res, { api: 'ok', db: 'ok', ...bd });
});

export default router;
