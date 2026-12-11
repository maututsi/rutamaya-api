// =====================================================================
//  RutaMaya · Pruebas de la API (E1–E8 + asignar unidad + consultas)
//
//  Requiere la API levantada:  docker compose up -d --build
//  Uso (desde backend/):       npm test
//  Otra URL:                   API_URL=http://localhost:4000/api npm test
//
//  Cada endpoint se prueba con su caso válido y con el caso que bloquea su
//  trigger (409 + nombre del trigger). Las corridas se crean 45 días adelante
//  para no tocar la operación de demo y se cancelan al final, así que la
//  prueba se puede repetir.
// =====================================================================
import assert from 'node:assert/strict';
import { after, before, describe, test } from 'node:test';

const API = process.env.API_URL ?? 'http://localhost:4000/api';

// ---------------------------------------------------------------------------
// Utilidades
// ---------------------------------------------------------------------------

async function api(metodo, ruta, cuerpo) {
  const res = await fetch(`${API}${ruta}`, {
    method: metodo,
    headers: cuerpo ? { 'Content-Type': 'application/json' } : undefined,
    body: cuerpo ? JSON.stringify(cuerpo) : undefined,
  });
  return { status: res.status, body: await res.json() };
}

const get = (ruta) => api('GET', ruta);
const post = (ruta, cuerpo) => api('POST', ruta, cuerpo);
const patch = (ruta, cuerpo) => api('PATCH', ruta, cuerpo);

/** Respuesta exitosa: devuelve data */
function ok(respuesta, status = 200) {
  assert.equal(respuesta.status, status, JSON.stringify(respuesta.body));
  assert.equal(respuesta.body.ok, true);
  return respuesta.body.data;
}

/** Bloqueo de un trigger: 409 REGLA_NEGOCIO con su nombre */
function bloqueadoPor(respuesta, trigger) {
  assert.equal(respuesta.status, 409, JSON.stringify(respuesta.body));
  assert.equal(respuesta.body.error.code, 'REGLA_NEGOCIO');
  assert.equal(respuesta.body.error.trigger, trigger);
  return respuesta.body.error.message;
}

/** Error de la aplicación (no de trigger) */
function falla(respuesta, status, code) {
  assert.equal(respuesta.status, status, JSON.stringify(respuesta.body));
  assert.equal(respuesta.body.ok, false);
  assert.equal(respuesta.body.error.code, code);
  return respuesta.body.error;
}

/** Fecha y hora local de la terminal dentro de `dias` días: AAAA-MM-DDTHH:MM */
function fecha(dias, hora) {
  const hoy = new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Merida' }).format(new Date());
  const [a, m, d] = hoy.split('-').map(Number);
  const objetivo = new Date(Date.UTC(a, m - 1, d + dias));
  return `${objetivo.toISOString().slice(0, 10)}T${hora}`;
}

// ---------------------------------------------------------------------------
// Catálogos (ids por clave natural) y corridas de prueba
// ---------------------------------------------------------------------------

const cat = {};
const corridasCreadas = [];
const C = {};   // C.c1, C.c2, ... ids de corridas
const B = {};   // boletos creados

async function crearCorrida(clave, servicio, distribucion, salida) {
  const data = ok(await post('/corridas', {
    id_ruta: cat.ruta[clave],
    id_tipo_servicio: cat.servicio[servicio],
    id_distribucion: cat.distribucion[distribucion],
    fecha_hora_salida: salida,
  }), 201);
  corridasCreadas.push(data.id_corrida);
  return data;
}

const venta = (corrida, asiento, origen, destino, extra = {}) => ({
  id_corrida: corrida,
  numero_asiento: asiento,
  origen,
  destino,
  id_pasajero: cat.pasajero['laura.martinez@example.com'],
  id_tipo_descuento: cat.descuento.NINGUNO,
  metodo_pago: 'EFECTIVO',
  ...extra,
});

