/* Index 3.0 · production B2 adapter. Port of the verified official
 * preview/integracion-b2/index-adapter.js model and upload contract.
 * No legacy visual routines or simulated writes. */
(function(){
 "use strict";
 const store=window.GOXION_B2_PREVIEW;
 if(!store)return;
 const money=n=>(Number(n||0)/100).toLocaleString("es-MX",
   {style:"currency",currency:"MXN"});
 const date=s=>{
  if(!/^\d{4}-\d{2}-\d{2}$/.test(String(s||"")))return "Por confirmar";
  const [y,m,d]=s.split("-").map(Number);
  return new Intl.DateTimeFormat("es-MX",{day:"numeric",month:"short",
   timeZone:"UTC"}).format(new Date(Date.UTC(y,m-1,d)));
 };
 const esc=x=>String(x??"").replace(/[&<>"']/g,c=>({
  "&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
 /* B1 · Selección por grupo (decisión de Henry): tocar un grupo lo
  * selecciona entero. mode "grupo" = el grupo seleccionado (o el próximo
  * si no hay selección); "todo" existe para el chip de B3. */
 let mode="grupo",selectedGroup=null,installed=false;
 const reduceMotion=()=>window.matchMedia("(prefers-reduced-motion: reduce)").matches;
 const openGroups=new Set();
 function rows(){
  return Array.isArray(store.quote?.cargos)?store.quote.cargos.map((x,i)=>({
   cargo_id:String(x.cargo_id||""),
   ciclo_id:String(x.ciclo_id||store.quote?.ciclo_id||""),
   periodo:String(x.periodo||store.quote?.periodo||""),
   vence:String(x.vence||""),
   servicio:String(x.servicio||"Servicio contratado"),
   ordinal:Number(x.ordinal||i+1),
   total_centavos:Number(x.total_centavos||0),
   principal_centavos:Number(x.principal_centavos||0),
   base_centavos:Number(x.base_centavos||0),
   descuento_centavos:Number(x.descuento_centavos||0),
   descuento_comercial_centavos:Number(x.descuento_comercial_centavos||0),
   beneficios_comerciales:Array.isArray(x.beneficios_comerciales)?x.beneficios_comerciales:[],
   mora_centavos:Number(x.mora_centavos||0),
   abono_pagado_centavos:window.GOXION_INDEX3&&!Number.isSafeInteger(x.abono_pagado_centavos)?null:Number(x.abono_pagado_centavos||0),
   fecha_pactada:String(x.fecha_pactada||""),
   prorroga_estado:String(x.prorroga_estado||""),
   pagado:x.pagado===true
  })).sort((a,b)=>effectiveDue(a).localeCompare(effectiveDue(b))||
    a.vence.localeCompare(b.vence)||a.cargo_id.localeCompare(b.cargo_id)): [];
 }
 // Acuerdo de prórroga vigente desplaza el vencimiento efectivo, nunca el
 // vencimiento original usado para calcular mora si el acuerdo se incumple.
 function effectiveDue(row){
  return row.prorroga_estado==="aprobada"&&row.fecha_pactada&&row.mora_centavos<=0
   ?row.fecha_pactada:row.vence;
 }
 function groupKey(row){return store.quote?.periodos_abiertos>1?effectiveDue(row)+"|"+row.ciclo_id:effectiveDue(row)}
 function pending(){return rows().filter(x=>!x.pagado&&x.total_centavos>0)}
 function nextPayment(){
  const list=pending();
  if(!list.length)return {cargos:[],centavos:0,fecha:""};
  const fecha=effectiveDue(list[0]);
  const key=groupKey(list[0]);
  const due=list.filter(x=>groupKey(x)===key);
  return {cargos:due,centavos:due.reduce((n,x)=>n+x.total_centavos,0),fecha,key};
 }
 /* B1 · Grupos por fecha efectiva: un grupo por fecha, con sus cargos
  * dentro. El total del grupo suma solo lo pendiente (un cargo pagado no
  * aporta importe, propuesta §3.4). */
 function groups(){
  const out=[];
  for(const row of rows()){
   const fecha=effectiveDue(row);
   const key=groupKey(row);
   let g=out.find(x=>x.key===key);
   if(!g){g={fecha,key,cargos:[],centavos:0};out.push(g);}
   g.cargos.push(row);
   if(!row.pagado)g.centavos+=row.total_centavos;
  }
  return out;
 }
 function choice(){
  const list=pending();
  if(!list.length)return {cargos:[],centavos:0,fecha:"",todo:false};
  if(store.quote?.periodos_abiertos>1&&!selectedGroup&&Number.isSafeInteger(store.quote.total_exigible_centavos)&&store.quote.total_exigible_centavos>0)return {cargos:[],centavos:0,fecha:"",todo:false,overview:true};
  if(mode==="todo"&&(!window.GOXION_INDEX3||store.quote?.cobrable===true&&store.quote?.permite_pago_total!==false))return {cargos:list,centavos:list.reduce((s,x)=>s+x.total_centavos,0),fecha:"",todo:true};
  const key=selectedGroup||nextPayment().key;
  const items=list.filter(x=>groupKey(x)===key);
  if(items.length)return {cargos:items,centavos:items.reduce((s,x)=>s+x.total_centavos,0),fecha:effectiveDue(items[0]),key,todo:false};
  const due=nextPayment();
  return {cargos:due.cargos,centavos:due.centavos,fecha:due.fecha,key:due.key,todo:false};
 }
 /* B1 · Estado del grupo, en palabras (propuesta §3.4). La fecha vive solo
  * en el encabezado; la prórroga aprobada define la fecha efectiva del
  * grupo y se nombra una sola vez. */
 function daysUntil(fecha){
  if(!/^\d{4}-\d{2}-\d{2}$/.test(String(fecha||"")))return null;
  const now=new Date();
  const today=Date.UTC(now.getFullYear(),now.getMonth(),now.getDate());
  return Math.round((Date.parse(fecha+"T00:00:00Z")-today)/86400000);
 }
 function groupState(g){
  if(g.cargos.length&&g.cargos.every(x=>x.pagado))return "Pagado";
  const prorrogado=g.cargos.find(x=>x.prorroga_estado==="aprobada"&&
    x.fecha_pactada&&x.mora_centavos<=0);
  if(prorrogado)return "Prórroga hasta "+date(prorrogado.fecha_pactada);
  if(g.cargos.some(x=>x.mora_centavos>0))return "Vencido";
  const days=daysUntil(g.fecha);
  if(days===null)return "Por confirmar";
  if(days<0)return "Vencido";
  if(days===0)return "Vence hoy";
  if(days===1)return "Vence mañana";
  return "Vence en "+days+" días";
 }
 /* B1 · Estado de la fila, SOLO si difiere del grupo. Sin fecha en las
  * filas y sin "Lealtad sin descuento": la lealtad es un dato de la cuenta,
  * vive solo en su módulo (y, si descuenta, como línea dentro del grupo en B4). */
 function rowState(row){
  if(row.pagado)return {text:"Pagado",late:false};
  if(row.mora_centavos>0)return {text:"Mora "+money(row.mora_centavos),late:true};
  if(row.abono_pagado_centavos>0)return {text:"Abonado "+money(row.abono_pagado_centavos),late:false};
  return null;
 }
 function title(row){return row.servicio+" · Perfil "+row.ordinal}
 /* B4 · Desglose DENTRO del grupo (propuesta §3.4): Subtotal, Lealtad
  * −$, Mora +$ y Total del grupo. Solo las líneas que apliquen; el
  * total es el mismo número del encabezado (se explica, no se duplica
  * en otra sección). Los importes vienen de la cotización en centavos;
  * aquí solo se suman. Un cargo pagado no aporta: el desglose cubre
  * solo lo pendiente del grupo. Con abono parcial hace falta la línea
  * "Abonado −$" para que las cuentas cuadren (Subtotal − Lealtad −
  * Abonado + Mora = Total); sin ella el total no sumaría. */
 function breakdownHTML(g){
  const pend=g.cargos.filter(x=>!x.pagado&&x.total_centavos>0);
  if(!pend.length)return "";
  const sum=f=>pend.reduce((s,x)=>s+f(x),0);
  const subtotal=sum(x=>x.base_centavos),lealtad=sum(x=>x.descuento_centavos),
   comercial=sum(x=>x.descuento_comercial_centavos),
   abonado=sum(x=>x.abono_pagado_centavos),mora=sum(x=>x.mora_centavos);
  const line=(label,shown,cls)=>'<div class="gx-20-bd-line'+(cls?" "+cls:"")+
   '"><span>'+label+'</span><strong>'+shown+'</strong></div>';
  let out='<div class="gx-20-breakdown">'+line("Subtotal",money(subtotal));
  if(lealtad>0)out+=line("Lealtad","−"+money(lealtad),"is-discount");
  if(comercial>0)out+=line("Descuento","−"+money(comercial),"is-discount");
  if(abonado>0)out+=line("Abonado","−"+money(abonado),"is-discount");
  if(mora>0)out+=line("Mora","+"+money(mora),"is-surcharge");
  out+=line("Total del grupo",money(g.centavos),"is-total")+"</div>";
  return out;
 }
 /* B2 · Estado de la píldora del hero, SOLO relativo y sin fecha: la fecha
  * vive en el encabezado del grupo próximo. "Vence en 2 días" responde
  * cuándo; "8 nov" ya está una sola vez en el grupo. */
 function installHandlers(){
  if(installed||typeof window.abrirModalPago!=="function")return;
  installed=true;
  const originalModal=window.abrirModalPago;
  const originalBank=window.abrirDatosPago;
  window.abrirModalPago=function(key,period,monto,folio,nombre){
   if(store.blocked){
    window.mostrarToastPago?.("Saldo B2 sin verificar: no se permite el pago global.",true);
    return;
   }
   const scope=window.GOXION_INDEX3.mixedPaymentScope?.();
   if(scope?.ruta==='b2')return originalModal.call(this,key,scope.periodo,(scope.monto_centavos/100).toFixed(2),folio,nombre);
   if(!store.quote)return originalModal.apply(this,arguments);
   if(store.quote.comprobante_en_revision){
    window.mostrarToastPago?.("Tu comprobante ya está en revisión.",true);return;
   }
   const val=choice();
   if(!val.cargos.length||val.centavos<=0){
    window.mostrarToastPago?.("Selecciona un importe válido",true);return;
   }
   store.report={monto_centavos:val.centavos,
     cargo_ids:val.cargos.map(x=>x.cargo_id),
     modo:mode,periodo:store.quote.periodo};
   return originalModal.call(this,key,period,(val.centavos/100).toFixed(2),folio,nombre);
  };
  if(typeof originalBank==="function")window.abrirDatosPago=function(){
   if(store.blocked||store.quote?.comprobante_en_revision){
    window.mostrarToastPago?.("Comprobante o saldo pendiente de revisión.",true);
    return;
   }
   const scope=window.GOXION_INDEX3.mixedPaymentScope?.();
   if(scope?.ruta==='b2'){try{pagoActualInfo.monto=(scope.monto_centavos/100).toFixed(2)}catch(_){}return originalBank.apply(this,arguments);}
   if(store.quote){
    const val=choice();if(val.centavos<=0)return;
    try{pagoActualInfo.monto=(val.centavos/100).toFixed(2)}catch(_){}
   }
   return originalBank.apply(this,arguments);
  };
  const originalSubmit=window.enviarComprobanteDiscord;
  window.enviarComprobanteDiscord=async function(){
   if(store.blocked){
    window.mostrarToastPago?.("El saldo B2 aún no está conciliado.",true);return;
   }
   {
    const mixed=window.GOXION_INDEX3.mixedProofScope?.();
    if(mixed!==null&&mixed!==undefined||!store.quote&&window.GOXION_INDEX3&&store.mode==='global_legacy'&&!store.blocked){
     if(mixed===false){window.mostrarToastPago?.("El importe cambió. Cierra y revisa tu estado de cuenta.",true);return}
     if(mixed){
      const file=document.getElementById("file-input")?.files?.[0],core=window.GOXION_CORE,token=core?.getClientToken?.();
      if(!file||!token){window.mostrarToastPago?.("Selecciona un comprobante y verifica tu sesión.",true);return}
      if(store.submitting)return;store.submitting=true;window.gxSetPaymentSubmitState?.("loading");
      try{
       const fd=new FormData();fd.set("alcance_mixto",JSON.stringify(mixed));
       let endpoint="notificar-goxion";
       if(mixed.ruta==="b2"){
        endpoint="comprobantes-b2-beta";
        const sig=JSON.stringify([mixed,file.name,file.size,file.lastModified]);
        let op=store.mixedReportOperation;if(!op||op.signature!==sig)op={signature:sig,id:crypto.randomUUID()};
        store.mixedReportOperation=op;
        fd.set("ciclo_id",mixed.ciclo_id||"");fd.set("monto_centavos",String(mixed.monto_centavos));fd.set("cargo_ids",JSON.stringify(mixed.seleccion.filter(x=>x.origen_tipo==="acceso").map(x=>x.origen_id)));fd.set("clave_idempotencia",op.id);fd.set("archivo",file);
       }else{fd.set("categoria","pagos");fd.set("file",file,file.name);}
       const r=await fetch(core.endpoint(endpoint),{method:"POST",headers:{"X-Client-Token":token},body:fd,cache:"no-store"});
       const j=await r.json().catch(()=>({}));
       if(!r.ok||j.ok!==true||!j.reporte_id||j.acreditado===true)throw Error(j.error||"No se confirmó el comprobante.");
       if(mixed.ruta==="b2"&&store.quote){store.quote.comprobante_en_revision=true;window.GOXION_INDEX3.redraw();}
       window.gxSetPaymentSubmitState?.("success");window.GOXION_INDEX3.reported();
      }catch(error){window.gxSetPaymentSubmitState?.("error");window.mostrarToastPago?.(error.message||"No se confirmó el comprobante.",true)}
      finally{store.submitting=false}
      return;
     }
     return originalSubmit?.apply(this,arguments);
    }if(!store.quote)return;
   }
   const val=choice();
   const input=document.getElementById("file-input");
   if(!input?.files?.length){
    window.mostrarToastPago?.("Selecciona tu comprobante",true);return;
   }
   if(val.centavos<=0||store.quote.comprobante_en_revision)return;
   const core=window.GOXION_CORE;
   const token=localStorage.getItem(core?.STORAGE?.CLIENT_TOKEN||"")||"";
   const selectedCycles=new Set(val.cargos.map(x=>x.ciclo_id));
   const cycle=selectedCycles.size===1?String(val.cargos[0]?.ciclo_id||""):"";
   if(!store.f3||!token||!/^[-0-9a-f]{36}$/i.test(cycle)){
    window.mostrarToastPago?.("Esta cuenta no tiene habilitado el reporte por vencimientos.",true);
    return;
   }
   if(store.submitting)return;
   const file=input.files[0],ids=val.cargos.map(x=>x.cargo_id);
   const signature=[cycle,val.centavos,...ids,file.name,file.size,file.lastModified].join("|");
   let op=store.reportOperation;
   if(!op||op.signature!==signature)op={signature,id:crypto.randomUUID()};
   store.reportOperation=op;store.submitting=true;
   window.gxSetPaymentSubmitState?.("loading");
   try{
    const fd=new FormData();
    fd.set("ciclo_id",cycle);
    fd.set("monto_centavos",String(val.centavos));
    fd.set("cargo_ids",JSON.stringify(ids));
    fd.set("clave_idempotencia",op.id);
    fd.set("archivo",file);
    const response=await fetch(core.endpoint("comprobantes-b2-beta"),{
      method:"POST",headers:{"X-Client-Token":token},
      body:fd,cache:"no-store"
    });
    const json=await response.json().catch(()=>({}));
    if(!response.ok||json.ok!==true||
      !json.reporte_id||json.acreditado===true)
      throw Error(json.error||"El comprobante no fue aceptado; revisa el importe.");
    store.report={...store.report,reporte_id:json.reporte_id,
      estado:json.estado,acreditado:false};
    store.quote.comprobante_en_revision=true;
    window.GOXION_INDEX3.redraw();
    if(typeof window.gxSetPaymentSubmitState==="function")
      window.gxSetPaymentSubmitState("success");
    else document.getElementById("payment-modal")?.classList.add("is-success");
    window.GOXION_INDEX3.reported();
   }catch(error){
    window.gxSetPaymentSubmitState?.("error");
    window.mostrarToastPago?.(error.message||"No fue posible reportar tu pago.",true);
   }finally{store.submitting=false;}
  };

 }
  window.GOXION_INDEX3.paymentModel={groups,choice,nextPayment,breakdownHTML,groupState,effectiveDue,
   select(date){
    if(store.blocked||store.quote?.comprobante_en_revision)return false;
    if(date==='todo'){
     if(store.quote?.cobrable!==true||store.quote?.permite_pago_total===false||groups().filter(g=>g.centavos>0).length<2)return false;
     mode="todo";selectedGroup=null;
    }else{
     if(date&&!groups().some(g=>g.key===date&&g.centavos>0))return false;
     mode="grupo";selectedGroup=date||null;
    }
    return true;
   }};

 installHandlers();
})();
