import { Router } from 'express';
import { z } from 'zod';
import { esquemas, validar } from '../../middlewares/validate.js';
import * as controller from './equipaje.controller.js';

const router = Router();

// ---- Esquemas ----
const nuevaPieza = z.object({
  descripcion: z.string().trim().min(3).max(200),
  peso_kg: z.number().positive().max(50),
  observacion_estado: esquemas.observacion,
});

const cambioEstado = z.object({
  estado: z.enum(['EN_TRANSITO', 'DESCARGADO', 'ENTREGADO', 'DEVOLUCION_PENDIENTE', 'DEVUELTO']),
  codigo_talon: z.string().trim().min(1).optional(),
  observacion_estado: esquemas.observacion,
});

const filtros = z.object({
  codigo_talon: z.string().trim().min(1).optional(),
  id_boleto: esquemas.id.optional(),
  id_corrida: esquemas.id.optional(),
}).transform(({ codigo_talon, id_boleto, id_corrida }) => ({ codigoTalon: codigo_talon, idBoleto: id_boleto, idCorrida: id_corrida }));

// ---- Consultas ----
router.get('/equipaje', validar({ query: filtros }), controller.listar);
router.get('/equipaje/:id', validar({ params: esquemas.idParam }), controller.obtener);
router.get('/equipaje/:id/historial', validar({ params: esquemas.idParam }), controller.historial);

// ---- Operaciones ----
router.post('/boletos/:id/equipaje', validar({ params: esquemas.idParam, body: nuevaPieza }), controller.documentar);     // E7
router.patch('/equipaje/:id/estado', validar({ params: esquemas.idParam, body: cambioEstado }), controller.cambiarEstado); // E8

export default router;