before(async () => {
  const salud = ok(await get('/health'));
  assert.equal(salud.db, 'ok');

  const indexar = (lista, clave, id) => Object.fromEntries(lista.map((x) => [x[clave], x[id]]));
  cat.ruta = indexar(ok(await get('/rutas')), 'clave', 'id_ruta');
  cat.servicio = indexar(ok(await get('/tipos-servicio')), 'nombre', 'id_tipo_servicio');
  cat.distribucion = indexar(ok(await get('/distribuciones')), 'nombre', 'id_distribucion');
  cat.descuento = indexar(ok(await get('/descuentos')), 'clave', 'id_tipo_descuento');
  cat.conductor = indexar(ok(await get('/conductores')), 'num_licencia', 'id_conductor');
  cat.autobus = indexar(ok(await get('/autobuses')), 'num_economico', 'id_autobus');
  cat.pasajero = indexar(ok(await get('/pasajeros')), 'correo', 'id_pasajero');
  cat.anden = indexar(ok(await get('/andenes')).map((a) => ({ ...a, k: `${a.clave_terminal}-${a.numero}` })), 'k', 'id_anden');
});

// Limpieza: cancelar lo creado libera autobuses, conductores y andenes para la siguiente corrida
after(async () => {
  for (const id of corridasCreadas) await patch(`/corridas/${id}/cancelar`);
});

// ---------------------------------------------------------------------------

describe('E1 · POST /api/corridas', () => {
  test('crea la corrida y su itinerario', async () => {
    const c1 = await crearCorrida('MID-PDC', 'PRIMERA_CLASE', 'Convencional 40', fecha(45, '07:00'));
    C.c1 = c1.id_corrida;
    assert.equal(c1.estado, 'PROGRAMADA');
    assert.equal(c1.fecha_hora_llegada_prog, fecha(45, '13:10:00'));
    assert.deepEqual(c1.escalas.map((e) => e.orden), [1, 2, 3, 4]);
    assert.equal(c1.escalas[0].llegada_prog, null);
    assert.equal(c1.escalas[3].salida_prog, null);

    C.c2 = (await crearCorrida('MID-PDC', 'PRIMERA_CLASE', 'Convencional 40', fecha(45, '07:10'))).id_corrida;
    C.c3 = (await crearCorrida('MID-PDC', 'PRIMERA_CLASE', 'Convencional 40', fecha(46, '07:00'))).id_corrida;
    C.c4 = (await crearCorrida('PDC-MID', 'PRIMERA_CLASE', 'Convencional 40', fecha(46, '15:00'))).id_corrida;
  });

  test('rechaza ruta inexistente, fecha pasada y formato inválido', async () => {
    const base = { id_ruta: 999, id_tipo_servicio: 1, id_distribucion: 1, fecha_hora_salida: fecha(45, '07:00') };
    falla(await post('/corridas', base), 404, 'NO_ENCONTRADO');
    falla(await post('/corridas', { ...base, id_ruta: cat.ruta['MID-PDC'], fecha_hora_salida: fecha(-1, '07:00') }), 422, 'FECHA_PASADA');
    const error = falla(await post('/corridas', { ...base, fecha_hora_salida: 'mañana' }), 400, 'VALIDACION');
    assert.equal(error.detalles[0].campo, 'body.fecha_hora_salida');
  });
});

