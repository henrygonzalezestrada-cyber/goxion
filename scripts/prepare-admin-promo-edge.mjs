import {readFileSync,writeFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
import assert from 'node:assert/strict';
const [input,output]=process.argv.slice(2);
assert.ok(input&&output,'Private current Edge source and output required');
let src=readFileSync(input,'utf8').trimEnd();
assert.equal(createHash('sha256').update(src).digest('hex'),'d6e65992cc1332fea068771639f68f2a6b68c9118b7f25271ea2b155e94c7a1e','Source changed; inspect before reapplying');
const anchor='    if (action === "promocion_adquirir") {';
assert.equal(src.split(anchor).length,2);
src=src.replace(anchor,anchor+`
      // New Admin selector only. Legacy acquisition callers remain unchanged.
      if(data.origen==="admin-servicios-v2"){
        const pattern=/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
        const cliente=String(data.cliente_id||""),promo=String(data.promocion_id||""),key=String(data.operation_id||"");
        const period=String(data.periodo_inicio||""),revision=data.revision;
        if(!pattern.test(cliente)||!pattern.test(promo)||!pattern.test(key)||!/^\\d{4}-(0[1-9]|1[0-2])-01$/.test(period)||!Number.isInteger(revision)||revision<1)
          return json({ok:false,codigo:"PROMO_ADMIN_DATOS_INVALIDOS",error:"Revisa cliente, oferta y periodo."},400);
        const acquired=await sb.rpc("goxion_admin_adquirir_promocion_v1",{p_cliente_id:cliente,p_promocion_id:promo,p_periodo_inicio:period,p_operation_id:key,p_revision:revision});
        if(acquired.error){
          const code=String(acquired.error.message||"");
          const errors:Record<string,string>={
            PROMO_ADMIN_DATOS_INVALIDOS:"Revisa cliente, oferta y periodo.",
            PROMO_ADMIN_CLIENTE_NO_DISPONIBLE:"El cliente requiere revisión antes de contratar.",
            PROMO_ADMIN_CLAVE_REUTILIZADA:"La operación corresponde a otra adquisición.",
            PROMO_ADMIN_PERIODO_CAMBIO:"El periodo pendiente cambió. Actualiza el expediente.",
            PROMO_ADMIN_OFERTA_CAMBIO:"La promoción fue modificada. Actualiza el catálogo.",
            PROMO_ADMIN_ACCESOS_AMBIGUOS:"Hay varios accesos de la plataforma. Concilia el destinatario antes de aplicar la oferta.",
            PROMO_ADMIN_CALENDARIO_REQUIERE_CONCILIACION:"El calendario multifecha requiere conciliación antes de contratar."
          };
          return json({ok:false,codigo:code,error:errors[code]||code||"No fue posible adquirir la promoción.",operation_id:key},409);
        }
        return json({ok:true,accion:action,operation_id:key,contrato:"goxion-financial-actions-v1",version:"1.2",resultado:{adquisicion:acquired.data}});
      }
`);
writeFileSync(output,src+'\n');
console.log('Edge delta: selector Admin guarded acquisition, existing commercial RPC preserved');
