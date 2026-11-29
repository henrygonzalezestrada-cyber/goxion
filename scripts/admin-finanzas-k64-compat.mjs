// Reproduce the compatibility variant deployed while the old Admin is still active.
// Usage: node scripts/admin-finanzas-k64-compat.mjs > /tmp/admin-acciones-k64.ts
import { readFileSync } from 'node:fs';
const input = readFileSync(new URL('../docs/backend/legal-v2-official/admin-acciones.ts', import.meta.url), 'utf8');
const start = '      // El cambio financiero no es un campo editable.';
const end = '      const clienteId =';
const startIndex = input.indexOf(start);
const endIndex = input.indexOf(end, startIndex);
if (startIndex < 0 || input.indexOf(start, startIndex+start.length) !== -1 || endIndex < 0) throw Error('Expected compatibility block not found');
const block = input.slice(startIndex, endIndex);
if (!block.includes('FIN_ESTADO_REQUIERE_ACCION') || !block.includes('datos.estado!==undefined')) throw Error('Unexpected compatibility block');
process.stdout.write(input.slice(0,startIndex)+input.slice(endIndex));