describe('POST /api/corridas/:id/asignar-unidad (T7)', () => {
  test('bloquea un autobús en mantenimiento', async () => {
    bloqueadoPor(await post(`/corridas/${C.c1}/asignar-unidad`, { id_autobus: cat.autobus['103'] }), 'trg_before_asignar_unidad');
  });

  test('asigna el autobús 101 a C1 y el 102 a C2', async () => {
    ok(await post(`/corridas/${C.c1}/asignar-unidad`, { id_autobus: cat.autobus['101'] }), 201);
    ok(await post(`/corridas/${C.c2}/asignar-unidad`, { id_autobus: cat.autobus['102'] }), 201);
  });

  test('rechaza otra distribución y una segunda unidad sin "reemplazar"', async () => {
    falla(await post(`/corridas/${C.c1}/asignar-unidad`, { id_autobus: cat.autobus['104'] }), 422, 'DISTRIBUCION_INCOMPATIBLE');
    falla(await post(`/corridas/${C.c1}/asignar-unidad`, { id_autobus: cat.autobus['102'] }), 409, 'UNIDAD_YA_ASIGNADA');
  });

  test('reemplazo bloqueado por traslape no cambia nada (rollback)', async () => {
    bloqueadoPor(await post(`/corridas/${C.c1}/asignar-unidad`, { id_autobus: cat.autobus['102'], reemplazar: true }),
      'trg_before_asignar_unidad');
    const detalle = ok(await get(`/corridas/${C.c1}`));
    assert.deepEqual(detalle.unidades.map((u) => [u.num_economico, u.estado_asignacion]), [['101', 'ASIGNADA']]);
  });

  test('reemplazo válido deja historial REEMPLAZADA → ASIGNADA', async () => {
    ok(await post(`/corridas/${C.c3}/asignar-unidad`, { id_autobus: cat.autobus['101'] }), 201);
    const data = ok(await post(`/corridas/${C.c3}/asignar-unidad`,
      { id_autobus: cat.autobus['102'], reemplazar: true, motivo: 'Falla mecánica' }), 201);
    assert.equal(data.reemplazo_de, '101');
    const detalle = ok(await get(`/corridas/${C.c3}`));
    assert.deepEqual(detalle.unidades.map((u) => u.estado_asignacion), ['REEMPLAZADA', 'ASIGNADA']);
  });
});

describe('E3 · POST /api/corridas/:id/asignar-conductor (T3)', () => {
  test('bloquea licencia vencida e incompatible', async () => {
    bloqueadoPor(await post(`/corridas/${C.c1}/asignar-conductor`, { id_conductor: cat.conductor['LFA-100005'], rol: 'TITULAR' }),
      'trg_before_asignar_conductor');
    bloqueadoPor(await post(`/corridas/${C.c1}/asignar-conductor`, { id_conductor: cat.conductor['LFB-300001'], rol: 'TITULAR' }),
      'trg_before_asignar_conductor');
  });

  test('asigna titular y relevo', async () => {
    const titular = ok(await post(`/corridas/${C.c1}/asignar-conductor`, { id_conductor: cat.conductor['LFA-100001'], rol: 'TITULAR' }), 201);
    assert.equal(titular.conductor, 'Juan Pérez Canul');
    ok(await post(`/corridas/${C.c1}/asignar-conductor`, { id_conductor: cat.conductor['LFA-100002'], rol: 'RELEVO' }), 201);
  });

  test('rechaza un segundo titular (índice único)', async () => {
    const error = falla(await post(`/corridas/${C.c1}/asignar-conductor`, { id_conductor: cat.conductor['LFA-100003'], rol: 'TITULAR' }),
      409, 'DUPLICADO');
    assert.equal(error.restriccion, 'ux_rol_activo_por_corrida');
  });

  test('bloquea al titular de C1 en C2, que traslapa', async () => {
    const mensaje = bloqueadoPor(await post(`/corridas/${C.c2}/asignar-conductor`, { id_conductor: cat.conductor['LFA-100001'], rol: 'TITULAR' }),
      'trg_before_asignar_conductor');
    assert.match(mensaje, /traslapado/);
  });
});

