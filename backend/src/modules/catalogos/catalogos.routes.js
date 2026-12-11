import { Router } from 'express';
import { z } from 'zod';
import { esquemas, validar } from '../../middlewares/validate.js';
import * as controller from './catalogos.controller.js';

const router = Router();

const filtroAndenes = z.object({ id_terminal: esquemas.id.optional() });

router.get('/terminales', controller.listarTerminales);
router.get('/rutas', controller.listarRutas);
router.get('/rutas/:id', validar({ params: esquemas.idParam }), controller.obtenerRuta);
router.get('/tipos-servicio', controller.listarTiposServicio);
router.get('/distribuciones', controller.listarDistribuciones);
router.get('/descuentos', controller.listarDescuentos);
router.get('/conductores', controller.listarConductores);
router.get('/autobuses', controller.listarAutobuses);
router.get('/andenes', validar({ query: filtroAndenes }), controller.listarAndenes);
router.get('/pasajeros', controller.listarPasajeros);

export default router;
