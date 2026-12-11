import { app } from './app.js';
import { config } from './config.js';
import { pool } from './db/pool.js';

const servidor = app.listen(config.puerto, () => {
  console.log(`[api] Escuchando en el puerto ${config.puerto} (BD ${config.db.host}:${config.db.port}/${config.db.database})`);
});

// Cierre ordenado: docker stop manda SIGTERM; se dejan de aceptar peticiones y se cierra el pool
const cerrar = (senal) => {
  console.log(`[api] ${senal} recibido, cerrando...`);
  servidor.close(() => {
    pool.end().finally(() => process.exit(0));
  });
};

process.on('SIGTERM', () => cerrar('SIGTERM'));
process.on('SIGINT', () => cerrar('SIGINT'));