describe('E4 · POST /api/corridas/:id/asignar-anden (T4)', () => {
  test('asigna MID-1 (cupo 1) a la salida de C1 con ventana de 20 min', async () => {
    const data = ok(await post(`/corridas/${C.c1}/asignar-anden`,
      { orden_escala: 1, id_anden: cat.anden['MID-1'], tipo_movimiento: 'SALIDA' }), 201);
    assert.equal(data.hora_inicio_prog, fecha(45, '06:40:00'));
    assert.equal(data.hora_fin_prog, fecha(45, '07:00:00'));
  });

  test('bloquea cupo lleno y tipo de andén incorrecto', async () => {
    bloqueadoPor(await post(`/corridas/${C.c2}/asignar-anden`,
      { orden_escala: 1, id_anden: cat.anden['MID-1'], tipo_movimiento: 'SALIDA' }), 'trg_before_asignar_anden');
    bloqueadoPor(await post(`/corridas/${C.c2}/asignar-anden`,
      { orden_escala: 1, id_anden: cat.anden['MID-3'], tipo_movimiento: 'SALIDA' }), 'trg_before_asignar_anden');
  });

  test('rechaza SALIDA en el destino final', async () => {
    falla(await post(`/corridas/${C.c2}/asignar-anden`,
      { orden_escala: 4, id_anden: cat.anden['PDC-1'], tipo_movimiento: 'SALIDA' }), 422, 'SIN_SALIDA');
  });

  test('asigna MID-2 (cupo 2) a C2', async () => {
    ok(await post(`/corridas/${C.c2}/asignar-anden`,
      { orden_escala: 1, id_anden: cat.anden['MID-2'], tipo_movimiento: 'SALIDA' }), 201);
  });
});

describe('E5 · POST /api/boletos (T2)', () => {
  test('vende el asiento 1 en 1→2 y 2→4 de la misma corrida', async () => {
    const v1 = ok(await post('/boletos', venta(C.c1, 1, 1, 2)), 201);
    B.b12 = v1.boletos[0];
    assert.match(B.b12.folio, /^RM-\d{6}-[2-9A-Z]{6}$/);
    assert.equal(B.b12.total, 234);
    assert.equal(B.b12.estado, 'CONFIRMADO');
    B.b24 = ok(await post('/boletos', venta(C.c1, 1, 2, 4)), 201).boletos[0];
  });

  test('bloquea el asiento 1 en 1→3', async () => {
    bloqueadoPor(await post('/boletos', venta(C.c1, 1, 1, 3)), 'trg_before_boleto_traslape');
  });

  test('la cotización coincide con el total vendido', async () => {
    const cot = ok(await get(`/boletos/cotizacion?id_corrida=${C.c1}&origen=1&destino=4&id_tipo_descuento=${cat.descuento.MENOR}`));
    const vendido = ok(await post('/boletos', venta(C.c1, 4, 1, 4, {
      id_pasajero: cat.pasajero['mateo.novelo@example.com'], id_tipo_descuento: cat.descuento.MENOR,
    })), 201).boletos[0];
    assert.equal(vendido.total, cot.total);
    assert.equal(vendido.total, 305.5);
  });

  test('rechaza descuento que no aplica y asiento inexistente', async () => {
    falla(await post('/boletos', venta(C.c1, 5, 1, 4, { id_tipo_descuento: cat.descuento.MENOR })), 422, 'DESCUENTO_NO_APLICA');
    falla(await post('/boletos', venta(C.c1, 99, 1, 4)), 422, 'ASIENTO_INEXISTENTE');
    falla(await post('/boletos', venta(C.c1, 5, 3, 2)), 400, 'VALIDACION');
  });

  test('viaje redondo: ida y regreso vinculados con su pago', async () => {
    const data = ok(await post('/boletos', venta(C.c1, 10, 1, 4, {
      id_tipo_descuento: cat.descuento.REDONDO,
      regreso: { id_corrida: C.c4, numero_asiento: 10, origen: 1, destino: 4 },
    })), 201);
    const [ida, regreso] = data.boletos;
    assert.equal(ida.id_boleto_regreso, regreso.id_boleto);
    assert.equal(data.total_pagado, 1099.8);
    const detalle = ok(await get(`/boletos/${ida.id_boleto}`));
    assert.equal(detalle.pagos.length, 1);
  });

  test('si el regreso se bloquea, la ida tampoco se vende (rollback)', async () => {
    ok(await post('/boletos', venta(C.c4, 5, 1, 4)), 201);
    bloqueadoPor(await post('/boletos', venta(C.c1, 11, 1, 4, {
      id_tipo_descuento: cat.descuento.REDONDO,
      regreso: { id_corrida: C.c4, numero_asiento: 5, origen: 1, destino: 4 },
    })), 'trg_before_boleto_traslape');
    const mapa = ok(await get(`/corridas/${C.c1}/asientos?origen=1&destino=4`));
    assert.equal(mapa.asientos.find((a) => a.numero === 11).disponible, true);
  });

  test('el mapa de asientos refleja la ocupación por tramo', async () => {
    const mapa = ok(await get(`/corridas/${C.c1}/asientos?origen=1&destino=2`));
    const a1 = mapa.asientos.find((a) => a.numero === 1);
    assert.equal(a1.disponible, false);
    assert.equal(a1.ocupado_en.length, 2);
    const tramo34 = ok(await get(`/corridas/${C.c1}/asientos?origen=3&destino=4`));
    assert.equal(tramo34.asientos.find((a) => a.numero === 1).disponible, false);
  });
});

