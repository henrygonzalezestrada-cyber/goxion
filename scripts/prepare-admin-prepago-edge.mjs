// QA candidate only. Run AFTER prepare-admin-pago-seleccion-edge.mjs on private v19.
import {readFileSync,writeFileSync} from 'node:fs';
import assert from 'node:assert/strict';
const [input,output]=process.argv.slice(2);
assert.ok(input&&output,'Private A1 Edge candidate and output required');
let source=readFileSync(input,'utf8').trimEnd();
assert.ok(source.includes('rpc="goxion_admin_pago_externo_seleccion_v1"'),'A1 capture delta missing');
const legalActions='["promocion_adquirir","promocion_asignar","beneficio_crear","pactar_fecha_pago"].includes(action)';
const acquire='if (action === "promocion_adquirir") {';
assert.equal(source.split(legalActions).length,2,'Legal guard changed');
assert.equal(source.split(acquire).length,2,'Acquisition dispatch changed');
source=source.replace(legalActions,legalActions.replace('["promocion_adquirir"', '["admin_contratar_prepago","promocion_adquirir"'));
source=source.replace(acquire,'if (action === "promocion_adquirir" || action === "admin_contratar_prepago") {');
const prepaidCode='PREPAGO_REQUIERE_ALTA_DE_PAQUETE';
const prepaidHint='Esta oferta se paga por adelantado. Ábrela en Agregar servicio y confirma la fecha de activación del servicio.';
const ordinaryErrors='PROMO_ADMIN_DATOS_INVALIDOS:"Revisa cliente, oferta y periodo.",';
const legacyError='return json({ok:false,error:acquired.error.message||"No fue posible adquirir la promoción.",operation_id:operationId},409);';
assert.equal(source.split(ordinaryErrors).length,2,'Ordinary promotion error map changed');
assert.equal(source.split(legacyError).length,2,'Legacy promotion error response changed');
source=source.replace(ordinaryErrors,ordinaryErrors+'\n            '+prepaidCode+':'+JSON.stringify(prepaidHint)+',');
source=source.replace(legacyError,'if(acquired.error.message==="'+prepaidCode+'")return json({ok:false,codigo:"'+prepaidCode+'",error:'+JSON.stringify(prepaidHint)+',operation_id:operationId},409);\n        '+legacyError);
const anchor='      if(data.origen==="admin-servicios-v2"){';
assert.equal(source.split(anchor).length,2,'Acquisition anchor changed');
assert.ok(!source.includes('goxion_admin_adquirir_prepago_v1'),'Prepago route already present');
source=source.replace(anchor,`      if(action==="admin_contratar_prepago" || data.origen==="admin-prepago-v1"){
        const pattern=/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
        const cliente=String(data.cliente_id||""),promo=String(data.promocion_id||""),key=String(data.operation_id||"");
        const fecha=String(data.fecha_contratacion||""),revision=data.revision;
        const dateValid=/^\\d{4}-\\d{2}-\\d{2}$/.test(fecha)&&Number.isFinite(Date.parse(fecha))&&new Date(fecha+"T12:00:00Z").toISOString().slice(0,10)===fecha;
        if(!pattern.test(cliente)||!pattern.test(promo)||!pattern.test(key)||!dateValid||!Number.isInteger(revision)||revision<1)
          return json({ok:false,codigo:"PREPAGO_DATOS_INVALIDOS",error:"Revisa cliente, oferta y fecha de activación del servicio."},400);
        const acquired=await sb.rpc("goxion_admin_adquirir_prepago_v1",{p_cliente_id:cliente,p_promocion_id:promo,p_fecha_contratacion:fecha,p_operation_id:key,p_revision:revision});
        if(acquired.error){
          const messages:Record<string,string>={
            PREPAGO_DATOS_INVALIDOS:"Revisa cliente, oferta y fecha de activación del servicio.",
            PREPAGO_OFERTA_DESACTUALIZADA:"La oferta cambió. Actualiza el catálogo.",
            FIN_CLIENTE_NO_HABILITADO:"El cliente requiere revisión antes de contratar.",
            FIN_CLAVE_REUTILIZADA:"La operación pertenece a otra contratación.",
            PREPAGO_ACTIVACION_PENDIENTE:"La contratación de paquetes todavía no está habilitada."
          };
          const raw=String(acquired.error.message||"");
          const known=Object.prototype.hasOwnProperty.call(messages,raw);
          return json({ok:false,codigo:known?raw:"PREPAGO_NO_CONFIRMADO",error:known?messages[raw]:"No se confirmó el paquete. Reintenta la misma operación.",operation_id:key},known?409:503);
        }
        if(acquired.data?.ok!==true||acquired.data?.modelo_cobro!=="prepago_v1"||!acquired.data?.adquisicion_id)
          return json({ok:false,codigo:"PREPAGO_NO_CONFIRMADO",error:"No se confirmó el paquete. Reintenta la misma operación.",operation_id:key},503);
        return json({ok:true,accion:action,operation_id:key,contrato:"goxion-financial-actions-v1",version:"1.3",resultado:{adquisicion:acquired.data}});
      }
`+anchor);
writeFileSync(output,source+'\n');
console.log('QA Edge delta: independent prepaid acquisition; no legacy fallback');
