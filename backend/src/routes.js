import { Router } from 'express';
import catalogosRoutes from './modules/catalogos/catalogos.routes.js';
import saludRoutes from './modules/salud/salud.routes.js';

// Todas las rutas cuelgan de /api (ver app.js).
// En la etapa 6 se agregan los módulos corridas, boletos y equipaje.
const router = Router();

router.use(saludRoutes);       // GET /api/health
router.use(catalogosRoutes);   // GET /api/terminales, /api/rutas, /api/conductores, ...

export default router;