describe('E6 · PATCH /api/boletos/:id/cambiar-asiento (T2 + T6)', () => {
  test('cambia de asiento y queda en el historial con el motivo', async () => {
    const data = ok(await patch(`/boletos/${B.b12.id_boleto}/cambiar-asiento`,
      { numero_asiento: 2, observacion_cambio: 'El pasajero pidió otro lugar' }));
    assert.equal(data.asiento, 2);
    assert.equal(data.ultimo_cambio.tipo_cambio, 'CAMBIO_ASIENTO');
    assert.equal(data.ultimo_cambio.observacion, 'El pasajero pidió otro lugar');
  });

  test('bloquea el cambio a un asiento ocupado en el tramo', async () => {
    bloqueadoPor(await patch(`/boletos/${B.b24.id_boleto}/cambiar-asiento`, { numero_asiento: 10 }), 'trg_before_boleto_traslape');
  });

  test('el historial no registra el cambio rechazado', async () => {
    const historial = ok(await get(`/boletos/${B.b24.id_boleto}/historial`));
    assert.deepEqual(historial.map((h) => h.tipo_cambio), ['EMISION']);
  });
});

describe('E7 · POST /api/boletos/:id/equipaje y E8 · PATCH /api/equipaje/:id/estado (T5)', () => {
  test('documenta una pieza con talón generado', async () => {
    const pieza = ok(await post(`/boletos/${B.b24.id_boleto}/equipaje`, { descripcion: 'Maleta azul', peso_kg: 18.5 }), 201);
    B.pieza = pieza;
    assert.match(pieza.codigo_talon, /^TL-\d{6}-[2-9A-Z]{6}$/);
    assert.deepEqual(pieza.historial.map((h) => h.estado_nuevo), ['DOCUMENTADO']);
  });

  test('rechaza peso fuera de rango', async () => {
    falla(await post(`/boletos/${B.b24.id_boleto}/equipaje`, { descripcion: 'Baúl', peso_kg: 60 }), 400, 'VALIDACION');
  });

  test('rechaza saltarse estados', async () => {
    falla(await patch(`/equipaje/${B.pieza.id_equipaje}/estado`, { estado: 'ENTREGADO' }), 422, 'TRANSICION_INVALIDA');
  });

  test('EN_TRANSITO → DESCARGADO', async () => {
    ok(await patch(`/equipaje/${B.pieza.id_equipaje}/estado`, { estado: 'EN_TRANSITO', observacion_estado: 'Cargada en bodega' }));
    ok(await patch(`/equipaje/${B.pieza.id_equipaje}/estado`, { estado: 'DESCARGADO' }));
  });

  test('ENTREGADO sin talón lo bloquea el trigger; con talón equivocado, la API', async () => {
    bloqueadoPor(await patch(`/equipaje/${B.pieza.id_equipaje}/estado`, { estado: 'ENTREGADO' }), 'trg_after_update_equipaje');
    falla(await patch(`/equipaje/${B.pieza.id_equipaje}/estado`, { estado: 'ENTREGADO', codigo_talon: 'TL-000000-XXXXXX' }),
      422, 'TALON_NO_COINCIDE');
  });

  test('ENTREGADO con el talón correcto registra fecha e historial completo', async () => {
    const data = ok(await patch(`/equipaje/${B.pieza.id_equipaje}/estado`,
      { estado: 'ENTREGADO', codigo_talon: B.pieza.codigo_talon }));
    assert.equal(data.validado_por_talon, true);
    assert.notEqual(data.fecha_entrega, null);
    assert.deepEqual(data.historial.map((h) => h.estado_nuevo), ['DOCUMENTADO', 'EN_TRANSITO', 'DESCARGADO', 'ENTREGADO']);
    assert.equal(data.historial[1].observacion, 'Cargada en bodega');
  });
});

