/* GOXION · K6. Un único controlador; se reutiliza el gateway Admin
 * autenticado y el motor contable oficial. No persistencia de dinero local. */
(function(){
  "use strict";
  const core=window.GOXION_CORE;
  const $=id=>document.getElementById(id);
  const money=n=>Number(n).toLocaleString("es-MX",{style:"currency",currency:"MXN"});
  const cents=n=>money(Number(n)/100);
  const today=()=>new Intl.DateTimeFormat("en-CA",{timeZone:"America/Mexico_City",year:"numeric",month:"2-digit",day:"2-digit"}).format(new Date());
  const clients=()=>typeof clientesDict!=="undefined"?clientesDict:{};
  const idOf=c=>String(c?._id||c?.id||"");
  const el=(name,cls,text)=>{const e=document.createElement(name);if(cls)e.className=cls;if(text!==undefined)e.textContent=text;return e;};
  const makeKey=()=>crypto.randomUUID();
  const operationKeys=new Map();
  function keyFor(payload){
    const fingerprint=JSON.stringify(payload);
    if(!operationKeys.has(fingerprint))operationKeys.set(fingerprint,makeKey());
    return operationKeys.get(fingerprint);
  }
  async function request(endpoint,accion,datos){
    const token=core?.getAdminToken();
    if(!token)throw Error("Inicia sesión de Admin para consultar las finanzas.");
    const response=await core.request(endpoint,{body:JSON.stringify({accion,datos}),headers:{"Content-Type":"application/json"},
      token,tokenHeader:"X-Admin-Token",cache:"no-store"});
    const parsed=await core.parseJSON(response);
    if(!response.ok||parsed.json?.ok!==true)throw Error(parsed.json?.error||"No se confirmó la operación. Consulta de nuevo el historial.");
    return parsed.json.resultado;
  }
  const finance=(action,data)=>request("acciones-financieras",action,data);
  let report=null,loadingGeneration=0;
  const fxCodes=["TRY","INR","ARS"];
  let fxToken="", fxPending=null, fxRates=[], fxState="";
  const fxMoney=n=>Number(n).toLocaleString("es-MX",{minimumFractionDigits:4,maximumFractionDigits:8});
  function renderFx(rows=fxRates){
    const block=$("gx-fin-fx-rates"), status=$("gx-fin-fx-status");
    if(!block||!status)return;
    fxRates=Array.isArray(rows)?rows:[];
    block.replaceChildren();
    const byCode=new Map(fxRates.map(x=>[x.moneda,x]));
    for(const code of fxCodes){
      const q=byCode.get(code), tile=el("div","gx-fin-fx-rate"+(q?.desactualizada?" stale":""));
      tile.append(el("small","",code+" → MXN"),el("strong","",q?"$"+fxMoney(q.tipo_cambio_mxn):"—"),
        el("small","",q?(q.desactualizada?"Anterior · ":"")+q.fecha_fuente:"Sin dato validado"));
      block.append(tile);
    }
    const labels={actualizado:"Cotizaciones consultadas · Frankfurter.",cache:"Consulta reciente · Frankfurter.",
      parcial:"Actualización parcial. Se conservan los últimos datos válidos.",
      respaldo:"Proveedor no disponible. Se conservan los últimos datos válidos.",
      sin_datos:"Sin cotizaciones disponibles. Se utiliza el costo base registrado.",
      error:"No se pudo consultar. Se mantiene el último dato registrado.",consultando:"Consultando cotizaciones…"};
    status.textContent=(labels[fxState]||"Cotizaciones de referencia.")+
      (fxRates.some(x=>x.desactualizada)?" Hay cotizaciones de más de 7 días.":"")+
      " Solo proyecciones; no modifica pagos reales.";
  }
  function refreshDivisas(){
    const token=core?.getAdminToken();
    if(!token)return Promise.resolve();
    if(fxPending?.token===token)return fxPending.promise;
    fxState="consultando";renderFx();$("gx-fin-fx-refresh").disabled=true;
    const promise=(async()=>{
      try{
        const result=await finance("finanzas_actualizar_divisas",{});
        if(core.getAdminToken()!==token)return;
        if(result?.ok!==true)throw Error("FX_NO_DISPONIBLE");
        fxState=result.estado;renderFx(result.tasas);
      }catch{
        if(core.getAdminToken()===token){fxState="error";renderFx();}
      }finally{
        if(fxPending?.token===token){fxPending=null;$("gx-fin-fx-refresh").disabled=false;}
      }
      if(core.getAdminToken()===token)await load();
    })();
    fxPending={token,promise};return promise;
  }
  function onSession(){
    const token=core?.getAdminToken();
    if(!token){fxToken="";return;}
    if(token!==fxToken){fxToken=token;load();refreshDivisas();}
    else load();
  }
  function row(name,sub,value){
    const r=el("div","gx-fin-row");const left=el("div");left.append(el("strong","",name));
    if(sub)left.append(el("small","",sub));r.append(left,el("strong","",value));return r;
  }
  function metric(label,value,style=""){
    const node=el("div","gx-fin-metric "+style);node.append(el("span","",label),el("strong","",value));return node;
  }
  function render(data){
    const out=$("gx-fin-report");out.replaceChildren();
    out.append(el("h3","","Caja del mes"));
    const metrics=el("div","gx-fin-metrics");
    metrics.append(
      metric("Cobros registrados",cents(data.ingresos_registrados_centavos),"positive"),
      metric("Egresos registrados",cents(data.egresos_registrados_centavos),"negative"),
      metric("Flujo registrado",cents(data.flujo_registrado_centavos),data.flujo_registrado_centavos>=0?"positive":"negative"),
      metric("Mora identificada (incluida en cobros)",cents(data.mora_identificada_centavos)),
      metric("Incobrables declarados",cents(data.incobrables_registrados_centavos),"negative")
    );out.append(metrics,el("p","","Movimientos registrados, no conciliación bancaria. Los incobrables no se restan otra vez de caja; la mora histórica sin desglose no se estima."));
    out.append(el("h3","","Cartera de hoy"));
    const current=el("div","gx-fin-metrics");
    current.append(metric("Saldo actual",cents(data.saldo_actual_centavos)),
      metric("Saldo vencido (por cobrar)",cents(data.saldo_vencido_actual_centavos),"negative"),
      metric("Costo mensual proyectado",money(data.costo_mensual_proyectado_mxn)),
      metric("Utilidad bruta proyectada",money(data.margen_bruto_proyectado_mxn),"positive"));
    out.append(current,el("p","","Proyección con la cotización de referencia más reciente disponible; los desembolsos pagados no se revaloran."));
    if(data.clientes_no_cotizados)out.append(el("p","gx-fin-error",data.clientes_no_cotizados+" cliente(s) sin cotización conciliada; sus saldos no se incluyeron."));
    out.append(el("h3","","Cuentas madres"));
    const list=el("div","gx-fin-table");
    for(const p of data.plataformas||[]){
      let detail=p.cuentas+" contratada(s) · "+money(p.costo_mensual_mxn)+" por cuenta/mes";
      if(p.moneda)detail+=" · "+p.importe_original+" "+p.moneda+"/"+(p.periodicidad_meses===12?"año":"mes");
      if(p.tipo_cambio_referencia_fecha)detail+=" · Referencia "+p.tipo_cambio_referencia_fecha+" · Base "+money(p.costo_mensual_base_mxn);
      if(p.vencimiento)detail+=" · Renovación: "+p.vencimiento+(p.vencimiento_confirmado?"":" (por confirmar)");
      if(p.mercado_mensual_mxn!==null&&p.mercado_mensual_mxn!==undefined)detail+=" · Mercado "+money(p.mercado_mensual_mxn);
      const item=row(p.nombre,detail,money(p.costo_total_mxn));
      const edit=el("button","gx-fin-action","Editar costo");edit.type="button";edit.addEventListener("click",()=>configureCost(p));
      item.firstElementChild.append(edit);list.append(item);
    }
    out.append(list,el("h3","","Movimientos de egresos e incobrables"));
    const movements=el("div","gx-fin-table");
    const names=new Map((data.plataformas||[]).map(p=>[p.id,p.nombre]));
    for(const m of data.movimientos||[])movements.append(row(m.concepto,m.fecha+" · "+(m.tipo==="egreso"?"Egreso":"Incobrable")+(names.has(m.servicio_id)?" · "+names.get(m.servicio_id):""),cents(m.monto_centavos)));
    if(!movements.childElementCount)movements.append(el("p","","No hay egresos o incobrables registrados para este mes."));
    out.append(movements);out.hidden=false;
  }
  async function load(){
    const generation=++loadingGeneration;
    const mes=$("gx-fin-mes")?.value;if(!mes)return;
    const status=$("gx-fin-status"),out=$("gx-fin-report");
    report=null;out.hidden=true;$("gx-fin-expense").disabled=true;$("gx-fin-loss").disabled=true;
    status.className="";status.textContent="Consultando movimientos del servidor…";
    try{
      const data=await finance("finanzas_resumen",{mes:mes+"-01"});
      if(generation!==loadingGeneration)return;
      if(data?.ok!==true)throw Error("Sin datos financieros conciliados.");
      report=data;render(data);if(Array.isArray(data.divisas))renderFx(data.divisas);status.textContent="Actualizado · "+data.fecha_snapshot;
      $("gx-fin-expense").disabled=false;$("gx-fin-loss").disabled=false;
    }catch(e){if(generation===loadingGeneration){status.className="gx-fin-error";status.textContent=e.message;}}
  }
  function dialog(title,description){
    const current=$("gx-fin-dialog");if(current?.open)return null;current?.remove();
    const d=el("dialog","gx-fin-dialog");d.id="gx-fin-dialog";d.setAttribute("aria-labelledby","gx-fin-dialog-title");
    const h=el("h2","",title);h.id="gx-fin-dialog-title";
    const p=el("p","",description),form=el("form"),fields=el("div","gx-fin-fields");
    const message=el("p","");message.setAttribute("role","status");
    const actions=el("div","gx-fin-actions"),close=el("button","gx-fin-action","Cerrar");
    close.type="button";close.addEventListener("click",()=>d.close());
    const submit=el("button","gx-fin-action primary","Confirmar");submit.type="submit";submit.disabled=true;
    actions.append(close,submit);form.append(fields,message,actions);d.append(h,p,form);document.body.append(d);
    d.addEventListener("close",()=>d.remove(),{once:true});
    d.showModal();return {d,p,form,fields,message,submit,close};
  }
  function field(box,label,type,value="",options={}){
    const l=el("label","",label);const f=el(type==="textarea"?"textarea":type==="select"?"select":"input");
    if(type!=="textarea"&&type!=="select")f.type=type;
    // La etiqueta explícita evita que las opciones del select formen parte del nombre accesible.
    f.setAttribute("aria-label",label);
    for(const [k,v] of Object.entries(options))f.setAttribute(k,String(v));
    f.value=value;l.append(f);box.append(l);return f;
  }
  function option(select,value,label){const o=el("option","",label);o.value=value;select.append(o);}
  function confirmField(box,text){
    const l=el("label","gx-fin-check"),chk=el("input");chk.type="checkbox";chk.required=true;l.append(chk,el("span","",text));box.append(l);return chk;
  }
  function wire(ctx,handler,ready=()=>true){
    let running=false;
    const controls=()=>[...ctx.fields.querySelectorAll("input,select,textarea")];
    const sync=()=>{ctx.submit.disabled=running||!ctx.form.checkValidity()||!ready();};
    ctx.form.addEventListener("input",sync);ctx.form.addEventListener("change",sync);sync();
    ctx.form.addEventListener("submit",async e=>{
      e.preventDefault();if(running||!ctx.form.checkValidity()||!ready())return;
      running=true;ctx.submit.disabled=true;ctx.close.disabled=true;controls().forEach(i=>i.disabled=true);
      ctx.message.className="";ctx.message.textContent="Guardando en el servidor…";
      const cancel=ev=>ev.preventDefault();ctx.d.addEventListener("cancel",cancel);
      try{await handler();ctx.d.close();}
      catch(err){ctx.message.className="gx-fin-error";ctx.message.textContent=err.message+" Si hubo una desconexión, reintenta sin cambiar los datos.";}
      finally{running=false;ctx.close.disabled=false;controls().forEach(i=>i.disabled=false);ctx.d.removeEventListener("cancel",cancel);sync();}
    });
  }
  async function refreshClient(key){
    // El motor ya confirmó; fallos de refresco no deben provocar un segundo pago.
    try{await window.gxReloadAdminClient?.(key);}catch(err){console.warn("Recarga de ficha pendiente",err.message);}
    if($("gx-fin-mes")?.value)await load();
  }
  window.gxFinOpenPayment=async function(key){
    const c=clients()[key],client=idOf(c);if(!client)return;
    const ctx=dialog("Marcar periodo como pagado","Consultando el periodo y el importe real de "+String(c.nombre||"cliente")+"…");if(!ctx)return;
    try{
      const quote=await finance("admin_cotizar_pago_externo",{cliente_id:client});
      if(!ctx.d.isConnected)return;
      if(quote?.ok!==true||quote.total_pendiente_centavos<=0)throw Error("No hay un saldo conciliado para acreditar.");
      const amount=quote.total_pendiente_centavos;
      ctx.p.textContent="Periodo "+quote.periodo.slice(0,7)+" · "+cents(amount)+" por acreditar. "+(quote.modo==="multifecha"?"Incluye todas las obligaciones pendientes de ese periodo.":"Ciclo mensual.");
      const list=el("div","gx-fin-table");
      for(const o of quote.obligaciones||[])if(!o.liquidado&&o.saldo_pendiente_centavos>0)list.append(row("Vence "+o.vencimiento,"Saldo pendiente",cents(o.saldo_pendiente_centavos)));
      ctx.fields.append(list);
      const paid=field(ctx.fields,"Importe recibido (MXN)","number",(amount/100).toFixed(2),{required:"",min:"0.01",step:"0.01"});
      const date=field(ctx.fields,"Fecha en que recibiste el pago","date",today(),{required:"",max:today()});
      const note=field(ctx.fields,"Origen o referencia del comprobante","textarea","",{required:"",minlength:8,maxlength:240,placeholder:"Ej. transferencia recibida por WhatsApp, referencia..."});
      const check=confirmField(ctx.fields,"Confirmo que revisé el comprobante y recibí el importe completo.");
      const mismatch=el("p","","Si el comprobante no coincide, no se registrará un pago completo. Usa revisión/parcial o conciliación.");
      ctx.fields.append(mismatch);ctx.fields.append(el("p","","La cotización corresponde a hoy. Si el comprobante fue recibido antes y la mora modificó el saldo, concilia la diferencia antes de acreditar."));ctx.submit.textContent="Acreditar "+cents(amount);
      wire(ctx,async()=>{
        const data={cliente_id:client,periodo:quote.periodo,monto_centavos:Math.round(Number(paid.value)*100),
          fecha_pago:date.value,evidencia_nota:note.value.trim(),confirmado:check.checked};
        const result=await finance("admin_registrar_pago_externo",{...data,operation_id:keyFor(data)});
        if(result?.ok!==true)throw Error("No se recibió confirmación del motor.");
        await refreshClient(key);
      },()=>Math.round(Number(paid.value)*100)===amount&&note.value.trim().length>=8&&check.checked);
    }catch(e){if(ctx.d.isConnected){ctx.p.textContent=e.message;ctx.p.className="gx-fin-error";}}
  };
  window.gxFinOpenState=function(key,state){
    const c=clients()[key],client=idOf(c),period=String(c?.periodo_pendiente||"").slice(0,7);
    if(!client||!/^\d{4}-\d{2}$/.test(period)||!["suspendido","pendiente"].includes(state))return;
    const ctx=dialog(state==="suspendido"?"Suspender cuenta":"Marcar pendiente","Cliente: "+String(c.nombre||"")+" · "+period+". Conserva el calendario y los recibos; cambiar el estado no registra ni borra dinero.");
    if(!ctx)return;const reason=field(ctx.fields,"Motivo","textarea","",{required:"",minlength:3,maxlength:240});
    const check=confirmField(ctx.fields,"Confirmo este cambio operativo.");
    wire(ctx,async()=>{
      const data={cliente_id:client,estado:state,periodo:period+"-01",motivo:reason.value.trim(),confirmado:check.checked};
      const result=await request("admin-acciones","estado_operativo_admin",{...data,operation_id:keyFor(data)});
      if(result?.ok!==true)throw Error("No se confirmó el estado.");
      await refreshClient(key);
    },()=>reason.value.trim().length>=3&&check.checked);
  };
  function configureCost(platform){
    const ctx=dialog("Costo de "+platform.nombre,"Conserva importe original, periodicidad y referencia de mercado. No registra egreso ni cambia precios de venta.");
    if(!ctx)return;
    ctx.fields.append(el("p","","El cambio ingresado es el de tu costo base; la proyección utiliza la cotización de referencia disponible."));
    const currency=field(ctx.fields,"Moneda","select","",{required:""});
    for(const c of ["MXN","TRY","INR","ARS"])option(currency,c,c);currency.value=platform.moneda||"MXN";
    const original=field(ctx.fields,"Importe por cuenta (moneda original)","number",platform.importe_original??platform.costo_mensual_base_mxn??platform.costo_mensual_mxn,{required:"",min:"0",step:".01"});
    const period=field(ctx.fields,"Periodicidad","select","",{required:""});
    option(period,"1","Mensual");option(period,"12","Anual");period.value=String(platform.periodicidad_meses||1);
    const rate=field(ctx.fields,"Tipo de cambio (pesos por unidad)","number",platform.tipo_cambio_mxn??1,{required:"",min:".00000001",step:".00000001"});
    const fxdate=field(ctx.fields,"Fecha del tipo de cambio","date",platform.tipo_cambio_fecha||today(),{required:"",max:today()});
    const renewal=field(ctx.fields,"Próxima renovación (opcional)","date",platform.vencimiento||"");
    const renewalLabel=el("label","gx-fin-check"),confirmed=el("input");confirmed.type="checkbox";confirmed.checked=!!platform.vencimiento_confirmado;
    renewalLabel.append(confirmed,el("span","","Fecha de renovación confirmada"));ctx.fields.append(renewalLabel);
    const market=field(ctx.fields,"Precio mexicano mensual (cuenta madre, opcional)","number",platform.mercado_mensual_mxn??"",{min:"0",step:".01"});
    const plan=field(ctx.fields,"Plan de mercado","text",platform.mercado_plan||"",{maxlength:160});
    const source=field(ctx.fields,"Fuente de mercado","text",platform.mercado_fuente||"",{maxlength:500});
    const marketDate=field(ctx.fields,"Fecha de revisión de mercado","date",platform.mercado_revisado||"",{max:today()});
    const preview=el("p","","");ctx.fields.append(preview);
    const check=confirmField(ctx.fields,"Confirmo estos parámetros de adquisición.");
    const update=()=>{if(currency.value==="MXN")rate.value="1";rate.readOnly=currency.value==="MXN";
      preview.textContent="Costo mensual equivalente por cuenta: "+money(Number(original.value||0)*Number(rate.value||0)/Number(period.value||1));};
    ctx.form.addEventListener("input",update);ctx.form.addEventListener("change",update);update();
    wire(ctx,async()=>{
      const data={servicio_id:platform.id,moneda:currency.value,importe_original:Number(original.value),periodicidad_meses:Number(period.value),
        tipo_cambio_mxn:Number(rate.value),tipo_cambio_fecha:fxdate.value,vencimiento:renewal.value||null,vencimiento_confirmado:confirmed.checked,
        mercado_mensual_mxn:market.value===""?null:Number(market.value),mercado_plan:plan.value.trim()||null,
        mercado_fuente:source.value.trim()||null,mercado_revisado:marketDate.value||null,confirmado:check.checked};
      const result=await finance("finanzas_configurar_costo",data);if(result?.ok!==true)throw Error("No se confirmó el costo.");await load();
      try{await window.gxReloadAdminClient?.();}catch(err){console.warn("Actualización de catálogo pendiente",err.message);}
    },()=>check.checked&&(!confirmed.checked||!!renewal.value)&&(market.value===""||!!(plan.value.trim()&&source.value.trim()&&marketDate.value)));
  }
  function movement(type){
    if(!report)return;
    const expense=type==="egreso";
    const ctx=dialog(expense?"Registrar egreso":"Declarar incobrable",expense?"Registra sólo dinero efectivamente pagado. No se genera un gasto automático por la proyección.":"Registra una pérdida confirmada; no cambia el saldo ni el estado del cliente.");
    if(!ctx)return;
    const account=field(ctx.fields,expense?"Plataforma (opcional)":"Cliente","select","",expense?{}:{required:""});
    option(account,"",expense?"Otro gasto / sin plataforma":"Selecciona al cliente");
    if(expense)for(const p of report.plataformas||[])option(account,p.id,p.nombre);
    else for(const c of Object.values(clients()))if(idOf(c))option(account,idOf(c),String(c.nombre||"Cliente"));
    const amount=field(ctx.fields,"Importe (MXN)","number","",{required:"",min:"0.01",step:"0.01"});
    const date=field(ctx.fields,"Fecha efectiva","date",today(),{required:"",max:today()});
    const concept=field(ctx.fields,expense?"Concepto / referencia":"Periodo y motivo","textarea","",{required:"",minlength:3,maxlength:240});
    const check=confirmField(ctx.fields,expense?"Confirmo que realicé este pago.":"Confirmo que este importe se reconoce como incobrable.");
    wire(ctx,async()=>{
      const data={tipo:type,fecha:date.value,servicio_id:expense?account.value:null,cliente_id:expense?null:account.value,
        monto_centavos:Math.round(Number(amount.value)*100),concepto:concept.value.trim(),confirmado:check.checked};
      const result=await finance("finanzas_registrar_movimiento",{...data,operation_id:keyFor(data)});
      if(result?.ok!==true)throw Error("No se confirmó el movimiento.");
      $("gx-fin-mes").value=date.value.slice(0,7);await load();
    },()=>concept.value.trim().length>=3&&check.checked);
  }
  window.gxFinOpenModule=function(){
    const nav=document.querySelector('[data-admin-target="tab-resumen"]');
    window.goAdminTab?.("tab-resumen",nav);
    if($("gx-business-panel"))$("gx-business-panel").open=true;
    $("gx-finanzas-panel")?.scrollIntoView({behavior:"smooth",block:"start"});
    load();
  };
  function init(){
    if(!$("gx-fin-mes"))return;
    $("gx-fin-mes").value=today().slice(0,7);
    $("gx-fin-mes").addEventListener("change",load);
    $("gx-fin-reload").addEventListener("click",load);
    $("gx-fin-expense").addEventListener("click",()=>movement("egreso"));
    $("gx-fin-loss").addEventListener("click",()=>movement("incobrable"));
    // No request on login screen; first successful Admin load refreshes.
    $("gx-fin-fx-refresh").addEventListener("click",refreshDivisas);
    renderFx();
    window.addEventListener("goxion:admin:session-ready",onSession);
    window.addEventListener("goxion:admin:updated",()=>{if(core?.getAdminToken())onSession();});
    if(window.__GOXION_ADMIN_READY&&core?.getAdminToken())onSession();
  }
  if(document.readyState==="loading")document.addEventListener("DOMContentLoaded",init,{once:true});else init();
})();
