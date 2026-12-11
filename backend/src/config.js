// Configuración leída de variables de entorno.
// En Docker las pasa docker-compose.yml; en local, `npm run dev` carga backend/.env.

const entero = (valor, porDefecto) => {
  const n = Number.parseInt(valor ?? '', 10);
  return Number.isNaN(n) ? porDefecto : n;
};

export const config = {
  puerto: entero(process.env.PORT, 3000),
  corsOrigen: process.env.CORS_ORIGIN ?? '*',
  db: {
    host: process.env.PGHOST ?? 'localhost',
    port: entero(process.env.PGPORT, 5433),
    user: process.env.PGUSER ?? 'rutamaya',
    password: process.env.PGPASSWORD ?? 'rutamaya',
    database: process.env.PGDATABASE ?? 'rutamaya',
    max: entero(process.env.PG_POOL_MAX, 10),
  },
};
