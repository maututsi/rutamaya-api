import { responder } from '../../utils/respuesta.js';
import * as service from './corridas.service.js';

export const listar = async (req, res) => responder(res, await service.listarCorridas(req.validado.query));

export const obtener = async (req, res) => responder(res, await service.obtenerCorrida(req.validado.params.id));

export const asientos = async (req, res) =>
  responder(res, await service.asientosPorTramo(req.validado.params.id, req.validado.query));

// E1
export const crear = async (req, res) => responder(res, await service.crearCorrida(req.validado.body), 201);

// E2
export const cancelar = async (req, res) => responder(res, await service.cancelarCorrida(req.validado.params.id));

export const asignarUnidad = async (req, res) =>
  responder(res, await service.asignarUnidad(req.validado.params.id, req.validado.body), 201);

// E3
export const asignarConductor = async (req, res) =>
  responder(res, await service.asignarConductor(req.validado.params.id, req.validado.body), 201);

// E4
export const asignarAnden = async (req, res) =>
  responder(res, await service.asignarAnden(req.validado.params.id, req.validado.body), 201);
