/* GOXION F3/F4 — plan de pagos por periodo, exclusivamente lectura.
 * The quote RPC owns actual amounts; this module never authorizes a
 * transfer, report or accreditation. A missing/mismatched quote fails closed.
 * Ordinary accounts without packages retain their existing contract. */
export async function planPagoPrepago(base,clienteId,quote){
 const fail=()=>({ok:false,codigo:"ALCANCES_NO_CONCILIADOS",solo_cotizacion:true,periodos:[]});
 const integer=x=>Number.isSafeInteger(x)&&x>=0;
 const uuid=x=>typeof x==="string"&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(x);
 const day=x=>typeof x==="string"&&/^\d{4}-\d{2}-\d{2}$/.test(x)&&Number.isFinite(Date.parse(x))&&new Date(x+"T12:00:00Z").toISOString().slice(0,10)===x;
 const month=x=>day(x)?x.slice(0,7)+"-01":typeof x==="string"&&/^\d{4}-(0[1-9]|1[0-2])$/.test(x)?x+"-01":null;
 if(base?.ok!==true||base.publicable!==true||base.cliente_id!==clienteId||!uuid(clienteId)||
   !["global_legacy","obligaciones_b2"].includes(base.fuente_saldo)||
   !day(base.fecha_calculo)||!integer(base.total_pendiente_centavos)||base.pago_en_revision===true)return fail();
 const today=base.fecha_calculo,b2=base.fuente_saldo==="obligaciones_b2",groups=new Map(),seen=new Set();
 let ordinary=0,packages=0;
 function add(period,type,id,cents){
  const key=type+"|"+id;
  if(!month(period)||!uuid(id)||!integer(cents)||cents===0||seen.has(key))throw Error("scope");
  seen.add(key);const m=month(period);
  if(!groups.has(m))groups.set(m,[]);
  groups.get(m).push({origen_tipo:type,origen_id:id,monto_centavos:cents});
 }
 try{
  if(b2){
   if(!Array.isArray(base.obligaciones)||!integer(base.total_exigible_centavos)||base.total_exigible_centavos>base.total_pendiente_centavos)return fail();
   let all=0;const chargeIds=new Set();
   for(const row of base.obligaciones){
    if(!uuid(row.cargo_id)||chargeIds.has(row.cargo_id)||typeof row.pagado!=="boolean"||!integer(row.total_centavos)||!month(row.periodo)||!day(row.vence))return fail();
    chargeIds.add(row.cargo_id);
    if(row.pagado||row.total_centavos===0)continue;
    all+=row.total_centavos;
    const due=row.prorroga_estado==="aprobada"&&day(row.fecha_pactada)&&row.mora_centavos===0?row.fecha_pactada:row.vence;
    if(due<=today){add(row.periodo,"acceso",row.cargo_id,row.total_centavos);ordinary+=row.total_centavos}
   }
   if(all!==base.total_pendiente_centavos||ordinary!==base.total_exigible_centavos)return fail();
  }else{
   ordinary=base.total_pendiente_centavos;
   if(ordinary>0)add(base.periodo,"mensual",clienteId,ordinary);
  }
  if(!Array.isArray(base.prepagos)||!base.prepagos.length||!integer(base.total_prepago_pendiente_centavos)||
    base.total_ordinario_centavos!==base.total_pendiente_centavos||
    base.total_con_prepagos_centavos!==base.total_pendiente_centavos+base.total_prepago_pendiente_centavos)return fail();
  const packIds=new Set();
  for(const row of base.prepagos){
   if(row.cliente_id!==clienteId||!uuid(row.adquisicion_id)||packIds.has(row.adquisicion_id)||
      !integer(row.exigible_hoy_centavos)||!day(row.proximo_cobro))return fail();
   packIds.add(row.adquisicion_id);
   if(row.exigible_hoy_centavos>0){
    if(row.proximo_cobro>today)return fail();
    add(row.proximo_cobro,"prepago",row.adquisicion_id,row.exigible_hoy_centavos);
    packages+=row.exigible_hoy_centavos;
   }
  }
  if(packages!==base.total_prepago_pendiente_centavos||groups.size>24||seen.size>100||!integer(ordinary+packages))return fail();
  const periodos=[];
  for(const [periodo,rows] of [...groups.entries()].sort((a,b)=>a[0].localeCompare(b[0]))){
   const expected=rows.reduce((n,x)=>n+x.monto_centavos,0);
   const got=await quote(periodo,rows.map(({origen_tipo,origen_id})=>({origen_tipo,origen_id})));
   const q=got?.data??got;
   if(got?.error||q?.ok!==true||q.cliente_id!==clienteId||q.periodo!==periodo||q.monto_centavos!==expected||
     !Array.isArray(q.asignaciones)||q.asignaciones.length!==rows.length)return fail();
   const index=new Map(rows.map(x=>[x.origen_tipo+"|"+x.origen_id,x.monto_centavos]));
   for(const x of q.asignaciones){
    const key=x.origen_tipo+"|"+x.origen_id;
    if(index.get(key)!==x.monto_centavos||x.saldo_esperado_centavos!==x.monto_centavos)return fail();
    index.delete(key);
   }
   if(index.size)return fail();
   const prepago=rows.filter(x=>x.origen_tipo==="prepago").reduce((n,x)=>n+x.monto_centavos,0);
   if(q.prepago_centavos!==prepago||q.ordinario_centavos!==expected-prepago)return fail();
   periodos.push({periodo,monto_centavos:expected,ordinario_centavos:expected-prepago,prepago_centavos:prepago,
    seleccion:rows,solo_cotizacion:true});
  }
  return {ok:true,solo_cotizacion:true,modo:b2?"b2":"mensual",ordinario_exigible_centavos:ordinary,
    prepago_exigible_centavos:packages,total_exigible_centavos:ordinary+packages,periodos};
 }catch{return fail()}
}
