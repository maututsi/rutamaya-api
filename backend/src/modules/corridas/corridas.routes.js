import { Router } from 'express';
import { z } from 'zod';
import { esquemas, validar } from '../../middlewares/validate.js';
import * as controller from './corridas.controller.js';

const router = Router();

// ---- Esquemas ----
const filtros = z.object({
  estado: z.enum(['PROGRAMADA', 'EN_RUTA', 'FINALIZADA', 'CANCELADA']).optional(),
  desde: esquemas.fecha.optional(),
  hasta: esquemas.fecha.optional(),
  id_ruta: esquemas.id.optional(),
}).transform(({ id_ruta, ...resto }) => ({ ...resto, idRuta: id_ruta }));

const tramo = z.object({
  origen: esquemas.id.optional(),
  destino: esquemas.id.optional(),
});

const nuevaCorrida = z.object({
  id_ruta: esquemas.idBody,
  id_tipo_servicio: esquemas.idBody,
  id_distribucion: esquemas.idBody,
  fecha_hora_salida: esquemas.fechaHora,
});

const nuevaUnidad = z.object({
  id_autobus: esquemas.idBody,
  motivo: esquemas.observacion,
  reemplazar: z.boolean().default(false),
});

const nuevoConductor = z.object({
  id_conductor: esquemas.idBody,
  rol: z.enum(['TITULAR', 'RELEVO']),
  motivo: esquemas.observacion,
});

const nuevoAnden = z.object({
  orden_escala: esquemas.idBody,
  id_anden: esquemas.idBody,
  tipo_movimiento: z.enum(['LLEGADA', 'SALIDA']),
  minutos: z.number().int().min(5).max(120).default(20),
});

// ---- Consultas ----
router.get('/corridas', validar({ query: filtros }), controller.listar);
router.get('/corridas/:id', validar({ params: esquemas.idParam }), controller.obtener);
router.get('/corridas/:id/asientos', validar({ params: esquemas.idParam, query: tramo }), controller.asientos);

// ---- Operaciones ----
router.post('/corridas', validar({ body: nuevaCorrida }), controller.crear);                                        // E1
router.patch('/corridas/:id/cancelar', validar({ params: esquemas.idParam }), controller.cancelar);                 // E2
router.post('/corridas/:id/asignar-unidad', validar({ params: esquemas.idParam, body: nuevaUnidad }), controller.asignarUnidad);
router.post('/corridas/:id/asignar-conductor', validar({ params: esquemas.idParam, body: nuevoConductor }), controller.asignarConductor); // E3
router.post('/corridas/:id/asignar-anden', validar({ params: esquemas.idParam, body: nuevoAnden }), controller.asignarAnden);             // E4

export default router;
