import pg from 'pg';
import { config } from '../config.js';

const { Pool, types } = pg;

// --- Conversión de tipos de Postgres a JSON -------------------------------
// NUMERIC (1700) llega como texto para no perder precisión; aquí los montos
// y pesos caben sin problema en un número de JavaScript.
types.setTypeParser(1700, (valor) => Number.parseFloat(valor));

// TIMESTAMP sin zona (1114) y DATE (1082) se devuelven tal cual vienen de la
// BD ("2026-12-12T07:00:00", "2026-12-12"). Si se convirtieran a Date, Node
// les aplicaría su zona horaria y al serializarlos cambiaría la hora.
types.setTypeParser(1114, (valor) => valor.replace(' ', 'T'));
types.setTypeParser(1082, (valor) => valor);

// --- Pool de conexiones ---------------------------------------------------
export const pool = new Pool(config.db);

pool.on('error', (err) => {
  // Error en una conexión inactiva (p. ej. la BD se reinició). El pool la descarta.
  console.error('[pg] Error en una conexión inactiva:', err.message);
});

/**
 * Ejecuta una consulta parametrizada con una conexión del pool.
 * Para varias sentencias en la misma transacción usa withTransaction().
 */
export const query = (texto, parametros = []) => pool.query(texto, parametros);
