// Produce the exact Edge delta from its current private source. Do not copy
// the unpublished financial implementation into the public repository.
import {readFileSync,writeFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
import assert from 'node:assert/strict';
const [input,output]=process.argv.slice(2);
assert.ok(input&&output,'Pass the privately exported v17 index.ts and an output path');
let source=readFileSync(input,'utf8').trimEnd();
assert.equal(createHash('sha256').update(source).digest('hex'),'a200b3735072f75d182f7e578e1561cfdcead5a347f2f385f5df677284f0f21c','Production source changed; recheck the delta instead of overwriting');
const replace=(before,after)=>{assert.equal(source.split(before).length,2,'Expected exactly one source anchor');source=source.replace(before,after)};
replace('rpc="goxion_admin_cotizar_pago_externo_v1";args={p_cliente_id:cliente};',`if(data.fecha_pago!==undefined&&data.fecha_pago!==null){
          if(!date.test(String(data.fecha_pago)))return json({ok:false,codigo:"FIN_FECHA_PAGO_INVALIDA",error:"Selecciona una fecha real de pago válida."},400);
          rpc="goxion_admin_cotizar_pago_externo_fecha_v1";args={p_cliente_id:cliente,p_fecha_pago:data.fecha_pago};
        }else{
          rpc="goxion_admin_cotizar_pago_externo_v1";args={p_cliente_id:cliente};
        }`);
replace('FIN_PAGO_EXTERNO_DATOS_INVALIDOS:"Revisa los datos del pago y la fecha de recepción.",',`FIN_PAGO_EXTERNO_DATOS_INVALIDOS:"Revisa los datos del pago y la fecha de recepción.",
          FIN_FECHA_PAGO_INVALIDA:"Selecciona una fecha real de pago, no posterior a hoy.",
          FIN_FECHA_ANTES_PERIODO:"La fecha es anterior al periodo pendiente. Revisa el periodo del comprobante.",
          FIN_FECHA_REQUIERE_CONCILIACION:"Hubo cambios o pagos posteriores a esa fecha. Revisa el historial antes de acreditar.",`);
writeFileSync(output,source+'\n');
console.log('Edge delta: date-aware official quote; registration route and authentication preserved');
