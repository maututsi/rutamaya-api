import { responder } from '../../utils/respuesta.js';
import * as service from './catalogos.service.js';

// Controller: toma los datos ya validados de req.validado, llama al service
// y responde. Express 5 pasa a errorHandler cualquier error de una función async.

export const listarTerminales = async (_req, res) => responder(res, await service.listarTerminales());
export const listarRutas = async (_req, res) => responder(res, await service.listarRutas());
export const listarTiposServicio = async (_req, res) => responder(res, await service.listarTiposServicio());
export const listarDistribuciones = async (_req, res) => responder(res, await service.listarDistribuciones());
export const listarDescuentos = async (_req, res) => responder(res, await service.listarDescuentos());
export const listarConductores = async (_req, res) => responder(res, await service.listarConductores());
export const listarAutobuses = async (_req, res) => responder(res, await service.listarAutobuses());
export const listarPasajeros = async (_req, res) => responder(res, await service.listarPasajeros());

export const obtenerRuta = async (req, res) => {
  const { id } = req.validado.params;
  responder(res, await service.obtenerRuta(id));
};

export const listarAndenes = async (req, res) => {
  const { id_terminal: idTerminal } = req.validado.query;
  responder(res, await service.listarAndenes(idTerminal));
};
