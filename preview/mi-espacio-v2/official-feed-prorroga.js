(function(){
 "use strict";
 // Publicación controlada: NO existe modo demo ni se aceptan fixtures.
 const demo=false;
 
 const core=window.GOXION_CORE;
 const endpoint=core?.endpoint?.("estado-financiero-b2-beta");
 const money=x=>(Number(x||0)/100).toLocaleString("es-MX",{style:"currency",currency:"MXN"});
 const label=iso=>{
   if(!/^\d{4}-\d{2}-\d{2}$/.test(String(iso||"")))return "Fecha por confirmar";
   const [y,m,d]=iso.split("-").map(Number);
   return new Intl.DateTimeFormat("es-MX",{day:"numeric",month:"long",timeZone:"UTC"}).format(new Date(Date.UTC(y,m-1,d)));
 };
 const plus=(iso,n)=>new Date(Date.parse(iso+"T00:00:00Z")+n*86400000).toISOString().slice(0,10);

 // iOS Safari mantiene el documento desplazable detrás de <dialog>.
 // Fijar la página y contener los gestos evita el "rubber band".
 // Se restaura exactamente el scroll al salir, incluido Escape/cierre.
 let releaseScroll=null;
 function lockBehindDialog(dialog){
   if(releaseScroll)releaseScroll();
   const html=document.documentElement,body=document.body;
   const saved={scrollX:window.scrollX,scrollY:window.scrollY,
     htmlOverflow:html.style.overflow,htmlOverscroll:html.style.overscrollBehavior,
     bodyPosition:body.style.position,bodyTop:body.style.top,
     bodyLeft:body.style.left,bodyRight:body.style.right,
     bodyWidth:body.style.width,bodyOverflow:body.style.overflow,
     bodyTouch:body.style.touchAction};
   html.style.overflow="hidden";
   html.style.overscrollBehavior="none";
   body.style.position="fixed";
   body.style.top="-"+saved.scrollY+"px";
   body.style.left="0";
   body.style.right="0";
   body.style.width="100%";
   body.style.overflow="hidden";
   let startY=0;
   const onStart=event=>{
     if(event.touches.length===1)startY=event.touches[0].clientY;
   };
   const onMove=event=>{
     if(event.touches.length!==1)return;
     const target=event.target;
     if(!dialog.contains(target)){event.preventDefault();return}
     // Únicamente el contenido del diálogo puede desplazarse, y solo
     // cuando hay desbordamiento y aún puede avanzar en esa dirección.
     const delta=event.touches[0].clientY-startY;
     let el=target;
     while(el&&el!==dialog.parentElement){
       if(el instanceof Element&&el.scrollHeight>el.clientHeight+1){
         const canUp=delta>0&&el.scrollTop>0;
         const canDown=delta<0&&el.scrollTop+el.clientHeight<el.scrollHeight-1;
         if(canUp||canDown)return;
       }
       if(el===dialog)break;
       el=el.parentElement;
     }
     event.preventDefault();
   };
   document.addEventListener("touchstart",onStart,{passive:true,capture:true});
   document.addEventListener("touchmove",onMove,{passive:false,capture:true});
   let released=false;
   releaseScroll=()=>{
     if(released)return;
     released=true;
     document.removeEventListener("touchstart",onStart,true);
     document.removeEventListener("touchmove",onMove,true);
     html.style.overflow=saved.htmlOverflow;
     html.style.overscrollBehavior=saved.htmlOverscroll;
     body.style.position=saved.bodyPosition;
     body.style.top=saved.bodyTop;
     body.style.left=saved.bodyLeft;
     body.style.right=saved.bodyRight;
     body.style.width=saved.bodyWidth;
     body.style.overflow=saved.bodyOverflow;
     body.style.touchAction=saved.bodyTouch;
     window.scrollTo(saved.scrollX,saved.scrollY);
     releaseScroll=null;
   };
   return releaseScroll;
 }

 let state=null,activeToken="",confirmKey=null,latestView=null,latestPrimary="",flight=null,readEpoch=0,lastRead=0,lastSignature="",published="";
 async function action(accion,datos={}){
   const token=localStorage.getItem(core?.STORAGE?.CLIENT_TOKEN||"")||"";
   if(!token||!endpoint)throw Error("Ingresa a Mi Espacio para continuar.");
   const r=await fetch(endpoint,{method:"POST",cache:"no-store",
     headers:{"Content-Type":"application/json","X-Client-Token":token},
     body:JSON.stringify({accion,datos})});
   const data=await r.json().catch(()=>({}));
   if(!r.ok||!data.ok)throw Error(data.error||"No fue posible completar la operación.");
   return data;
 }
 let manualDue=null;
 // Only the smart-card renderer owns the card. No independent CTA or
 // warning paragraph is injected into its layout.
 const iso=x=>/^\d{4}-\d{2}-\d{2}$/.test(String(x||""));
 const tokenNow=()=>localStorage.getItem(core?.STORAGE?.CLIENT_TOKEN||"")||"";
 function eligible(v,primary){
   const c=v?.cliente,a=v?.estado_cuenta,q=v?.finanzas_b2?.calendario_financiero;
   if(!c?.id||!state||activeToken!==tokenNow()||!activeToken||
     !document.body.classList.contains("gx-v2-private-visible")||document.hidden||navigator.onLine===false||
     ["clear","review","suspended","new","sync","correction","incomplete"].includes(primary)||
     c.pago_en_revision===true||a?.pago_en_revision===true||q?.comprobante_en_revision===true||
     v.lecturas?.estado_cuenta===false||v.staleReads?.includes?.("estado_cuenta")||
     a?.publicable!==true||!iso(state.fecha_servidor))return null;
   if(state.acuerdo?.activo&&iso(state.acuerdo.fecha_pactada)){
     const agreed=state.acuerdo.fecha_pactada,late=state.fecha_servidor>agreed;
     const valid=state.modo==="global"?a.esta_pagado_periodo!==true&&a.estado!=="pagado"&&Number(a.total_actual)>0:
       state.modo==="b2_multifecha"&&v.finanzas_b2?.modo==="b2_multifecha"&&q?.cobrable===true&&Array.isArray(q.cargos)&&
       (!q.cliente_id||q.cliente_id===c.id)&&q.cargos.some(r=>r.pagado!==true&&Number(r.total_centavos)>0&&r.fecha_pactada===agreed);
     if(!valid)return null;
     const forecast=state.acuerdo.pronostico_incumplimiento;
     const risk=forecast&&Number.isSafeInteger(forecast.total_centavos)&&Number.isSafeInteger(forecast.mora_centavos)?
       " Saldo estimado al incumplir: "+money(forecast.total_centavos)+" (mora: "+money(forecast.mora_centavos)+").":"";
     return {id:"prorroga-acuerdo",kind:"prorroga-acuerdo",name:"Acuerdo de pago",title:late?"Acuerdo vencido":"Tu prórroga está activa",meta:"Fecha acordada · "+label(agreed),detail:(late?"El acceso puede retirarse tras verificar pagos pendientes.":"Paga antes de que termine el día acordado. Después, el acceso puede retirarse tras verificar los pagos.")+risk,tone:late?"alert":"caution",priority:74,sig:["acuerdo",c.id,agreed,late,risk].join("|")};
   }
   if(primary==="extension")return null;
   let due=state.fecha_original;
   if(state.modo==="b2_multifecha"){
     if(v.finanzas_b2?.modo!=="b2_multifecha"||q?.cobrable!==true||!Array.isArray(q.cargos)||
       (q.cliente_id&&q.cliente_id!==c.id))return null;
     const rows=q.cargos.filter(r=>r.pagado!==true&&Number(r.total_centavos)>0&&iso(r.vence)&&
       !(r.prorroga_estado==="aprobada"&&r.fecha_pactada>=state.fecha_servidor));
     const row=state.puede_solicitar===true?rows.find(r=>String(r.cargo_id)===String(state.cargo_id)):
       rows.find(r=>r.vence===manualDue);
     if(!row)return null;
     due=row.vence;
   }else if(state.modo==="global"){
     if(v.finanzas_b2?.modo==="b2_multifecha"||a.esta_pagado_periodo===true||a.estado==="pagado"||
       !Number.isFinite(Number(a.total_actual))||Number(a.total_actual)<=0)return null;
   }else return null;
   if(!iso(due))return null;
   const automatic=state.puede_solicitar===true&&iso(state.fecha_maxima)&&
     plus(state.fecha_servidor>due?state.fecha_servidor:due,1)<=state.fecha_maxima;
   const review=!automatic&&!state.acuerdo&&iso(manualDue)&&manualDue===due&&
     due<state.fecha_servidor&&state.fecha_servidor<=plus(due,3);
   if(!automatic&&!review)return null;
   return {id:"prorroga",kind:"prorroga",name:"Prórroga de pago",
     title:automatic?"Tienes una prórroga disponible":"Puedes solicitar una prórroga",
     meta:automatic?"Solicita una nueva fecha de pago":"Sujeta a autorización",
     detail:"",tone:"caution",priority:75,requestMode:automatic?"auto":"review",
     sig:["prorroga",c.id,state.modo,state.cargo_id||"",due,automatic?"auto":"review"].join("|")};
 }
 function controls(){
   const card=document.getElementById("focus");
   card?.querySelectorAll(".gx-prorroga-entry,.gx-prorroga-active,.gx-prorroga-active-warning").forEach(el=>el.remove());
   const item=eligible(latestView,latestPrimary);
   const signature=JSON.stringify(item);
   if(signature===published)return;
   published=signature;
   window.dispatchEvent(new Event("goxion:prorroga-estado"));
 }
 function sync(v,primary){
   latestView=v;latestPrimary=primary;
   const token=tokenNow(),c=v?.cliente,a=v?.estado_cuenta,q=v?.finanzas_b2?.calendario_financiero;
   const signature=JSON.stringify([token,c?.id,c?.estado,c?.pago_en_revision,c?.pago_revision_updated_at,
     a?.periodo,a?.estado,a?.publicable,a?.total_actual,a?.esta_pagado_periodo,a?.pago_en_revision,a?.fecha_corte,a?.fecha_pactada,
     v?.lecturas?.estado_cuenta,v?.staleReads?.includes?.("estado_cuenta"),v?.finanzas_b2?.modo,q?.cobrable,q?.comprobante_en_revision,
     Array.isArray(q?.cargos)?q.cargos.map(r=>[r.cargo_id,r.pagado,r.total_centavos,r.vence,r.fecha_pactada,r.prorroga_estado]):null,primary]);
   if(signature!==lastSignature){
     lastSignature=signature;readEpoch++;state=null;manualDue=null;lastRead=0;controls();
   }
   if(token&&c?.id&&!document.hidden&&navigator.onLine!==false&&Date.now()-lastRead>20000)void refresh();
 }
 async function open(){
   // Never open a stale offer; quote again using the current session.
   const token=tokenNow();
   await refresh(true);
   const item=eligible(latestView,latestPrimary);
   if(token!==tokenNow()||item?.kind!=="prorroga")return;
   if(item.requestMode==="auto")await openDialog();
   else await openReviewDialog();
 }
 async function openReviewDialog(){
   if(!state||!manualDue||!state.fecha_servidor||
     manualDue>=state.fecha_servidor||state.fecha_servidor>plus(manualDue,3)||state.acuerdo)return;
   document.getElementById("gx-prorroga-dialog")?.remove();
   const dialog=document.createElement("dialog");
   dialog.className="gx-prorroga-dialog";
   dialog.id="gx-prorroga-dialog";
   dialog.setAttribute("aria-labelledby","gx-prorroga-title");
   dialog.tabIndex=-1;
   const offer=state,due=manualDue,session=tokenNow(),epoch=readEpoch;
   const first=plus(offer.fecha_servidor,1);
   const last=plus(due,10);
   dialog.innerHTML='<div class="gx-prorroga-sheet">'+
     '<div class="gx-prorroga-kicker">SOLICITUD DE PRÓRROGA</div>'+
     '<button class="gx-prorroga-close" type="button" data-gx-close aria-label="Cerrar">'+
       '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 6L18 18M18 6L6 18"/></svg></button>'+
     '<h2 id="gx-prorroga-title">Propón una nueva fecha de pago.</h2>'+
     '<p>Tu pago ya venció. Puedes solicitar revisión hasta el tercer día de atraso. La fecha máxima es diez días después del vencimiento original y requiere autorización.</p>'+
     '<div class="gx-prorroga-line"><span>Fecha de vencimiento</span><strong data-gx-old></strong></div>'+
     '<label class="gx-prorroga-field"><span>¿Cuándo podrías pagar?</span>'+
       '<input type="date" data-gx-day required min="'+first+'" max="'+last+'" value="'+first+'"></label>'+
     '<label class="gx-prorroga-field"><span>Motivo (opcional)</span>'+
       '<input type="text" data-gx-reason maxlength="180" placeholder="Cuéntanos brevemente qué pasó"></label>'+
     '<p class="gx-prorroga-terms-copy">Enviar la solicitud no modifica el vencimiento, los recargos ni el estado de tu servicio. Te avisaremos si la prórroga es autorizada.</p>'+
     '<button class="gx-prorroga-activate" type="button" data-gx-submit>Enviar solicitud para revisión</button>'+
     '<div class="gx-prorroga-result" role="status" aria-live="polite"></div></div>';
   document.body.appendChild(dialog);
   dialog.querySelector("[data-gx-old]").textContent=label(due);
   const day=dialog.querySelector("[data-gx-day]");
   const reason=dialog.querySelector("[data-gx-reason]");
   const btn=dialog.querySelector("[data-gx-submit]");
   const result=dialog.querySelector(".gx-prorroga-result");
   dialog.querySelector("[data-gx-close]").addEventListener("click",()=>dialog.close());
   dialog.addEventListener("close",()=>{releaseScroll?.();dialog.remove()});
   btn.addEventListener("click",async()=>{
     if(session!==tokenNow()||epoch!==readEpoch||eligible(latestView,latestPrimary)?.requestMode!=="review"){result.textContent="Tu estado de pago cambió. Cierra y vuelve a consultar.";return;}
     const chosen=String(day.value||"");
     const parsed=new Date(chosen+"T00:00:00Z");
     if(!/^\d{4}-\d{2}-\d{2}$/.test(chosen)||
       !Number.isFinite(parsed.getTime())||
       parsed.toISOString().slice(0,10)!==chosen||chosen<=offer.fecha_servidor||
       chosen>plus(due,10)||offer.fecha_servidor>plus(due,3)){
       result.textContent="Selecciona una fecha futura, como máximo diez días después del vencimiento original.";return;
     }
     if(typeof window.notificarAdmin!=="function"){
       result.textContent="No fue posible conectar con Soporte. Inténtalo nuevamente.";return;
     }
     btn.disabled=true;
     result.textContent="Enviando tu solicitud…";
     const motivo=String(reason.value||"").replace(/[<>\r\n]/g," ").trim().slice(0,180);
     const mensaje="El cliente solicita revisión de una prórroga de pago (dentro de los tres días posteriores al vencimiento).\n"+
       "Vencimiento original: "+due+"\n"+
       "Nueva fecha propuesta: "+chosen+"\n"+
       "Motivo: "+(motivo||"No indicado")+"\n"+
       "Pendiente de autorización. NO modificar pagos ni vencimientos automáticamente.";
     try{
       await window.notificarAdmin("soporte","📅 Prórroga de pago · Por revisar",
         mensaje,"00f2fe","PRORROGA-"+due);
       btn.textContent="Solicitud enviada";
       result.textContent="Recibimos tu solicitud. Revisaremos la fecha propuesta y te confirmaremos si fue autorizada.";
     }catch(error){
       btn.disabled=false;
       result.textContent="No se pudo registrar la solicitud. Inténtalo nuevamente o comunícate con Soporte.";
     }
   });
   const unlock=lockBehindDialog(dialog);
   try{dialog.showModal();dialog.focus({preventScroll:true})}
   catch(error){unlock();dialog.remove();throw error}
 }
 async function refresh(force=false){
   const token=tokenNow();
   if(!token||!latestView?.cliente?.id){state=null;manualDue=null;activeToken="";controls();return;}
   if(flight){
     await flight.promise;
     if(token!==tokenNow())return;
     if(force||lastRead===0)return refresh(false);
     return;
   }
   if(!force&&Date.now()-lastRead<20000)return;
   const epoch=readEpoch,request={token,epoch,promise:null};
   flight=request;
   request.promise=(async()=>{
   try{
     const current=await action("mi_prorroga");
     let overdue=null;
     if(!current.acuerdo&&current.modo==="global"&&
       /^\d{4}-\d{2}-\d{2}$/.test(String(current.fecha_original||""))&&
       current.fecha_original<current.fecha_servidor)
       overdue=current.fecha_original;
     if(!current.acuerdo&&current.modo==="b2_multifecha"&&
       current.puede_solicitar!==true){
       // No inferir B2 de la fecha global: leer obligaciones verificadas.
       try{
         const details=await action("mi_estado");
         const quote=details.calendario_financiero;
         if(details.modo==="b2_multifecha"&&quote?.cobrable===true&&
           quote?.comprobante_en_revision!==true&&Array.isArray(quote.cargos)){
           const late=quote.cargos.filter(row=>row.pagado!==true&&
             Number(row.total_centavos)>0&&
             /^\d{4}-\d{2}-\d{2}$/.test(String(row.vence||""))&&
             row.vence<current.fecha_servidor&&
             !(row.prorroga_estado==="aprobada"&&
               row.fecha_pactada>=current.fecha_servidor))
             .sort((a,b)=>String(a.vence).localeCompare(String(b.vence)));
           overdue=late[0]?.vence||null;
         }
       }catch(error){
         console.warn("GOXION: no se confirmó vencimiento B2",String(error).slice(0,120));
       }
     }

     if(token!==tokenNow()||epoch!==readEpoch)return;
     state=current;manualDue=overdue;activeToken=token;lastRead=Date.now();controls();
   }catch(error){
     if(token!==tokenNow()||epoch!==readEpoch)return;
     console.warn("GOXION prórroga:",error.message);
     state=null;manualDue=null;activeToken="";lastRead=Date.now();controls();
   }
   })().finally(()=>{if(flight===request)flight=null});
   await request.promise;
   if(token===tokenNow()&&epoch!==readEpoch&&latestView?.cliente?.id)void refresh();
 }
 function renderQuote(dialog,quote){
   dialog.querySelector("[data-gx-protected]").textContent=money(quote.importe_pactado_centavos);
   dialog.querySelector("[data-gx-missed]").textContent=money(quote.importe_si_incumple_centavos);
   dialog.querySelector("[data-gx-mora]").textContent=money(quote.mora_si_incumple_centavos);
   dialog.querySelector("[data-gx-loyalty]").textContent=money(quote.lealtad_en_riesgo_centavos);
   dialog.querySelector("[data-gx-old]").textContent=label(quote.fecha_original);
   dialog.querySelector("[data-gx-new]").textContent=label(quote.fecha_pactada);
   dialog.querySelector("[data-gx-agreed-day]").textContent=label(quote.fecha_pactada);
   dialog.querySelector("[data-gx-next-day]").textContent=label(plus(quote.fecha_pactada,1));
 }
 async function openDialog(){
   if(!state?.puede_solicitar)return;
   document.getElementById("gx-prorroga-dialog")?.remove();
   const dialog=document.createElement("dialog");dialog.className="gx-prorroga-dialog";
   dialog.id="gx-prorroga-dialog";dialog.setAttribute("aria-labelledby","gx-prorroga-title");
   dialog.tabIndex=-1;
   const offer=state,session=tokenNow(),epoch=readEpoch;
   const stillValid=()=>session===tokenNow()&&epoch===readEpoch&&eligible(latestView,latestPrimary)?.requestMode==="auto";
   const minAvailable=offer.fecha_servidor>offer.fecha_original?
     plus(offer.fecha_servidor,1):plus(offer.fecha_original,1);
   const init=minAvailable;
   dialog.innerHTML='<div class="gx-prorroga-sheet">'+
     '<div class="gx-prorroga-kicker">FLEXIBILIDAD GOXION</div>'+
     '<button class="gx-prorroga-close" type="button" data-gx-close aria-label="Cerrar">'+
       '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 6L18 18M18 6L6 18"/></svg></button>'+
     '<h2 id="gx-prorroga-title">Un poco más de tiempo.</h2>'+
     '<p>Elige cuándo pagar. No habrá mora si cumples el acuerdo, pero la prórroga interrumpe tu racha y el descuento de lealtad.</p>'+
     '<label class="gx-prorroga-field"><span>Nueva fecha de pago</span><input type="date" data-gx-day min="'+
       minAvailable+'" max="'+offer.fecha_maxima+'" value="'+init+'" aria-describedby="gx-prorroga-date-error"></label>'+
     '<span id="gx-prorroga-date-error" class="gx-prorroga-date-error" role="alert" aria-live="polite" hidden></span>'+
     '<div class="gx-prorroga-line"><span>Fecha original</span><strong data-gx-old></strong></div>'+
     '<div class="gx-prorroga-line"><span>Acuerdo propuesto</span><strong data-gx-new></strong></div>'+
     '<div class="gx-prorroga-line gx-prorroga-main"><span>Si pagas en la nueva fecha</span><strong data-gx-protected></strong></div>'+
     '<div class="gx-prorroga-risk"><span class="gx-prorroga-risk-title">Si incumples el acuerdo, tu saldo estimado al día siguiente será</span>'+
       '<strong class="gx-prorroga-risk-total" data-gx-missed></strong>'+
       '<div class="gx-prorroga-risk-details" aria-label="Desglose del incumplimiento">'+
         '<div><span>Mora retroactiva</span><b data-gx-mora></b></div>'+
         '<div><span>Descuento de lealtad retirado (ya incluido)</span><b data-gx-loyalty></b></div>'+
       '</div>'+
     '</div>'+
     '<p class="gx-prorroga-terms-copy"><strong>Aviso importante:</strong> Si el pago no queda acreditado el <strong data-gx-agreed-day></strong>, a partir del <strong data-gx-next-day></strong> el acceso de este servicio podrá retirarse, previa verificación de comprobantes y pagos pendientes. Para recuperarlo deberás cubrir el saldo vencido y la mora aplicable (sin cargo administrativo adicional). El descuento de lealtad se pierde desde que aceptas la prórroga.</p>'+
     '<label class="gx-prorroga-consent"><input type="checkbox" data-gx-accept>'+
       '<span>Comprendo y acepto las condiciones del acuerdo.</span></label>'+
     '<button class="gx-prorroga-activate" type="button" data-gx-activate disabled>Aceptar y pactar fecha</button>'+
     '<div class="gx-prorroga-result" role="status" aria-live="polite"></div></div>';
   document.body.appendChild(dialog);
   const day=dialog.querySelector("[data-gx-day]"),btn=dialog.querySelector("[data-gx-activate]");
   const confirm=dialog.querySelector("[data-gx-accept]"),status=dialog.querySelector(".gx-prorroga-result");
   let quote=null,requestSerial=0;
   const dateError=dialog.querySelector("#gx-prorroga-date-error");
   const minDate=minAvailable;
   const maxDate=offer.fecha_maxima;
   const validDate=value=>{
     if(!/^\d{4}-\d{2}-\d{2}$/.test(value))return false;
     const parsed=new Date(value+"T00:00:00Z");
     return Number.isFinite(parsed.getTime())&&parsed.toISOString().slice(0,10)===value&&
       value>=minDate&&value<=maxDate;
   };
   const quoteFields=["data-gx-protected","data-gx-missed","data-gx-mora",
     "data-gx-loyalty","data-gx-new"];
   const clearQuote=()=>{
     quoteFields.forEach(name=>{
       const el=dialog.querySelector("["+name+"]");
       if(el)el.textContent="—";
     });
   };
   const showDateError=error=>{
     const invalid=Boolean(error);
     day.classList.toggle("is-invalid",invalid);
     day.setAttribute("aria-invalid",String(invalid));
     dateError.hidden=!invalid;
     dateError.textContent=error||"";
     if(invalid)clearQuote();
   };
   const update=async()=>{
     const thisRequest=++requestSerial;
     btn.disabled=true;quote=null;
     if(!stillValid()){status.textContent="Tu estado de pago cambió. Cierra y vuelve a consultar.";return;}
     if(!validDate(day.value)){
       status.textContent="";
       showDateError("Elige una fecha entre el "+label(minDate)+
         " y el "+label(maxDate)+". El límite es de 10 días desde el vencimiento original.");
       return;
     }
     showDateError("");
     status.textContent="Calculando importe…";
     try{
       const data=await action("cotizar_prorroga_auto",{
         cargo_id:offer.cargo_id,fecha_pactada:day.value});
       if(thisRequest!==requestSerial||!stillValid()||!validDate(day.value))return;
       quote=data.cotizacion;
       if(quote.fecha_pactada!==day.value)throw Error("La fecha calculada cambió. Vuelve a elegirla.");
       renderQuote(dialog,quote);
       status.textContent="";btn.disabled=!confirm.checked;
     }catch(e){
       if(thisRequest!==requestSerial)return;
       clearQuote();status.textContent=e.message;
     }
   };
   dialog.querySelector("[data-gx-close]").addEventListener("click",()=>dialog.close());
   dialog.addEventListener("close",()=>{releaseScroll?.();confirmKey=null;dialog.remove();});
   day.addEventListener("input",update);
   day.addEventListener("change",update);
   confirm.addEventListener("change",()=>btn.disabled=!confirm.checked||!quote||!validDate(day.value));
   btn.addEventListener("click",async()=>{
     if(!stillValid()){btn.disabled=true;status.textContent="Tu estado de pago cambió. Cierra y vuelve a consultar.";return;}
     if(!quote||!confirm.checked||!validDate(day.value)||
       quote.fecha_pactada!==day.value){
       await update();return;
     }
     btn.disabled=true;status.textContent="Confirmando tu acuerdo…";
     if(!confirmKey)confirmKey=crypto.randomUUID();
     try{
       const result=await action("activar_prorroga_auto",{
        cargo_id:offer.cargo_id,fecha_pactada:quote.fecha_pactada,
        clave_idempotencia:confirmKey,acepta_condiciones:true,confirma_importe:true});
       if(result.aprobacion!=="automatica"||result.estado!=="activo")
         throw Error("No pudimos confirmar el acuerdo.");
       if(session!==tokenNow()){dialog.close();return;}
       readEpoch++;
       state={...offer,puede_solicitar:false,acuerdo:{
         activo:true,estado:"activo",fecha_original:quote.fecha_original,
         fecha_pactada:quote.fecha_pactada}};
       controls();status.textContent="Acuerdo activado correctamente.";
       dialog.close();
       document.dispatchEvent(new CustomEvent("goxion:prorroga-activada",{detail:{demo}}));
       lastRead=0;
       refresh(true).catch(e=>console.warn("Actualización de prórroga:",String(e).slice(0,100)));
     }catch(e){status.textContent=e.message;btn.disabled=false;}
   });
   // Montar bloqueo ANTES de abrir el modal para impedir el salto de scroll.
   const unlock=lockBehindDialog(dialog);
   try{
     dialog.showModal();
     // El foco queda en el contenedor sin aro inicial; teclado sí conserva
     // el estilo de :focus-visible en controles al navegar.
     dialog.focus({preventScroll:true});
     await update();
   }catch(e){unlock();dialog.remove();throw e;}
 }
 document.addEventListener("visibilitychange",()=>{
   if(!document.hidden){lastRead=0;void refresh(true)}else controls();
 });
 window.addEventListener("offline",controls);
 window.addEventListener("online",()=>{lastRead=0;void refresh(true)});
 window.addEventListener("goxion:client-logout",()=>{
   readEpoch++;state=null;manualDue=null;activeToken="";latestView=null;latestPrimary="";
   lastRead=0;lastSignature="";controls();
 });
 window.GOXION_PRORROGA={refresh:()=>refresh(true),sync,presentation:eligible,open,demo};
})();
