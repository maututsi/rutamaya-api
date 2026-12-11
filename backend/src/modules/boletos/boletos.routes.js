import { Router } from 'express';
import { z } from 'zod';
import { esquemas, validar } from '../../middlewares/validate.js';
import * as controller from './boletos.controller.js';

const router = Router();

// ---- Esquemas ----
const destinoDespuesDeOrigen = (t) => t.destino > t.origen;
const mensajeTramo = { message: 'El destino debe ser una escala posterior al origen.', path: ['destino'] };

const tramo = z.object({
  id_corrida: esquemas.idBody,
  numero_asiento: esquemas.idBody,
  origen: esquemas.idBody,
  destino: esquemas.idBody,
});

const nuevaVenta = tramo.extend({
  id_pasajero: esquemas.idBody,
  id_tipo_descuento: esquemas.idBody,
  metodo_pago: z.enum(['EFECTIVO', 'TARJETA', 'TRANSFERENCIA']),
  regreso: tramo.refine(destinoDespuesDeOrigen, mensajeTramo).optional(),
}).refine(destinoDespuesDeOrigen, mensajeTramo);

const cambioAsiento = z.object({
  numero_asiento: esquemas.idBody,
  observacion_cambio: esquemas.observacion,
});

const cotizacion = z.object({
  id_corrida: esquemas.id,
  origen: esquemas.id,
  destino: esquemas.id,
  id_tipo_descuento: esquemas.id.optional(),
});

const filtros = z.object({
  folio: z.string().trim().min(1).optional(),
  id_corrida: esquemas.id.optional(),
  id_pasajero: esquemas.id.optional(),
}).transform(({ folio, id_corrida, id_pasajero }) => ({ folio, idCorrida: id_corrida, idPasajero: id_pasajero }));

// ---- Consultas ----
router.get('/boletos/cotizacion', validar({ query: cotizacion }), controller.cotizar);
router.get('/boletos', validar({ query: filtros }), controller.listar);
router.get('/boletos/:id', validar({ params: esquemas.idParam }), controller.obtener);
router.get('/boletos/:id/historial', validar({ params: esquemas.idParam }), controller.historial);

// ---- Operaciones ----
router.post('/boletos', validar({ body: nuevaVenta }), controller.vender);                                                              // E5
router.patch('/boletos/:id/cambiar-asiento', validar({ params: esquemas.idParam, body: cambioAsiento }), controller.cambiarAsiento);   // E6

export default router;
