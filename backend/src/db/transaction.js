import { pool } from './pool.js';

/**
 * Ejecuta `fn(client)` dentro de una transacción.
 *
 * - Hace COMMIT si `fn` termina bien y devuelve su resultado.
 * - Hace ROLLBACK si `fn` lanza un error (incluido el RAISE EXCEPTION de un
 *   trigger) y vuelve a lanzar el error para que lo atienda errorHandler.
 *
 * Todas las consultas de `fn` deben usar el `client` recibido; si usan el pool
 * irían en otra conexión, fuera de la transacción.
 *
 * @example
 *   const corrida = await withTransaction(async (client) => {
 *     const { rows } = await client.query('INSERT INTO corrida ... RETURNING *', [...]);
 *     await client.query('INSERT INTO corrida_escala ...', [rows[0].id_corrida]);
 *     return rows[0];
 *   });
 */
export async function withTransaction(fn) {
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    const resultado = await fn(client);
    await client.query('COMMIT');
    return resultado;
  } catch (err) {
    await client.query('ROLLBACK').catch(() => {});
    throw err;
  } finally {
    client.release();
  }
}