describe('E2 · PATCH /api/corridas/:id/cancelar (T1)', () => {
  test('cancela C1 y devuelve la cascada', async () => {
    ok(await post(`/boletos/${B.b12.id_boleto}/equipaje`, { descripcion: 'Mochila', peso_kg: 6 }), 201);

    const { corrida, cascada } = ok(await patch(`/corridas/${C.c1}/cancelar`));
    assert.equal(corrida.estado, 'CANCELADA');
    assert.equal(cascada.boletos_cancelados.length, 4);
    assert.ok(cascada.boletos_cancelados.every((b) => b.estado === 'CANCELADO' && b.fecha_cancelacion));
    assert.deepEqual(cascada.conductores_liberados.map((c) => c.estado_asignacion), ['LIBERADO', 'LIBERADO']);
    assert.equal(cascada.unidades_liberadas[0].num_economico, '101');
    assert.equal(cascada.andenes_cancelados[0].anden, 'MID-1');
    assert.deepEqual(cascada.equipaje_pendiente_devolucion.map((e) => e.estado), ['DEVOLUCION_PENDIENTE']);
  });

  test('no se cancela dos veces ni se vende en una corrida cancelada', async () => {
    falla(await patch(`/corridas/${C.c1}/cancelar`), 409, 'YA_CANCELADA');
    bloqueadoPor(await post('/boletos', venta(C.c1, 20, 1, 2)), 'trg_before_boleto_traslape');
  });

  test('los recursos liberados se pueden usar en C2', async () => {
    ok(await post(`/corridas/${C.c2}/asignar-conductor`, { id_conductor: cat.conductor['LFA-100001'], rol: 'TITULAR' }), 201);
  });
});

describe('Consultas', () => {
  test('GET /api/corridas filtra por estado y fecha', async () => {
    const lista = ok(await get(`/corridas?estado=CANCELADA&desde=${fecha(45, '').slice(0, 10)}&hasta=${fecha(45, '').slice(0, 10)}`));
    assert.ok(lista.some((c) => c.id_corrida === C.c1));
    assert.ok(lista.every((c) => c.estado === 'CANCELADA'));
  });

  test('GET /api/boletos?folio= y GET /api/equipaje?codigo_talon=', async () => {
    const [boleto] = ok(await get(`/boletos?folio=${B.b24.folio}`));
    assert.equal(boleto.id_boleto, B.b24.id_boleto);
    const [pieza] = ok(await get(`/equipaje?codigo_talon=${B.pieza.codigo_talon}`));
    assert.equal(pieza.estado, 'ENTREGADO');
  });

  test('404 para registros inexistentes', async () => {
    falla(await get('/corridas/999999'), 404, 'NO_ENCONTRADO');
    falla(await get('/boletos/999999'), 404, 'NO_ENCONTRADO');
    falla(await get('/equipaje/999999'), 404, 'NO_ENCONTRADO');
  });
});
