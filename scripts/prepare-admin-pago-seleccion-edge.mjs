// Generate the private v19 Edge delta, preserving its existing authentication.
import {readFileSync,writeFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
import assert from 'node:assert/strict';
const [input,output]=process.argv.slice(2);
assert.ok(input&&output,'Pass the private v19 index.ts and an output path');
let source=readFileSync(input,'utf8').trimEnd();
assert.equal(createHash('sha256').update(source).digest('hex'),'527f0d6e85db0c93c5f9509bd1c103c869e5e91eed46106498b6e3a1231db557','Edge changed: review delta before applying');
const replace=(before,after)=>{assert.equal(source.split(before).length,2,'Expected exactly one anchor');source=source.replace(before,after)};
replace('"admin_cotizar_pago_externo","admin_registrar_pago_externo","finanzas_resumen"','"admin_cotizar_pago_externo","admin_registrar_pago_externo","admin_registrar_pago_externo_seleccion","finanzas_resumen"');
replace('rpc="goxion_admin_cotizar_pago_externo_fecha_v1";args={p_cliente_id:cliente,p_fecha_pago:data.fecha_pago};',`if(data.periodo!==undefined&&data.periodo!==null&&!first.test(String(data.periodo)))return json({ok:false,codigo:"FIN_PERIODO_NO_DISPONIBLE",error:"Selecciona un periodo abierto."},400);
          rpc="goxion_admin_cotizar_pago_externo_seleccion_v1";args={p_cliente_id:cliente,p_fecha_pago:data.fecha_pago,p_periodo:data.periodo??null};`);
replace('} else if(action==="admin_registrar_pago_externo"){',`} else if(action==="admin_registrar_pago_externo_seleccion"){
        if(!uuid.test(cliente)||!uuid.test(key)||!first.test(String(data.periodo||""))||!date.test(String(data.fecha_pago||""))||
           data.confirmado!==true||String(data.evidencia_nota||"").trim().length<8||String(data.evidencia_nota||"").trim().length>240||
           !Array.isArray(data.asignaciones)||data.asignaciones.length<1||data.asignaciones.length>100)
          return json({ok:false,codigo:"FIN_ASIGNACIONES_INVALIDAS",error:"Revisa los importes y servicios seleccionados."},400);
        rpc="goxion_admin_pago_externo_seleccion_v1";args={p_cliente_id:cliente,p_periodo:data.periodo,p_fecha_pago:data.fecha_pago,
           p_evidencia_nota:String(data.evidencia_nota).trim(),p_operation_id:key,p_confirmado:true,p_asignaciones:data.asignaciones};
      } else if(action==="admin_registrar_pago_externo"){`);
replace('FIN_PAGO_EXTERNO_DATOS_INVALIDOS:"Revisa los datos del pago y la fecha de recepción.",',`FIN_PAGO_EXTERNO_DATOS_INVALIDOS:"Revisa los datos del pago y la fecha de recepción.",
          FIN_PERIODO_NO_DISPONIBLE:"El periodo seleccionado ya no está abierto. Consulta otro periodo.",
          FIN_ASIGNACIONES_INVALIDAS:"Revisa los importes y servicios seleccionados.",
          FIN_MORA_DECISION_INVALIDA:"Revisa el importe de mora y el motivo de tu decisión.",
          FIN_MORA_DESACTUALIZADA:"La mora cambió. Vuelve a consultar antes de acreditar.",
          FIN_ABONO_MORA_REQUIERE_CONCILIACION:"Este abono mensual con mora requiere conciliación contable.",`);
writeFileSync(output,source+'\n');
console.log('Edge delta: official quote capability and audited selected payments');
