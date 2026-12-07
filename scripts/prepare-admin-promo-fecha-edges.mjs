// Build narrowly scoped Edge deltas from exported source. Never commit live Edge source.
// Usage: node scripts/prepare-admin-promo-fecha-edges.mjs <source root> <output root>
import fs from 'node:fs';
import path from 'node:path';
const [input,output]=process.argv.slice(2);
if(!input||!output||path.resolve(input)===path.resolve(output))throw Error('Supply separate input and output directories');
function once(s,a,b){if(s.split(a).length!==2)throw Error('Unexpected Edge source: '+a.slice(0,100));return s.replace(a,()=>b)}
const dated=`      if(data.origen==="admin-servicios-fecha-v3"){
        const pattern=/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
        const cliente=String(data.cliente_id||""),promo=String(data.promocion_id||""),key=String(data.operation_id||""),fecha=String(data.fecha_contratacion||""),revision=data.revision;
        if(!pattern.test(cliente)||!pattern.test(promo)||!pattern.test(key)||!/^[0-9]{4}-[0-9]{2}-[0-9]{2}$/.test(fecha)||!Number.isInteger(revision)||revision<1||!Number.isFinite(Date.parse(fecha))||new Date(fecha+"T12:00:00Z").toISOString().slice(0,10)!==fecha)
          return json({ok:false,codigo:"PROMO_ADMIN_DATOS_INVALIDOS",error:"Revisa cliente, oferta y fecha de contratación."},400);
        const acquired=await sb.rpc("goxion_admin_adquirir_promocion_fecha_v1",{p_cliente_id:cliente,p_promocion_id:promo,p_fecha_contratacion:fecha,p_operation_id:key,p_revision:revision});
        if(acquired.error){
          const code=String(acquired.error.message||"");
          const errors:Record<string,string>={
            PROMO_ADMIN_DATOS_INVALIDOS:"Revisa cliente, oferta y fecha.",
            PROMO_ADMIN_CLIENTE_NO_DISPONIBLE:"El cliente requiere revisión antes de contratar.",
            PROMO_ADMIN_CLAVE_REUTILIZADA:"La operación corresponde a otra adquisición.",
            PROMO_ADMIN_PERIODO_CAMBIO:"El periodo pendiente requiere conciliación. Actualiza el expediente.",
            PROMO_ADMIN_OFERTA_CAMBIO:"La promoción fue modificada. Actualiza el catálogo.",
            PROMO_ADMIN_FECHA_INVALIDA:"La fecha debe estar dentro de la campaña y no ser futura.",
            PROMO_ADMIN_COBERTURA_FINALIZADA:"La cobertura de esa compra ya terminó.",
            PROMO_ADMIN_CALENDARIO_REQUIERE_CONCILIACION:"El calendario multifecha requiere conciliación antes de contratar.",
            PROMO_ADMIN_SIN_CUPO:"No hay cupo disponible para otro acceso.",
            PROMO_ADMIN_PREPAGO_REQUIERE_INTEGRACION:"Este paquete requiere el registro del pago completo y cobertura prepagada; no se cobrará por mensualidades.",
            "Sin disponibilidad para completar esta promoción":"No hay cupo disponible para otro acceso."
          };
          if(errors[code])return json({ok:false,codigo:code,error:errors[code],operation_id:key},409);
          console.error("Admin dated promotion failed",acquired.error.code);
          return json({ok:false,codigo:"PROMO_ADMIN_NO_CONFIRMADA",error:"No fue posible confirmar la promoción. Reintenta la misma operación.",operation_id:key},503);
        }
        return json({ok:true,accion:action,operation_id:key,contrato:"goxion-financial-actions-v1",version:"1.2",resultado:{adquisicion:acquired.data}});
      }
`;
function finance(s){
  s=once(s,'      if(data.origen==="admin-servicios-v2"){',dated+'      if(data.origen==="admin-servicios-v2"){');
  s=once(s,'        const acquired=await sb.rpc("goxion_admin_adquirir_promocion_v1",',`        const existing=await sb.from("promocion_adquisiciones").select("id").eq("operation_id",key).maybeSingle();
        if(existing.error)return json({ok:false,error:"No fue posible comprobar la operación anterior."},503);
        if(!existing.data)return json({ok:false,codigo:"PROMO_ADMIN_ACTUALIZAR",error:"Actualiza Admin para seleccionar la fecha de contratación."},409);
        const acquired=await sb.rpc("goxion_admin_adquirir_promocion_v1",`);
  return s;
}
function reader(s,admin){
  const a=admin?'return responder({ok:true,clientes:c.data??[],catalogo:s.data??[],cliente_servicios:cs.data??[]':'return respuesta({ok:true,cliente:clienteRes.data,servicios:serviciosRes.data??[]';
  const b=admin?'return responder({ok:true,clientes:c.data??[],catalogo:s.data??[],cliente_servicios:(cs.data??[]).map((x:any)=>({...x,promocion:promoTerms.data?.[x.id]??null}))':'return respuesta({ok:true,cliente:clienteRes.data,servicios:(serviciosRes.data??[]).map((x:any)=>({...x,promocion:promoTerms.data?.[x.id]??null}))';
  return once(s,a,'const promoTerms=await '+(admin?'sb':'supabase')+'.rpc("goxion_promociones_vigencia_contratos_v1",{p_cliente_id:'+(admin?'null':'clienteId')+'});\nif(promoTerms.error)console.error("No fue posible cargar vigencias promocionales",promoTerms.error.code);\n'+b);
}
for(const [name,fn] of [['acciones-financieras',finance],['admin-datos',s=>reader(s,true)],['mi-espacio',s=>reader(s,false)]]){
 const dir=path.join(input,name),dest=path.join(output,name);
 fs.mkdirSync(dest,{recursive:true});
 for(const file of fs.readdirSync(dir)){
  if(file==='index.ts')fs.writeFileSync(path.join(dest,file),fn(fs.readFileSync(path.join(dir,file),'utf8')));
  else fs.copyFileSync(path.join(dir,file),path.join(dest,file));
 }
}
