import cors from 'cors';
import express from 'express';
import { config } from './config.js';
import { errorHandler, noEncontrado } from './middlewares/errorHandler.js';
import routes from './routes.js';

export const app = express();

app.disable('x-powered-by');
app.use(cors({ origin: config.corsOrigen }));
app.use(express.json());

app.use('/api', routes);

// Lo que no coincidió con ningún endpoint, y luego el manejador central de errores
app.use(noEncontrado);
app.use(errorHandler);
