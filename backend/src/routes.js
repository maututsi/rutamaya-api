import { Router } from 'express';
import boletosRoutes from './modules/boletos/boletos.routes.js';
import catalogosRoutes from './modules/catalogos/catalogos.routes.js';
import corridasRoutes from './modules/corridas/corridas.routes.js';
import equipajeRoutes from './modules/equipaje/equipaje.routes.js';
import saludRoutes from './modules/salud/salud.routes.js';

// Todas las rutas cuelgan de /api (ver app.js)
const router = Router();

router.use(saludRoutes);       // GET /api/health
router.use(catalogosRoutes);   // GET /api/terminales, /api/rutas, /api/conductores, ...
router.use(corridasRoutes);    // E1–E4 + asignar unidad + consultas de corridas
router.use(boletosRoutes);     // E5–E6 + cotización e historial
router.use(equipajeRoutes);    // E7–E8 + consultas de equipaje

export default router;
