import { NotFoundError } from '../../utils/errores.js';
import * as repo from './catalogos.repository.js';

// Service: reglas de la aplicación. Los catálogos casi no tienen lógica;
// en los demás módulos aquí vivirán las transacciones (withTransaction).

export const listarTerminales = () => repo.listarTerminales();
export const listarRutas = () => repo.listarRutas();
export const listarTiposServicio = () => repo.listarTiposServicio();
export const listarDistribuciones = () => repo.listarDistribuciones();
export const listarDescuentos = () => repo.listarDescuentos();
export const listarConductores = () => repo.listarConductores();
export const listarAutobuses = () => repo.listarAutobuses();
export const listarAndenes = (idTerminal) => repo.listarAndenes(idTerminal);
export const listarPasajeros = () => repo.listarPasajeros();

/** Ruta con sus escalas y las tarifas por tramo de cada tipo de servicio */
export async function obtenerRuta(idRuta) {
  const ruta = await repo.obtenerRuta(idRuta);
  if (!ruta) throw new NotFoundError(`La ruta ${idRuta} no existe.`);

  const tarifas = await repo.listarTarifasDeRuta(idRuta);
  return { ...ruta, tarifas };
}
