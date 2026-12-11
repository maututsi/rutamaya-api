import { responder } from '../../utils/respuesta.js';
import * as service from './equipaje.service.js';

export const listar = async (req, res) => responder(res, await service.listarEquipaje(req.validado.query));
export const obtener = async (req, res) => responder(res, await service.obtenerEquipaje(req.validado.params.id));
export const historial = async (req, res) => responder(res, await service.historialEquipaje(req.validado.params.id));

// E7
export const documentar = async (req, res) =>
  responder(res, await service.documentarEquipaje(req.validado.params.id, req.validado.body), 201);

// E8
export const cambiarEstado = async (req, res) =>
  responder(res, await service.cambiarEstado(req.validado.params.id, req.validado.body));
