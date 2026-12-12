/* Index 3.0 · Read-only account utilities and authorized extensions.
   No new calculation of charges or payment eligibility in the client. */
(() => {
 'use strict';
 const $=(q,p=document)=>p.querySelector(q);
 const esc=x=>String(x??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
 const fmt=new Intl.NumberFormat('es-MX',{style:'currency',currency:'MXN'});
 const money=n=>fmt.format(n/100);
 const valid=n=>Number.isSafeInteger(n)&&n>=0;
 const iso=s=>typeof s==='string'&&/^\d{4}-\d{2}-\d{2}$/.test(s)&&Number.isFinite(Date.parse(s+'T00:00:00Z'))&&new Date(s+'T00:00:00Z').toISOString().slice(0,10)===s;
 const plus=(s,n)=>new Date(Date.parse(s+'T00:00:00Z')+n*86400000).toISOString().slice(0,10);
 const df=new Intl.DateTimeFormat('es-MX',{day:'numeric',month:'short',year:'numeric',timeZone:'UTC'});
 const mf=new Intl.DateTimeFormat('es-MX',{month:'long',year:'numeric',timeZone:'UTC'});
 const date=s=>iso(s)?df.format(new Date(s+'T12:00:00Z')):'Fecha no disponible';
 const period=s=>typeof s==='string'&&iso(s.slice(0,7)+'-01')?mf.format(new Date(s.slice(0,7)+'-01T12:00:00Z')):String(s||'Periodo sin confirmar');
 const icon=(d)=>'<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">'+d+'</svg>';
 const icons={history:icon('<path d="M3 12a9 9 0 1 1 3 6.7M3 5v7h7m2-5v5l3 2"/>'),calendar:icon('<rect x="3" y="5" width="18" height="16" rx="2"/><path d="M3 10h18m-12-7v4m6-4v4m-3 6v5m-2.5-2.5h5"/>'),file:icon('<path d="M13 3H6a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V10zM13 3v7h7M12 12v6m-3-3 3 3 3-3"/>'),clock:icon('<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>'),bell:icon('<path d="M18 8a6 6 0 0 0-12 0c0 7-3 7-3 9h18c0-2-3-2-3-9M10 21h4"/>')};
 for(const k of ['history','calendar','file','clock','bell'])icons[k]=window.GX3_PULSO?.markup(k)||icons[k];
 const pulso=(name,fallback='file')=>window.GX3_PULSO?.markup(name)||icons[fallback]||'';
 const monthKey=s=>{
  const raw=String(s||'').trim();if(/^\d{4}-\d{2}/.test(raw)&&iso(raw.slice(0,7)+'-01'))return raw.slice(0,7)+'-01';
  const m=raw.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g,'').match(/^(enero|febrero|marzo|abril|mayo|junio|julio|agosto|septiembre|octubre|noviembre|diciembre)\s+(?:de\s+)?(\d{4})$/);
  if(!m)return null;return m[2]+'-'+String(['enero','febrero','marzo','abril','mayo','junio','julio','agosto','septiembre','octubre','noviembre','diciembre'].indexOf(m[1])+1).padStart(2,'0')+'-01';
 };
 const monthName=s=>{const name=period(s);return name.charAt(0).toUpperCase()+name.slice(1)};
 let historyPeriod='';
 const disclosure='<svg data-gx3-disclosure viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" aria-hidden="true"><path d="M5 12h14"/><path class="gx3-plus-vertical" d="M12 5v14"/></svg>';
 const detail=(id,heading,body)=>'<details class="gx3-details gx3-tool-detail" id="'+id+'"><summary><span>'+heading+'</span>'+disclosure+'</summary><div class="gx3-tool-body">'+body+'</div></details>';
 let current=null, quote=null, serial=0, extBusy=false;
 function history(ctx){
  const records=Array.isArray(ctx.cliente.historial_pagos)?ctx.cliente.historial_pagos:[],counts=new Map();
  for(const r of records)counts.set(r.id,(counts.get(r.id)||0)+1);
  return records.filter(r=>Number.isFinite(r.monto)&&r.monto>=0).map(r=>({...r,uniqueId:counts.get(r.id)===1,cents:Math.round(r.monto*100),period:r.periodo||r.fecha})).filter(r=>valid(r.cents)).sort((a,b)=>String(b.fecha_pago||b.period).localeCompare(String(a.fecha_pago||a.period)));
 }
 function totals(m,ctx){
  if(m.blocked||m.empty)return null;
  const e=ctx.estado;
  let pending,paid;
  if(m.b2){
   const rows=m.gr.flatMap(g=>g.cargos);
   if(!rows.length||!m.gr.every(g=>valid(g.centavos)))return null;
   pending=m.q?.periodos_abiertos>1?m.q.total_exigible_centavos:m.gr.reduce((a,g)=>a+g.centavos,0);
   // A paid row with no amount credited is unknown, not a fabricated zero.
   paid=rows.every(r=>valid(r.abono_pagado_centavos)&&(!r.pagado||r.abono_pagado_centavos>0))?rows.reduce((a,r)=>a+r.abono_pagado_centavos,0):null;
  }else{
   pending=e?.total_pendiente_centavos;
   if(!valid(pending))return null;
   const lines=Array.isArray(e.desglose)?e.desglose.filter(r=>r.tipo==='abono'):[];
   if(lines.length&&lines.every(r=>Number.isFinite(Number(r.monto))))paid=lines.reduce((a,r)=>a+Math.round(Math.abs(Number(r.monto))*100),0);
   else if(e.esta_pagado_periodo){
    const approved=history(ctx).filter(r=>r.estado==='pagado'&&monthKey(r.period)===monthKey(e.periodo));
    paid=approved.length?approved.reduce((a,r)=>a+r.cents,0):null;
   }else paid=0;
  }
  // La acreditación de paquetes sólo consta en los recibos del servidor.
  if(m.prepaid)pending=m.prepaid.due;
  return valid(pending)?{pending,paid:valid(paid)?paid:null}:null;
 }
 function scopeDates(m){
  if(m.blocked||m.suspended||m.pendingReview||m.settled||!m.allowed)return [];
  if(m.b2)return m.gr.filter(g=>g.centavos>0&&iso(g.fecha)&&g.fecha>=window.GX3_LIVE.today()).map(g=>({date:g.fecha,cents:g.centavos,services:[...new Set(g.cargos.filter(r=>!r.pagado&&r.total_centavos>0).map(r=>r.servicio))]}));
  return iso(m.when)&&m.when>=window.GX3_LIVE.today()&&valid(m.cents)?[{date:m.when,cents:m.cents,services:m.included.map(r=>r.name)}]:[];
 }
 function summary(m,ctx){
  const t=totals(m,ctx);
  if(!t||!(m.b2&&m.gr.length>1||t.paid>0||m.settled))return '';
  const total=t.paid===null?null:t.paid+t.pending, pct=total?100*t.paid/total:0;
  return '<section class="gx3-period" aria-label="Resumen del periodo"><h2>'+esc(m.q?.periodos_abiertos>1?'Saldo de periodos abiertos':ctx.periodoStr||'Periodo sin confirmar')+'</h2><div class="gx3-period-numbers">'+
   '<div><span>'+(m.prepaid?'Pagos ordinarios acreditados':'Acreditado')+'</span><strong class="'+(t.paid>0?'gx3-credit':'')+'">'+(t.paid===null?'—':esc(money(t.paid)))+'</strong></div><div><span>'+ (m.q?.periodos_abiertos>1||(m.b2&&m.prepaid)?'Exigible hoy':'Pendiente') +'</span><strong>'+esc(money(t.pending))+'</strong></div></div>'+
   (!m.prepaid&&total!==null&&total>0?'<div class="gx3-period-track" role="progressbar" aria-label="Importe acreditado" aria-valuemin="0" aria-valuemax="'+total+'" aria-valuenow="'+t.paid+'"><i style="width:'+pct.toFixed(3)+'%"></i></div>':'')+
   '</section>';
 }
 const states={pagado:'Acreditado',abono:'Abono acreditado',incompleto:'Pago incompleto',revision:'En revisión',rechazado:'Rechazado'};
 // A receipt is evidence of an explicitly accredited, uniquely identified movement,
 // never of a submitted image, a status fallback, or a calculated amount.
 function adjustmentExplanation(g){
  // Based on authoritative cents for exactly the displayed pending scope.
  const rows=g?.cargos?.filter(r=>!r.pagado&&r.total_centavos>0)||[];
  const keys=['base_centavos','descuento_centavos','descuento_comercial_centavos','abono_pagado_centavos','mora_centavos','total_centavos'];
  if(!rows.length||!rows.every(r=>keys.every(k=>valid(r[k]))))return '';
  const sum=k=>rows.reduce((n,r)=>n+r[k],0),base=sum(keys[0]),discount=sum(keys[1])+sum(keys[2]),abono=sum(keys[3]),mora=sum(keys[4]);
  if(!valid(g.centavos)||sum(keys[5])!==g.centavos||base-discount-abono+mora!==g.centavos||!(discount||abono||mora))return '';
  return reason(discount,abono,mora);
 }
 function reason(discount,abono,mora){
  const texts=[];
  if(discount)texts.push('Los descuentos ya están aplicados.');
  if(abono)texts.push('El abono acreditado ya se descontó del saldo.');
  if(mora)texts.push('La mora ya está incluida en el importe.');
  return texts.join(' ');
 }
 function globalExplanation(e,cents){
  if(!Array.isArray(e?.desglose)||!valid(cents))return '';
  const values=e.desglose.map(r=>({type:r.tipo,cents:typeof r.monto==='number'&&Number.isFinite(r.monto)?Math.round(r.monto*100):NaN}));
  if(!values.every(r=>Number.isSafeInteger(r.cents)&&['subtotal','total','descuento','abono','cargo'].includes(r.type)))return '';
  const sub=values.filter(r=>r.type==='subtotal'),total=values.filter(r=>r.type==='total');
  if(sub.length!==1||!valid(sub[0].cents)||total.some(r=>r.cents!==cents))return '';
  const adjustments=values.filter(r=>!['subtotal','total'].includes(r.type));
  if(!adjustments.every(r=>r.type==='cargo'?r.cents>=0:r.cents<=0)||sub[0].cents+adjustments.reduce((n,r)=>n+r.cents,0)!==cents)return '';
  const sum=k=>Math.abs(adjustments.filter(r=>r.type===k).reduce((n,r)=>n+r.cents,0));
  const discount=sum('descuento'),abono=sum('abono'),cargo=sum('cargo');
  // Global "cargo" need not be mora: never infer its cause.
  return [reason(discount,abono,0),cargo?'Los cargos indicados ya están incluidos.':''].filter(Boolean).join(' ');
 }
 function historyHTML(m,ctx){
  const rows=history(ctx);
  if(!rows.length)return detail('gx3-history',pulso('wallet','history')+'Mis pagos','<p class="gx3-tool-note">No hay movimientos registrados.</p>');
  const keys=[...new Set(rows.map(r=>monthKey(r.period)||'unknown'))].sort((a,b)=>a==='unknown'?1:b==='unknown'?-1:b.localeCompare(a));
  const selected=keys.includes(historyPeriod)?historyPeriod:keys[0],monthRows=rows.filter(r=>(monthKey(r.period)||'unknown')===selected);
  const recorded=monthRows.filter(r=>['pagado','abono'].includes(r.estado));
  const creditedSum=recorded.every(r=>r.uniqueId&&valid(r.cents))&&Number.isSafeInteger(recorded.reduce((n,r)=>n+r.cents,0))?recorded.reduce((n,r)=>n+r.cents,0):null;
  const body='<label class="gx3-sr-only" for="gx3-history-period">Periodo de mis pagos</label><select class="gx3-period-select" id="gx3-history-period">'+keys.map(k=>'<option value="'+esc(k)+'"'+(k===selected?' selected':'')+'>'+esc(k==='unknown'?'Periodo sin confirmar':monthName(k))+'</option>').join('')+'</select>'+
   '<ul class="gx3-history-list">'+monthRows.map((r,i)=>{
    const confirmed=['pagado','abono'].includes(r.estado)&&r.uniqueId,tone=confirmed?'good':r.estado==='rechazado'?'danger':r.estado==='revision'||r.estado==='incompleto'?'wait':'neutral';
    const names=Array.isArray(r.servicios)?r.servicios.filter(x=>typeof x==='string'&&x.trim()):[];
    const status=confirmed?states[r.estado]:['pagado','abono'].includes(r.estado)?'Acreditación sin verificar':states[r.estado]||'Estado no disponible';
    const day=iso(r.fecha_pago)?r.fecha_pago:null,dateLabel=day?(monthKey(day)===selected?date(day).replace(/\s+\d{4}$/,''):date(day)):'Fecha no confirmada';
    const mark=pulso(confirmed?'circle-check':r.estado==='rechazado'?'circle-x':tone==='wait'?'hourglass':'file-text','history');
    const id='gx3-mov-'+selected+'-'+i+'-'+String(r.id||'sin-id').replace(/[^a-zA-Z0-9_-]/g,'_');
    const heading='<span class="gx3-mov-symbol">'+mark+'</span><span class="gx3-mov-copy"><strong>'+esc(dateLabel)+'</strong><small>'+(names.length?names.length+(names.length===1?' servicio · ':' servicios · '):'')+esc(status)+'</small></span><b>'+esc(money(r.cents))+'</b>';
    // Service names are revealed only by the movement disclosure, not in the row.
    return '<li data-mov-tone="'+tone+'">'+(names.length?'<details class="gx3-movement" id="'+esc(id)+'"><summary>'+heading+disclosure+'</summary><ul class="gx3-mov-services">'+names.map(x=>'<li>'+esc(x)+'</li>').join('')+'</ul></details>':'<div class="gx3-mov-static">'+heading+'</div>')+'</li>';
   }).join('')+'</ul>'+
   (creditedSum!==null?'<div class="gx3-history-total"><span>Total acreditado</span><b>'+esc(money(creditedSum))+'</b></div>':'');
  return detail('gx3-history',pulso('wallet','history')+'Mis pagos',body);
 }
 function extensionHTML(m,ctx){
  const a=ctx.estado?.prorroga;
  if(!a?.ok||m.blocked||m.pendingReview||m.suspended||m.empty||m.settled)return '';
  const service=m.gr?.flatMap(g=>g.cargos).find(r=>r.cargo_id===a.cargo_id)?.servicio;
  const serviceLine=service&&(!extensionForCurrent(m,ctx)||m.choice?.todo||m.included?.length>1)?'<p class="gx3-extension-service">'+esc(service)+'</p>':'';
  if(a.acuerdo?.activo&&iso(a.acuerdo.fecha_pactada))return detail('gx3-extension',icons.clock+'Ver acuerdo de prórroga',
   serviceLine+'<div class="gx3-extension-dates"><div><span>Vencimiento original</span><strong>'+esc(date(a.fecha_original))+'</strong></div><div><span>Fecha acordada</span><strong>'+esc(date(a.acuerdo.fecha_pactada))+'</strong></div></div><p class="gx3-tool-note">Tu prórroga está aprobada. Paga dentro de la fecha acordada para evitar la mora por incumplimiento.</p>');
  
  if(!a.puede_solicitar)return '';
  if(!iso(a.fecha_original)||!iso(a.fecha_maxima)||!iso(a.fecha_servidor))return '';
  const min=plus(a.fecha_servidor>a.fecha_original?a.fecha_servidor:a.fecha_original,1);
  if(min>a.fecha_maxima)return '';
  return detail('gx3-extension',icons.clock+'Solicitar prórroga',
   serviceLine+'<p class="gx3-tool-note">Vencimiento: <strong>'+esc(date(a.fecha_original))+'</strong></p>'+
   '<label class="gx3-field">Nueva fecha <span id="gx3-ext-readable" class="gx3-date-readable">'+esc(date(min))+'</span><input lang="es-MX" id="gx3-ext-date" type="date" min="'+min+'" max="'+a.fecha_maxima+'" value="'+min+'" required></label>'+
   (a.puede_solicitar?'<div id="gx3-ext-quote" class="gx3-ext-quote" aria-live="polite">Consultando importe…</div><p class="gx3-tool-note">La prórroga interrumpe tu racha y el descuento de lealtad. Si incumples la fecha pactada, el acceso podrá retirarse tras verificar pagos y comprobantes.</p>':'<p class="gx3-tool-note">La solicitud necesita autorización. El saldo y vencimiento no cambian al solicitarla.</p>')+
   '<label class="gx3-check"><input id="gx3-ext-accept" type="checkbox"> Comprendo y acepto las condiciones.</label>'+
   '<button id="gx3-ext-submit" class="gx3-action-pill" type="button" disabled>'+'Aceptar fecha'+'</button><p id="gx3-ext-status" class="gx3-tool-note" role="status"></p>');
 }
 function extensionForCurrent(m,ctx){
  const id=ctx.estado?.prorroga?.cargo_id;
  return m.allowed&&(!m.b2||Boolean(id&&m.choice?.cargos?.some(c=>c.cargo_id===id)));
 }
 function toolsHTML(m,ctx,extension){
  const documents=window.GX3_DOCUMENTS?.render(m,ctx)||'';
  if(m.blocked)return '';
  const ds=scopeDates(m);
  const calendar=ds.length?detail('gx3-calendar',pulso('calendar-plus','calendar')+'Calendario de pagos',
    '<div class="gx3-calendar-list">'+ds.map(d=>'<div><span>'+esc(date(d.date))+'<small>'+esc(d.services.join(' · '))+'</small></span><b>'+esc(money(d.cents))+'</b></div>').join('')+'</div>'+
    '<button id="gx3-calendar-download" class="gx3-action-pill" type="button">Añadir '+(ds.length===1?'vencimiento':'vencimientos')+' al calendario</button><p class="gx3-tool-note">Abre el archivo de calendario para importar las fechas.</p>'):'';
  const alerts=detail('gx3-alerts',icons.bell+'Avisos de pago',
   '<p class="gx3-tool-note">Vencimientos y pagos vencidos. Tus preferencias se gestionan desde Mi Espacio.</p><a class="gx3-alert-link" href="./ayuda.html">Gestionar avisos</a>');
  return '<section aria-label="Herramientas de pago" class="gx3-tool-card">'+historyHTML(m,ctx)+calendar+extension+alerts+
   documents+'</section>';
 }
 function blobDownload(data,type,name){
  const url=URL.createObjectURL(new Blob([data],{type})),link=document.createElement('a');
  link.href=url;link.download=name;link.rel='noopener';document.body.append(link);link.click();link.remove();
  setTimeout(()=>URL.revokeObjectURL(url),60000);
 }
 function ical(dates){
  const plain=s=>String(s).replace(/\\/g,'\\\\').replace(/\r?\n/g,'\\n').replace(/;/g,'\\;').replace(/,/g,'\\,');
  const compact=s=>s.replace(/-/g,'');
  const stamp=new Date().toISOString().replace(/[-:]/g,'').replace(/\.\d+Z$/,'Z');
  const lines=['BEGIN:VCALENDAR','VERSION:2.0','PRODID:-//GOXION//Index//ES','CALSCALE:GREGORIAN'];
  for(const d of dates)lines.push('BEGIN:VEVENT','UID:goxion-'+compact(d.date)+'@goxion.local','DTSTAMP:'+stamp,'DTSTART;VALUE=DATE:'+compact(d.date),'DTEND;VALUE=DATE:'+compact(plus(d.date,1)),'SUMMARY:GOXION - Vencimiento','DESCRIPTION:'+plain('Importe pendiente: '+money(d.cents)+' MXN. '+d.services.join(', ')),'END:VEVENT');
  lines.push('END:VCALENDAR');
  // RFC 5545 content-line folding by UTF-8 octets, without splitting codepoints.
  return lines.map(line=>{let out='',n=0;for(const ch of line){const len=new TextEncoder().encode(ch).length;if(n+len>75){out+='\r\n ';n=1}out+=ch;n+=len}return out}).join('\r\n')+'\r\n';
 }
 async function extAction(action,datos={}){
  const core=window.GOXION_CORE;
  const r=await core.request('estado-financiero-b2-beta',{headers:{'Content-Type':'application/json'},body:JSON.stringify({accion:action,datos}),token:core.getClientToken(),tokenHeader:'X-Client-Token'});
  const {json}=await core.parseJSON(r);
  if(!r.ok||json?.ok!==true)throw Error(json?.error||'No se pudo completar.');
  return json;
 }
 function extControls(){
  const d=$('#gx3-ext-date'),btn=$('#gx3-ext-submit'),accept=$('#gx3-ext-accept');
  if(!d||!btn||!accept)return;
  const a=current?.ctx.estado?.prorroga;
  btn.disabled=current?.m.readReady===false||extBusy||!accept.checked||!d.checkValidity()||!iso(d.value)||(quote?.fecha_pactada!==d.value);
 }
 async function updateQuote(){
  const a=current?.ctx.estado?.prorroga,d=$('#gx3-ext-date'),out=$('#gx3-ext-quote');
  if(!a||!d||current?.m.readReady===false)return;
  const readable=$('#gx3-ext-readable');if(readable)readable.textContent=iso(d.value)?date(d.value):'Selecciona una fecha';
  const request=++serial;quote=null;extControls();
  if(!d.checkValidity()||!iso(d.value)){if(out)out.textContent='Selecciona una fecha permitida.';return}
  if(!a.puede_solicitar)return extControls();
  if(!out)return;
  out.textContent='Consultando importe…';
  try{
   const data=await extAction('cotizar_prorroga_auto',{cargo_id:a.cargo_id,fecha_pactada:d.value});
   if(serial!==request||!out.isConnected)return;
   const q=data.cotizacion;
   if(q?.fecha_pactada!==d.value||!valid(q.importe_pactado_centavos)||!valid(q.importe_si_incumple_centavos)||!valid(q.mora_si_incumple_centavos))throw Error('Importe no verificado.');
   quote=q;
   out.innerHTML='<div><span>Si cumples la fecha</span><strong>'+esc(money(q.importe_pactado_centavos))+'</strong></div><div><span>Si incumples (estimado)</span><strong>'+esc(money(q.importe_si_incumple_centavos))+'</strong></div><small>Mora incluida: '+esc(money(q.mora_si_incumple_centavos))+'</small>';
  }catch(e){if(serial===request&&out.isConnected)out.textContent=e.message}finally{extControls()}
 }
 async function submitExtension(){
  const a=current?.ctx.estado?.prorroga,day=$('#gx3-ext-date'),out=$('#gx3-ext-status'),btn=$('#gx3-ext-submit');
  if(!a||!day||!btn||btn.disabled||extBusy||current?.m.readReady===false)return;
  extBusy=true;extControls();out.textContent='Registrando…';
  try{
   await extAction('activar_prorroga_auto',{cargo_id:a.cargo_id,fecha_pactada:day.value,clave_idempotencia:crypto.randomUUID(),acepta_condiciones:true,confirma_importe:true});
   out.textContent='Acuerdo registrado.';btn.textContent='Registrado';
   window.dispatchEvent(new CustomEvent('goxion:realtime',{detail:{scope:'account_state'}}));
  }catch(e){out.textContent=e.message;extBusy=false;extControls()}
 }
 document.addEventListener('click',e=>{
  if(e.target.closest('.gx3-alert-link'))window.GX3_PULSO?.playIn($('#gx3-alerts summary'));
  const button=e.target.closest('button');if(!button||!current)return;
  if(current.m.readReady===false)return;
  if(button.id==='gx3-calendar-download'){const dates=scopeDates(current.m);if(dates.length){blobDownload(ical(dates),'text/calendar;charset=utf-8','GOXION-vencimientos.ics');window.GX3_PULSO?.playIn($('#gx3-calendar summary'));}}
  if(button.id==='gx3-ext-submit')submitExtension();
 });
 document.addEventListener('toggle',e=>{if(e.target.id==='gx3-extension'&&e.target.open){updateQuote()}},true);
 document.addEventListener('change',e=>{
  if(e.target.id==='gx3-history-period'){historyPeriod=e.target.value;window.GOXION_INDEX3?.redraw()}
  if(e.target.id==='gx3-ext-date')updateQuote();
  if(e.target.id==='gx3-ext-accept')extControls();

 });
 window.GX3_ACCOUNT_TOOLS={render(m,ctx){
  if(current?.ctx.cliente.id!==ctx.cliente.id){historyPeriod='';quote=null;}current={m,ctx};const extension=extensionHTML(m,ctx),nearPayment=extensionForCurrent(m,ctx);
  return {summary:summary(m,ctx),extension:nearPayment?extension:'',tools:toolsHTML(m,ctx,nearPayment?'':extension)}
 },readStateChanged(){window.GX3_DOCUMENTS?.hydrate();extControls();if(current?.m.readReady!==false&&$('#gx3-extension')?.open&&$('#gx3-ext-quote')&&!quote&&!extBusy)updateQuote()}, exports:{totals,scopeDates,ical,extensionHTML,extensionForCurrent,historyHTML,adjustmentExplanation,globalExplanation}};
})();
