import { randomBytes } from 'node:crypto';

// Sin 0/O ni 1/I para que el folio se pueda dictar o leer de un talón impreso
const ALFABETO = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';

const aleatorio = (largo) => Array.from(randomBytes(largo), (b) => ALFABETO[b % ALFABETO.length]).join('');

/** Fecha de hoy en la zona de la terminal, como AAMMDD */
const hoy = () =>
  new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Merida', year: '2-digit', month: '2-digit', day: '2-digit' })
    .format(new Date())
    .replaceAll('-', '');

/** Folio de boleto, p. ej. RM-261211-K3F9Q2 (el seed usa RM-DEMO-####) */
export const generarFolio = () => `RM-${hoy()}-${aleatorio(6)}`;

/** Código de talón de equipaje, p. ej. TL-261211-7WX2MP (el seed usa TL-DEMO-####) */
export const generarTalon = () => `TL-${hoy()}-${aleatorio(6)}`;
