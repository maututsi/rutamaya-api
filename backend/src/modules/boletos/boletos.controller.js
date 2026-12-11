import { responder } from '../../utils/respuesta.js';
import * as service from './boletos.service.js';

export const cotizar = async (req, res) => responder(res, await service.cotizar(req.validado.query));
export const listar = async (req, res) => responder(res, await service.listarBoletos(req.validado.query));
export const obtener = async (req, res) => responder(res, await service.obtenerBoleto(req.validado.params.id));
export const historial = async (req, res) => responder(res, await service.historialBoleto(req.validado.params.id));

// E5
export const vender = async (req, res) => responder(res, await service.venderBoleto(req.validado.body), 201);

// E6
export const cambiarAsiento = async (req, res) =>
  responder(res, await service.cambiarAsiento(req.validado.params.id, req.validado.body));
