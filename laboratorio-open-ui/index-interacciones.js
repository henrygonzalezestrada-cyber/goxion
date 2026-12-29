(() => {
 'use strict';
 const $=(q,p=document)=>p.querySelector(q);
 const esc=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
 const money=n=>Number(n/100).toLocaleString('es-MX',{style:'currency',currency:'MXN',minimumFractionDigits:2,maximumFractionDigits:2});
 const date=(s,mini=false)=>{
  if(!/^\d{4}-\d{2}-\d{2}$/.test(s||''))return 'Por confirmar';
  const d=new Date(s+'T12:00:00Z');
  if(!Number.isFinite(+d))return 'Por confirmar';
  return new Intl.DateTimeFormat('es-MX',{day:'numeric',month:mini?'short':'long',timeZone:'UTC'}).format(d);
 };
 const glyphs={
  // Calendar SVG and ring lift adapted from PulsoIcon (CityPulso, ISC).
  calendar:'<path class="gx3-lift" d="M8 2v3"/><path class="gx3-lift" d="M16 2v3"/><rect x="3" y="3" width="18" height="18" rx="2"/><path d="M3 9h18"/>',
  receipt:'<path d="M4 3a1 1 0 0 1 1-1l3 1.5L12 2l4 1.5L19 2a1 1 0 0 1 1 1v18a1 1 0 0 1-1 1l-3-1.5-4 1.5-4-1.5L5 22a1 1 0 0 1-1-1z"/><path class="gx3-draw" d="M8 8h6M8 12h8M8 16h5"/>',
  bank:'<path d="m3 9 9-5 9 5M5 11v6m5-6v6m4-6v6m5-6v6M3 20h18"/>',
  spark:'<path d="M12 3c.5 5 3.5 8 9 9-5 1-8 4-9 9-1-5-4-8-9-9 5-1 8-4 9-9Z"/>',
  pulse:'<path d="M2 12h5l2-5 4 10 2-5h7"/>',
  check:'<path d="m5 12 4 4L19 6"/>',
  dots:'<path d="M5 12h.01m7 0h.01m7 0h.01"/>',
  close:'<path d="M6 6l12 12M18 6L6 18"/>',
  add:'<path d="M5 12h14m-7-7v14"/>',
  info:'<circle cx="12" cy="12" r="9"/><path d="M12 11v5m0-8h.01"/>',
  headset:'<path d="M3 11a9 9 0 0 1 18 0v5a2 2 0 0 1-2 2h-3v-7h5M3 11h5v7H5a2 2 0 0 1-2-2v-5M21 17v1a4 4 0 0 1-4 4h-5"/>',
  'refresh-cw':'<path d="M3 12a9 9 0 0 1 15-7l3 3M21 3v5h-5M21 12a9 9 0 0 1-15 7l-3-3M3 21v-5h5"/>',
  pause:'<rect x="5" y="3" width="5" height="18" rx="1"/><rect x="14" y="3" width="5" height="18" rx="1"/>',
  play:'<path d="m6 4 14 8-14 8z"/>'
 };
 const icon=(k,klass='')=>window.GX3_PULSO?.markup(k==='receipt'?'receipt-text':k,klass)||'<svg '+(klass?'class="'+klass+'" ':'')+'viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">'+glyphs[k]+'</svg>';
 const more='<svg data-gx3-disclosure viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" aria-hidden="true"><path d="M5 12h14"/><path class="gx3-plus-vertical" d="M12 5v14"/></svg>';
 // Platform assets are the official Ayuda logos, not demo-only mappings.
 // Recognize plan names and legacy aliases from Mi Espacio's catalog.
 const paths=[
  [/netflix/,'netflix.PNG'],[/disney/,'disney.PNG'],
  [/hbo|warner|\bmax\b/,'hbo-max.PNG'],[/prime|amazon/,'prime-video.PNG'],
  [/youtube/,'youtube.PNG'],[/\bvix\b/,'vix.PNG'],[/crunchy\s*roll/,'crunchyroll.PNG'],
  [/google/,'google-one.PNG'],[/microsoft|\boffice\b|\b365\b/,'microsoft.PNG']
 ];
 const genericLogo=()=>'<span class="gx3-service-logo gx3-generic">'+icon('spark')+'</span>';
 const logo=name=>{
  const key=String(name??'').normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase();
  const entry=paths.find(([match])=>match.test(key));
  return entry?'<img class="gx3-service-logo" alt="" src="./logos/'+entry[1]+'">':genericLogo();
 };
 // A missing/corrupt image must keep the same geometry and never retry in a loop.
 document.addEventListener('error',e=>{
  const image=e.target;
  if(image?.matches?.('#gx3-screen img.gx3-service-logo'))image.outerHTML=genericLogo();
 },true);
 const official='./ayuda.html';
 let ctx,mounted=false,lastModal=null,proofScope='',returnTo='',refreshing=false,paused=document.documentElement.dataset.gx3Paused==='true';
 const openBlocks=new Set();
 const renderedBlocks=new Map();
 let readState='loading',lastVerified=0;
 const readReady=()=>readState==='ready'&&navigator.onLine!==false;
 const api=window.GOXION_INDEX3={paymentModel:null,mount,redraw,reported,beginRead,failRead,readReady,mixedProofScope,mixedPaymentScope};

 // A combined payment is only presented when the server supplies an exact
 // payable scope. Never add package amounts to an ordinary proof locally.
 function checkedPeriodScopes(e,cliente,b2,balance,q){
  const plan=e?.plan_pago_prepagos;
  const uuid=x=>/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(String(x||''));
  const month=x=>/^\d{4}-(0[1-9]|1[0-2])(?:-\d{2})?$/.test(String(x||''))?String(x).slice(0,7)+'-01':null;
  const pos=x=>Number.isSafeInteger(x)&&x>0;
  if(e?.plan_pago_prepagos_habilitado!==true||e.cliente_id!==cliente.id||!balance||balance.packages<=0||
   plan?.ok!==true||plan.solo_cotizacion!==true||plan.modo!==(b2?'b2':'mensual')||
   plan.total_exigible_centavos!==balance.due||plan.prepago_exigible_centavos!==balance.packages||
   plan.ordinario_exigible_centavos!==balance.due-balance.packages||!Array.isArray(plan.periodos))return [];
  const expected=new Map(),today=String(e.fecha_calculo||'');
  if(!/^\d{4}-\d{2}-\d{2}$/.test(today))return [];
  for(const r of balance.rows.filter(x=>x.exigible_hoy_centavos>0)){
   if(!uuid(r.adquisicion_id)||!month(r.proximo_cobro)||expected.has('prepago|'+r.adquisicion_id))return [];
   expected.set('prepago|'+r.adquisicion_id,{periodo:month(r.proximo_cobro),cents:r.exigible_hoy_centavos});
  }
  if(b2){
   if(!Array.isArray(q?.cargos)||q.total_exigible_centavos!==plan.ordinario_exigible_centavos)return [];
   for(const r of q.cargos){
    const due=r.prorroga_estado==='aprobada'&&r.fecha_pactada&&r.mora_centavos<=0?r.fecha_pactada:r.vence;
    if(r.pagado===true||!pos(r.total_centavos)||due>today)continue;
    if(!uuid(r.cargo_id)||!uuid(r.ciclo_id)||!month(r.periodo)||!/^\d{4}-\d{2}-\d{2}$/.test(String(due||''))||expected.has('acceso|'+r.cargo_id))return [];
    expected.set('acceso|'+r.cargo_id,{periodo:month(r.periodo),cents:r.total_centavos,ciclo:r.ciclo_id});
   }
  }else if(balance.ordinary>0){
   if(!uuid(cliente.id)||!month(e.periodo))return [];
   expected.set('mensual|'+cliente.id,{periodo:month(e.periodo),cents:balance.ordinary});
  }
  const periods=new Set(),scopes=[];
  let sum=0,packSum=0;
  for(const group of plan.periodos){
   if(!group||group.solo_cotizacion!==true||month(group.periodo)!==group.periodo||periods.has(group.periodo)||
    !pos(group.monto_centavos)||!Array.isArray(group.seleccion)||!group.seleccion.length||group.seleccion.length>80)return [];
   periods.add(group.periodo);
   let total=0,packages=0;const cycles=new Set(),seleccion=[];
   for(const item of group.seleccion){
    const key=item.origen_tipo+'|'+item.origen_id,real=expected.get(key);
    if(!real||real.periodo!==group.periodo||!pos(item.monto_centavos)||real.cents!==item.monto_centavos)return [];
    expected.delete(key);total+=real.cents;
    if(item.origen_tipo==='prepago')packages+=real.cents;
    if(real.ciclo)cycles.add(real.ciclo);
    seleccion.push({origen_tipo:item.origen_tipo,origen_id:item.origen_id,monto_centavos:item.monto_centavos});
   }
   if(total!==group.monto_centavos||packages!==group.prepago_centavos||total-packages!==group.ordinario_centavos||cycles.size>1)return [];
   sum+=total;packSum+=packages;
   if(packages>0)scopes.push({periodo:group.periodo,monto_centavos:total,seleccion,ruta:b2?'b2':'mensual',ciclo_id:cycles.size?[...cycles][0]:null});
  }
  if(expected.size||sum!==balance.due||packSum!==balance.packages)return [];
  return scopes.sort((a,b)=>a.periodo.localeCompare(b.periodo));
 }
 let mixedPeriod=null;
 function mixedPaymentScope(){const m=renderModel();return m?.allowed&&readReady()?m.mixed:null;}
 function checkedMixed(e,client,b2,balance){
  const a=e?.alcance_pago_mixto;
  if(b2||!balance||balance.packages<=0||!a||e.cliente_id!==client.id||
     !/^\d{4}-(0[1-9]|1[0-2])-01$/.test(String(a.periodo||''))||
     a.monto_centavos!==balance.due||!Array.isArray(a.seleccion)||!a.seleccion.length)return null;
  const seen=new Set(),ids=new Map(balance.rows.filter(r=>r.exigible_hoy_centavos>0).map(r=>[r.adquisicion_id,r.exigible_hoy_centavos]));
  let ordinary=0,packages=0;
  for(const x of a.seleccion){
   const k=x.origen_tipo+'|'+x.origen_id;
   if(seen.has(k)||!Number.isSafeInteger(x.monto_centavos)||x.monto_centavos<=0||
      !/^[0-9a-f-]{36}$/i.test(String(x.origen_id||'')))return null;
   seen.add(k);
   if(x.origen_tipo==='mensual'){if(x.origen_id!==client.id)return null;ordinary+=x.monto_centavos}
   else if(x.origen_tipo==='prepago'){if(ids.get(x.origen_id)!==x.monto_centavos)return null;ids.delete(x.origen_id);packages+=x.monto_centavos}
   else return null;
  }
  if(ids.size||ordinary!==balance.ordinary||packages!==balance.packages||ordinary+packages!==a.monto_centavos)return null;
  return {periodo:a.periodo,monto_centavos:a.monto_centavos,seleccion:a.seleccion.map(x=>({origen_tipo:x.origen_tipo,origen_id:x.origen_id,monto_centavos:x.monto_centavos}))};
 }
 function mixedProofScope(){
  const m=renderModel();
  if(!m?.mixed&&!proofScope.startsWith('mixed:'))return null;
  if(!m?.mixed||!m.allowed||!readReady()||lastModal!=='proof'||m.scope!==proofScope)return false;
  return m.mixed;
 }
 function renderModel(){
  if(!ctx)return null;
  const {estado:e,cliente}=ctx;
  const store=window.GOXION_B2_PREVIEW;
  const b2=e?.fuente_saldo==='obligaciones_b2'||store?.blocked||Boolean(store?.quote);
  const q=store?.quote;
  const prepaid=window.GOXION_FINANCIAL?.prepaidBalance?.(e);
  const scopes=checkedPeriodScopes(e,cliente,b2,prepaid,q);
  const mixed=scopes.length?(mixedPeriod==='native'?null:scopes.find(x=>x.periodo===mixedPeriod)||scopes[0]):checkedMixed(e,cliente,b2,prepaid);
  const packageDue=Boolean(prepaid?.packages>0);
  const suspended=e?.estado==='suspendido'||cliente.estado==='suspendido';
  const blocked=['failed','offline'].includes(readState)||ctx.blocked||prepaid===null||!e?.ok||e.publicable!==true||(b2&&(!q?.ok||q.cobrable!==true||store?.blocked||!api.paymentModel));
  const pendingReview=e?.pago_en_revision===true||q?.comprobante_en_revision===true||cliente.pago_en_revision===true;
  const rejected=!pendingReview&&cliente.pago_revision_estado==='rechazado';
  let choice=!blocked&&b2&&!mixed?.ruta?api.paymentModel.choice():null;
  const gr=!blocked&&b2?api.paymentModel.groups():[];
  const actionable=gr.filter(g=>g.centavos>0&&/^\d{4}-\d{2}-\d{2}$/.test(g.fecha));
  if(choice?.centavos>0&&!choice.todo&&!/^\d{4}-\d{2}-\d{2}$/.test(choice.fecha))choice=null;
  const overview=Boolean(!blocked&&!pendingReview&&!suspended&&choice?.overview);
  const cents=blocked?null:mixed?mixed.monto_centavos:b2?(overview?q.total_exigible_centavos:choice?.centavos??null):Number(e.total_pendiente_centavos);
  const periodSettled=b2?gr.length>0&&gr.every(g=>Number.isSafeInteger(g.centavos)&&g.centavos===0):Number.isSafeInteger(e.total_pendiente_centavos)&&e.total_pendiente_centavos===0;
  const settled=!blocked&&!suspended&&!pendingReview&&periodSettled&&!packageDue;
  const empty=!cliente.servicios?.length&&!prepaid?.rows.length;
  const packageDate=mixed&&!mixed.ruta&&prepaid.ordinary===0?prepaid.rows.filter(r=>r.exigible_hoy_centavos>0&&r.proximo_cobro).map(r=>r.proximo_cobro).sort()[0]:null;
  const when=packageDate||choice?.fecha||(!b2?e?.prorroga?.acuerdo?.activo&&e.prorroga.acuerdo.fecha_pactada?e.prorroga.acuerdo.fecha_pactada:e?.fecha_corte||e?.fecha_vencimiento||e?.vence||null:null);
  const isPartial=e?.pago_incompleto===true||Boolean(choice?.cargos.some(x=>x.abono_pagado_centavos>0));
  const late=Boolean(overview&&actionable.some(g=>g.fecha<window.GX3_LIVE.today()))||Boolean(choice?.cargos.some(x=>x.mora_centavos>0))||Boolean(when&&when<window.GX3_LIVE.today())||(!b2&&e?.estado==='vencido'&&!e?.prorroga?.acuerdo?.activo);
  const extended=Boolean(choice?.cargos.some(x=>x.prorroga_estado==='aprobada'&&x.fecha_pactada&&x.mora_centavos<=0)||(!b2&&e?.prorroga?.acuerdo?.activo&&when>=window.GX3_LIVE.today()));
  const allowed=!blocked&&!settled&&!suspended&&!pendingReview&&!empty&&Number.isSafeInteger(cents)&&cents>0&&
   (mixed?.ruta?(mixed.ruta==='b2'?b2&&store?.f3===true:!b2&&store?.mode==='global_legacy'):b2?Boolean(choice&&(when||choice.todo)):(e.codigo==='GLOBAL_VERIFICADO'&&e.fuente_saldo==='global_legacy'&&store?.mode==='global_legacy'&&(mixed||(!packageDue&&e.esta_pagado_periodo!==true))));
  const nextDate=b2?api.paymentModel?.nextPayment()?.fecha:null;
  const isOther=Boolean(b2&&choice&&!choice.todo&&when&&nextDate&&when!==nextDate);
  const label=blocked?'Saldo sin verificar':pendingReview?'Comprobante en revisión':suspended?'Cuenta suspendida':empty?'Sin servicios':settled?'Al corriente':mixed?(mixed.seleccion.some(x=>x.origen_tipo!=='prepago')?'Saldo combinado':'Saldo de paquetes'):packageDue&&!b2?'Saldo pendiente':overview?'Saldo exigible':choice?.todo?'Total del periodo':rejected?'Comprobante rechazado':late?'Pago vencido':isPartial?'Saldo pendiente':extended?'Prórroga activa':isOther?'Pago seleccionado':'Próximo pago';
  const tone=blocked||pendingReview?'wait':suspended?'danger':empty?'neutral':settled?'good':late||rejected?'danger':extended?'extension':'neutral';
  const dateLine=blocked?'No realices un pago hasta verificar el importe.':pendingReview?'':suspended?'Consulta con Soporte antes de pagar.':empty||settled?'':
    mixed?.ruta?'Periodo · '+mixed.periodo.slice(0,7):overview?actionable.filter(g=>g.fecha<=window.GX3_LIVE.today()).length+' vencimientos exigibles':choice?.todo?actionable.length+' vencimientos':when?(late?'Venció el ':extended?'Fecha acordada: ':'Vence el ')+date(when):'Fecha por confirmar';
  const packageContracts=new Set(prepaid?.rows.flatMap(r=>r.contratos||[])||[]);
  const ordinaryServices=(cliente.servicios||[]).filter(s=>!packageContracts.has(s.id));
  const included=(allowed&&choice?.cargos?.length?choice.cargos.map(row=>({name:row.servicio,extra:row.ordinal>1?'Perfil '+row.ordinal:'',amount:row.total_centavos})):ordinaryServices.map(s=>({name:s.nombre,extra:'',amount:allowed&&!b2&&Number.isFinite(s.monto)?Math.round(s.monto*100):null,base:!b2&&Array.isArray(e?.desglose)&&e.desglose.some(r=>r.tipo!=='subtotal'&&r.tipo!=='total')})));
  if(prepaid?.rows.length&&!b2)for(const row of prepaid.rows){const next=row.proximo_cobro;included.push({name:row.nombre||'Paquete',extra:row.exigible_hoy_centavos>0?(row.exigible_hoy_centavos<row.precio_paquete_centavos?'Saldo tras abono':'Paquete pendiente'):(next?'Próximo cobro · '+date(next):'Sin saldo pendiente'),amount:row.exigible_hoy_centavos})}
  if(mixed?.ruta){
   included.splice(0,included.length,...mixed.seleccion.map(x=>{
    const r=x.origen_tipo==='prepago'?prepaid.rows.find(y=>y.adquisicion_id===x.origen_id):q?.cargos?.find(y=>y.cargo_id===x.origen_id);
    return {name:r?.nombre||r?.servicio||(x.origen_tipo==='mensual'?'Servicios del periodo':'Paquete'),extra:r?.ordinal>1?'Perfil '+r.ordinal:'',amount:x.monto_centavos};
   }));
  }
  const proofPhase=pendingReview?'review':rejected||isPartial&&cliente.pago_revision_estado==='incompleto'?'correction':settled&&cliente.pago_revision_estado==='aprobado'?'approved':null;
  return {mixed,scopes,prepaid,b2,q,gr,choice,overview,when,pendingReview,blocked,rejected,suspended,settled,empty,allowed,label,tone,dateLine,included,cents,actionable,
   proofPhase,isPartial,readReady:readReady(),scope:mixed?'mixed:'+JSON.stringify(mixed):[cents,choice?.todo,when,...(choice?.cargos||[]).map(x=>x.cargo_id)].join('|')};
 }
 function service(s,showPrice=true){
  return '<li>'+logo(s.name)+'<div><strong>'+esc(s.name)+'</strong>'+(s.extra?'<small>'+esc(s.extra)+'</small>':'')+'</div>'+
   (showPrice&&Number.isSafeInteger(s.amount)?'<span class="gx3-service-price">'+esc(money(s.amount))+(s.base?'<small>Precio base</small>':'')+'</span>':'')+'</li>';
 }
 // Solo se compacta la presentación dentro del mismo vencimiento y estado.
 // No altera cargos, selección, beneficios, importes ni comprobantes.
 function groupLineItems(items){
  const groups=new Map();
  for(const [i,item] of items.entries()){
   // No mezclar acceso pagado y pendiente, precio desconocido o detalle
   // diferente. Una cantidad explícita heredada (x2) no se multiplica.
   const legacyMultiple=/(?:\(\s*x\s*\d+\s*\)|\s[x×]\s*\d+)$/i.test(item.name);
   const key=JSON.stringify([item.name,item.extra||'',item.base===true,Number.isSafeInteger(item.amount)?item.amount:null,legacyMultiple?i:null]);
   const group=groups.get(key);
   if(group)group.count++;
   else groups.set(key,{item,count:1});
  }
  return [...groups.values()].map(({item,count})=>count===1?item:{
   ...item,name:item.name+' ×'+count,amount:Number.isSafeInteger(item.amount)&&Number.isSafeInteger(item.amount*count)?item.amount*count:null
  });
 }
 function lineItems(items,amount){
  const rows=groupLineItems(items);
  return '<ul class="gx3-service-list">'+rows.map(s=>service(s,items.length>1||s.base||s.amount!==amount)).join('')+'</ul>';
 }
 const asService=r=>({name:r.servicio,extra:[r.ordinal>1?'Perfil '+r.ordinal:'',r.pagado?'Pagado':''].filter(Boolean).join(' · '),amount:r.pagado?null:r.total_centavos});
 function adjustments(cargos){
  return cargos.some(r=>['descuento_centavos','descuento_comercial_centavos','mora_centavos','abono_pagado_centavos'].some(k=>Number(r[k])!==0&&Number.isFinite(Number(r[k])))||
   (Number.isSafeInteger(r.base_centavos)&&r.base_centavos!==r.total_centavos));
 }

 function contextDetails(m){
  if(m.blocked||m.empty||m.mixed?.ruta)return '';
  let parts='';
  if(m.b2&&m.choice?.cargos?.length&&api.paymentModel){
   if(!adjustments(m.choice.cargos))return '';
   parts=api.paymentModel.breakdownHTML({cargos:m.choice.cargos,centavos:m.choice.centavos});
   parts=parts.replace('Total del grupo','Total seleccionado');
  }else if(Array.isArray(ctx.estado.desglose)){
   const original=ctx.estado.desglose;
   if(original.every(r=>r.tipo==='subtotal'||r.tipo==='total'))return '';
   parts='<dl class="gx3-money-list">'+original.map(row=>'<div class="'+(row.tipo==='total'?'is-total':Number(row.monto)<0?'is-discount':row.tipo==='cargo'?'is-surcharge':'')+'"><dt>'+esc(m.mixed&&row.tipo==='total'?'Subtotal de servicios':row.concepto)+'</dt><dd>'+(row.tipo==='cargo'&&row.monto>0?'+':'')+esc(money(Math.round(Number(row.monto)*100)))+'</dd></div>').join('')+(m.mixed?'<div><dt>Paquetes</dt><dd>'+esc(money(m.prepaid.packages))+'</dd></div><div><dt>Total seleccionado</dt><dd>'+esc(money(m.cents))+'</dd></div>':'')+'</dl>';
  }
  if(!m.b2&&!m.mixed&&parts&&m.allowed&&Number.isSafeInteger(m.cents)&&!ctx.estado.desglose.some(r=>r.tipo==='total'))parts=parts.replace('</dl>','<div class="is-total"><dt>Total a pagar</dt><dd>'+esc(money(m.cents))+'</dd></div></dl>');
  if(!parts)return '';
  return '<details id="gx3-breakdown" class="gx3-details"'+(openBlocks.has('gx3-breakdown')?' open':'')+'><summary>'+'Desglose'+more+'</summary>'+parts+'</details>';
 }
 // One obligation renders once: current scope in the hero/card; other
 // dates in the same surface, and groups in place when the whole cycle is chosen.
 function dateRow(g,m,selectable=false){
  const key='gx3-date-'+(g.key||g.fecha||'sin-fecha').replace(/[^a-zA-Z0-9-]/g,'');
  const state=api.paymentModel.groupState(g);
  const tone=state==='Pagado'?'good':state==='Vencido'?'danger':state.startsWith('Prórroga')?'extension':'neutral';
  const names=[...new Set(g.cargos.map(r=>r.servicio))];
  const mark=names.length===1?logo(names[0]):'<span class="gx3-logo-stack">'+names.slice(0,3).map(logo).join('')+'</span>';
  // In the summary a single service has its name/amount already; reveal
  // individual rows only for a group or for meaningful additional details.
  const summaryText=names.length===1?(names[0]+(g.cargos.length>1?(/(?:\(\s*x\s*\d+\s*\)|\s[x×]\s*\d+)$/i.test(names[0])?' · '+g.cargos.length+' accesos':' ×'+g.cargos.length):'')):g.cargos.length+' servicios';
  const canChoose=selectable&&g.centavos>0&&/^\d{4}-\d{2}-\d{2}$/.test(g.fecha);
  const hasItems=groupLineItems(g.cargos.map(asService)).length>1;
  const hasBreakdown=adjustments(g.cargos)&&g.centavos>0;
  const detail=(hasItems?lineItems(g.cargos.map(asService),g.centavos):'')+
   (hasBreakdown?api.paymentModel.breakdownHTML(g):'')+
   (canChoose?'<button class="gx3-select-pay" type="button" data-gx3-select="'+esc(g.key||g.fecha)+'">Elegir este pago</button>':'');
  const summary=mark+'<span class="gx3-date-copy"><strong>'+esc(summaryText)+'</strong><small>'+esc(date(g.fecha,true))+(tone==='danger'?' · <span class="gx3-date-state">Vencido</span>':tone==='extension'?' · <span class="gx3-date-state">Prórroga</span>':'')+'</small></span>'+
   '<b class="gx3-date-amount">'+(tone==='good'?'Pagado':esc(money(g.centavos)))+'</b>';
  // A single plain charge is a selection, not a disclosure. All of the
  // row is the tappable control; the amount and date stay visible.
  if(canChoose&&!hasItems&&!hasBreakdown){
   return '<button type="button" class="gx3-date-choice" data-date-tone="'+tone+'" data-gx3-select="'+esc(g.key||g.fecha)+'" aria-label="Elegir '+esc(summaryText)+', '+esc(date(g.fecha))+', '+esc(money(g.centavos))+'">'+
    mark+'<span class="gx3-date-copy"><strong>'+esc(summaryText)+'</strong><small>'+esc(date(g.fecha,true))+(tone==='danger'?' · Vencido':tone==='extension'?' · Prórroga':'')+'</small></span>'+
    '<span class="gx3-choice-end"><b class="gx3-date-amount">'+esc(money(g.centavos))+'</b><span>Elegir</span></span></button>';
  }
  if(!detail)return '<div class="gx3-date-static" data-date-tone="'+tone+'">'+summary+'</div>';
  return '<details id="'+key+'" class="gx3-date" data-date-tone="'+tone+'"'+(openBlocks.has(key)?' open':'')+'>'+
   '<summary>'+summary+more+'</summary><div class="gx3-date-detail">'+detail+'</div></details>';
 }
 function otherDates(m){
  if(!m.b2||m.gr.length<2||m.blocked||m.choice?.todo||!m.allowed)return '';
  const groups=m.gr.filter(g=>(g.key||g.fecha)!==(m.choice?.key||m.when));
  if(!groups.length)return '';
  return '<section class="gx3-other-dates" aria-label="Otros vencimientos"><h2>'+(groups.length===1?'Otro vencimiento':'Otros vencimientos')+'</h2>'+
   '<div class="gx3-dates">'+groups.map(g=>dateRow(g,m,true)).join('')+'</div></section>';
 }
 function allGroups(m){
  // A total-payment scope contains all pending charges. Paid groups stay
  // out of that scope, and the backend-owned cents remain unchanged.
  if(m.choice?.todo&&m.allowed){
   const selectedIds=new Set(m.choice.cargos.map(r=>r.cargo_id));
   return m.gr.map(g=>{
    const pending=g.cargos.filter(r=>selectedIds.has(r.cargo_id));
    if(!pending.length)return '';
    return '<div class="gx3-all-group"><h2>'+esc(date(g.fecha,true))+'</h2>'+lineItems(pending.map(asService),m.cents)+'</div>';
   }).join('');
  }
  return '';
 }
 function finance(m,extension=""){
  if(m.blocked||(!m.included.length&&!m.scopes?.length))return '';
  const multi=m.b2&&m.gr.length>1;
  const current=m.mixed?.ruta?lineItems(m.included,m.cents):m.choice?.todo&&m.allowed?allGroups(m):
   (multi&&!m.allowed?'<div class="gx3-dates">'+m.gr.map(g=>dateRow(g,m,m.overview)).join('')+'</div>':lineItems(m.allowed&&m.b2?m.included.concat((m.gr.find(g=>(g.key||g.fecha)===(m.choice?.key||m.when))?.cargos||[]).filter(r=>r.pagado).map(asService)):m.included,m.cents));
  const total=!m.mixed?.ruta&&m.allowed&&m.q?.periodos_abiertos>1?'<button id="gx3-all" class="gx3-select-all" type="button" data-gx3-select="">Ver saldo exigible · '+esc(money(m.q.total_exigible_centavos))+'</button>':!m.mixed?.ruta&&m.allowed&&m.q?.cobrable===true&&m.q?.permite_pago_total!==false&&m.actionable.length>1?
   '<button id="gx3-all" class="gx3-select-all" type="button" data-gx3-select="'+(m.choice?.todo?'':'todo')+'">'+
   (m.choice?.todo?'Volver al próximo pago':'Seleccionar todo · '+esc(money(m.actionable.reduce((n,g)=>n+g.centavos,0))))+'</button>':'';
  const actions=m.allowed?'<div class="gx3-payment-cluster"><button class="gx3-pay" type="button" id="gx3-proof">'+icon('receipt')+'Ya realicé mi pago</button><button class="gx3-proof" type="button" id="gx3-pay">'+icon('bank')+'Datos para pagar</button></div>':'';
  return '<section class="gx3-financial gx3-services" aria-label="Estado de cuenta"><div id="gx3-current" class="gx3-current">'+current+(multi&&!m.allowed?'':contextDetails(m))+actions+extension+'</div>'+
   (m.mixed?.ruta?'':otherDates(m))+total+(m.pendingReview||m.suspended?'':(m.scopes||[]).filter(x=>x.periodo!==m.mixed?.periodo).map(x=>'<button class="gx3-select-all" type="button" data-gx3-mixed-period="'+esc(x.periodo)+'">Elegir periodo '+esc(x.periodo.slice(0,7))+' · '+esc(money(x.monto_centavos))+'</button>').join('')+(m.b2&&m.mixed?.ruta&&m.gr.some(g=>g.centavos>0)?'<button class="gx3-select-all" type="button" data-gx3-mixed-period="native">Ver otros pagos de servicios</button>':''))+'</section>';
 }
 function tracker(m){
  if(!m.proofPhase||m.blocked)return '';
  const phase=m.proofPhase;
  const correction=phase==='correction';
  const review=phase==='review';
  const trackerTone=phase==='approved'?'good':m.rejected?'danger':'wait';
  const steps=review?['Recibido','En validación','Acreditado']:correction?['Recibido','Revisado',m.isPartial?'Abono':'Por corregir']:['Recibido','Validado','Acreditado'];
  const states=review?['done','current','pending']:correction?['done','done','current']:['done','done','done'];
  const phaseCopy=review?'No necesitas reenviar tu comprobante.':correction?(String(ctx.cliente.pago_revision_mensaje||'').trim()||(m.isPartial?'El abono ya se ha aplicado al saldo pendiente.':'Revisa la observación antes de enviar otro comprobante.')):'El pago ya fue aplicado.';
  return '<section class="gx3-tracker gx3-step-tracker" data-tracker-tone="'+trackerTone+'" aria-label="Seguimiento del comprobante">'+
   '<ol class="gx3-steps" aria-label="Etapas del comprobante">'+steps.map((label,i)=>'<li data-step="'+states[i]+'"'+(states[i]==='current'?' aria-current="step"':'')+'><span class="gx3-step-symbol">'+(states[i]==='done'?icon('check'):states[i]==='current'?icon(review?'clock':'info'):'<i></i>')+'</span><span>'+esc(label)+'</span></li>').join('')+'</ol>'+
   '<p class="gx3-step-note">'+esc(phaseCopy)+'</p></section>';
 }
 function other(m,hasPeriod){
  return '<details id="gx3-other" class="gx3-details gx3-other gx3-tool-detail"'+(openBlocks.has('gx3-other')?' open':'')+'><summary id="gx3-account-summary"><span>'+icon('info')+'Datos de tu cuenta</span>'+more+'</summary><div>'+
   (ctx.cliente.folio?'<p>Folio <strong>'+esc(ctx.cliente.folio)+'</strong></p>':'')+(hasPeriod?'':'<p>Periodo <strong>'+esc(ctx.periodoStr||'Por confirmar')+'</strong></p>')+
   '<a href="'+official+'">Ir a Mi Espacio</a></div></details>';
 }
 function accountUtilities(m,hasPeriod){
  return '<section class="gx3-tool-card gx3-account-card" aria-label="Cuenta y soporte">'+
   other(m,hasPeriod)+'<a class="gx3-tool-row gx3-support" id="gx3-support" href="'+official+'#soporte">'+icon('headset')+'<span>Soporte</span></a></section>';
 }
 function motionControl(){
  return icon(paused?'play':'pause')+'<span>'+(paused?'Reanudar fondo':'Pausar fondo')+'</span>';
 }
 function accountFooter(m){
  return '<footer class="gx3-footer" data-blocked="'+m.blocked+'">'+
   (!m.blocked?'<div class="gx3-freshness"><span role="status">'+esc(readState==='refreshing'?'Actualizando…':lastVerified?'Actualizado · '+verifiedTime():'Consulta pendiente')+'</span><button id="gx3-update" type="button"'+(refreshing?' disabled aria-busy="true"':'')+' aria-label="Actualizar estado de cuenta" title="Actualizar estado de cuenta">'+icon('refresh-cw')+'</button></div>':'')+
   '<button id="gx3-motion" type="button" aria-pressed="'+paused+'">'+motionControl()+'</button></footer>';
 }
 function draw(m){
  if(!m)return;
  let screen=$('#gx3-screen');
  if(!screen){
   screen=document.createElement('div');screen.id='gx3-screen';screen.tabIndex=-1;screen.dataset.tone=m.tone;
   $('#app').append(screen);
  }
  if(screen.dataset.tone!==m.tone)screen.dataset.tone=m.tone;
  screen.dataset.readState=readState;
  const active=document.activeElement;
  const focused=active?.id;
  const selectedFocus=document.activeElement?.dataset?.gx3Select;
  const extras=window.GX3_ACCOUNT_TOOLS?.render(m,ctx)||{};
  const compactLabel=m.choice?.todo?'Periodo':m.when?((m.label==='Pago vencido'?'Vencido · ':m.label==='Prórroga activa'?'Prórroga · ':m.rejected?'Rechazado · ':'Vence · ')+date(m.when,true)):'Fecha por confirmar';
  const owner=String(ctx.cliente.nombre||'Tu cuenta').split(' · ')[0];
  // Long titles and long names retain their own row instead of competing
  // with the close control. The semantic heading exists exactly once.
  const showPrice=m.allowed||m.overview;
  const inlineLabel=showPrice&&owner.length<=14&&m.label.length<=20;
  const positive=m.settled&&!m.empty&&!m.rejected&&m.readReady;
  const heroLabel=positive?'Nada por aquí, nada por allá.':m.settled&&!m.readReady?'Verificando saldo':m.label;
  const capsule=positive?'$0.00 pendientes':m.allowed&&m.when&&!m.choice?.todo?(m.label==='Prórroga activa'?'Acordado · ':m.label==='Pago vencido'?'Venció · ':'Vence · ')+date(m.when):m.dateLine;
  const blocks=[
   ['header','<header class="gx3-top gx3-header" data-inline-label="'+inlineLabel+'"><div class="gx3-head-cover" aria-hidden="true"></div><div class="gx3-header-copy"><div class="gx3-owner"><strong>'+esc(owner)+'</strong></div><div class="gx3-morph-host" aria-hidden="true"></div>'+(m.allowed?'<span class="gx3-compact-label" aria-hidden="true">'+esc(compactLabel)+'</span>':'')+'</div>'+(inlineLabel?'<h1 id="gx3-pay-title" class="gx3-pay-label">'+esc(m.label)+'</h1>':'')+'<a class="gx3-space gx3-standard-close" id="gx3-exit" href="'+official+'" aria-label="Volver a Mi Espacio">'+icon('close')+'</a></header>'],
   ['stage','<div class="gx3-stage" data-positive="'+positive+'" data-has-price="'+showPrice+'" data-inline-label="'+inlineLabel+'"><section class="gx3-hero" aria-labelledby="gx3-pay-title" id="gx3-hero" tabindex="-1"><div class="gx3-hero-copy" aria-live="polite">'+
    (inlineLabel?'':'<h1 id="gx3-pay-title" class="'+(m.allowed?'':'gx3-title-large gx3-anchor-value')+'">'+(positive?'<span class="gx3-positive-phrase">Nada por aquí,<br>nada por allá.</span>':esc(heroLabel))+'</h1>')+
    (showPrice?'<div class="gx3-amount gx3-anchor-value" data-wide="'+(money(m.cents).length>9)+'"><strong>'+esc(money(m.cents))+'</strong><small>MXN</small></div>':'')+
    (capsule?'<p class="gx3-due">'+(m.blocked?'':icon(positive?'sparkles':m.pendingReview?'receipt':m.suspended?'shield-alert':'calendar'))+esc(capsule)+'</p>':'')+'</div></section></div>'],
   ['tracker',tracker(m)],
   ['finance',finance(m,extras.extension)],
   ['retry',m.blocked?'<div class="gx3-actions"><button class="gx3-pay" id="gx3-retry" type="button"'+(refreshing?' disabled':'')+'>'+(refreshing?'Consultando…':'Reintentar consulta')+'</button>'+(connectionWarning()?'<p class="gx3-connection-warning" role="status">'+esc(connectionWarning())+'</p>':'')+'</div>':''],
   ['period',extras.summary||''],['tools',extras.tools||''],['other',accountUtilities(m,Boolean(extras.summary))],
   ['footer',accountFooter(m)]];
  // Reconcile stable sections; preserve open details, focus and compositor layers.
  for(const d of screen.querySelectorAll('details[id]')){
   if(d.open&&d.dataset.gx3Closing!=='true')openBlocks.add(d.id);else openBlocks.delete(d.id);
  }
  let preceding=null;
  for(const [key,html] of blocks){
   const old=renderedBlocks.get(key);
   if(!html){old?.node.remove();renderedBlocks.delete(key);continue;}
   const canonical=html.replace(/(<details\b[^>]*?)\sopen(?=[ >])/g,'$1');
   let node=old?.node;
   if(!node?.isConnected||old.html!==canonical){
    const t=document.createElement('template');t.innerHTML=html;const next=t.content.firstElementChild;
    if(!next)continue;
    for(const d of next.querySelectorAll('details[id]'))d.open=openBlocks.has(d.id);
    if(next.matches('details[id]'))next.open=openBlocks.has(next.id);
    if(node?.isConnected)node.replaceWith(next);
    node=next;renderedBlocks.set(key,{html:canonical,node});
   }
   const expected=preceding?preceding.nextElementSibling:screen.firstElementChild;
   if(node!==expected)screen.insertBefore(node,expected);
   preceding=node;
  }
  document.documentElement.classList.add('gx3-shell-ready');
  if(!active?.isConnected&&focused&&focused!=='gx3-hero')($('#'+CSS.escape(focused),screen)||(focused==='gx3-retry'?$('#gx3-update',screen):null))?.focus({preventScroll:true});
  if(!active?.isConnected&&selectedFocus!==undefined){
   const target=screen.querySelector('[data-gx3-select="'+CSS.escape(selectedFocus)+'"]');
   (target?.disabled?target.closest('details')?.querySelector('summary'):target)?.focus({preventScroll:true});
  }
  for(const control of screen.querySelectorAll('#gx3-proof,#gx3-pay,[data-gx3-select],#gx3-calendar-download')){
   control.disabled=!readReady();
  }
  window.GX3_ACCOUNT_TOOLS?.readStateChanged();installSearch();updateTicket();enhanceDetails();
  window.GX3_MOTION?.bind(screen);
  window.GX3_PULSO?.bind(screen);
 }
 function verifiedTime(){
  if(!lastVerified)return '';
  return new Intl.DateTimeFormat('es-MX',{day:'numeric',month:'short',hour:'numeric',minute:'2-digit',timeZone:'America/Mexico_City'}).format(new Date(lastVerified));
 }
 function connectionWarning(){
  if(refreshing)return 'Consultando el saldo…';
  if(readState==='offline')return 'Sin conexión.'+(lastVerified?' Última consulta: '+verifiedTime():'');
  if(readState==='failed')return 'No pudimos actualizar.'+(lastVerified?' Última consulta: '+verifiedTime():'');
  return '';
 }
 function beginRead(){
  refreshing=true;
  if(mounted){if(!['failed','offline','unverified'].includes(readState))readState='refreshing';redraw()}
 }
 function failRead(kind='failed'){
  refreshing=false;
  readState=kind;
  if(!ctx)ctx={cliente:{nombre:'Tu cuenta',folio:'',servicios:[]},periodoStr:'',estado:null,blocked:true};
  mounted=true;redraw();
  if(lastModal==='bank')window.cerrarDatosPago?.(null,true);
  if(lastModal==='proof'){
   const out=$('#gx3-proof-connection');if(out){out.hidden=false;out.textContent='No podemos verificar el saldo. Conserva la imagen y vuelve a consultar antes de enviarla.'}
  }
  return false;
 }
 function mount(input){
  if(ctx?.cliente?.id!==input?.cliente?.id)mixedPeriod=null;
  ctx=input;mounted=true;refreshing=false;
  if(navigator.onLine===false)return failRead('offline');
  readState='ready';
  const m=renderModel();
  if(m?.blocked)readState='unverified';
  else lastVerified=Date.now();
  redraw();
  if(lastModal==='proof'){
   const out=$('#gx3-proof-connection');
   const validScope=readReady()&&m?.allowed&&m.scope===proofScope;
   if(out){out.hidden=validScope;out.textContent=validScope?'':'El saldo no coincide o aún no está verificado. Cierra y vuelve a consultar.'}
  }
  return readReady();
 }
 function redraw(){
  if(!mounted||!$('#app'))return;
  const m=renderModel();if(!m)return;
  draw(m);
 }
 function select(value){
  const m=renderModel();
  if(!readReady()||!(m?.allowed||m?.overview)||!api.paymentModel?.select(value))return;
  redraw();
  // Selection is explicit and changes only the current scope, never submits.
  const action=$('#gx3-proof');
  action?.focus({preventScroll:true});
  // Keep the selected scope visible without an accordion's old focus
  // dragging the document underneath the morph.
  if(window.scrollY>0)window.scrollTo({top:0,behavior:matchMedia('(prefers-reduced-motion: reduce)').matches?'instant':'smooth'});
 }
 // Laboratorio V12. Durante un cambio de pestaña, el archivo permanece en su input original.
 let ticket='',bankId='',lastOwner='';
 const identity=m=>JSON.stringify([ctx.cliente.id,ctx.clienteKey,ctx.estado?.periodo,ctx.periodoStr,m.cents,m.scope]);
 const validTicket=m=>readReady()&&m?.allowed&&identity(m)===ticket;
 const proof=$('#payment-modal'),file=$('#file-input'),bank=$('#bank-modal');
 const busy=()=>proof.matches('.is-sending,.is-success');
 function updateTicket(){
  const stale=lastModal&&!validTicket(renderModel());
  for(const b of document.querySelectorAll('.ix-money'))b.disabled=!!stale;
  if(lastModal==='bank'){
   $('#ix-warning').hidden=!stale;
   $('#gx-bank-list').inert=!!stale;
  }
 }
 function rememberBank(){
  const current=$('#gx-bank-list .is-active');
  if(current)bankId=current.dataset.bank
 }
 function restoreBank(){
  const list=$('#gx-bank-list');
  const card=[...list.querySelectorAll('.gx-wallet-card')].find(x=>x.dataset.bank===bankId);
  if(!card)return;
  const a=list.getBoundingClientRect(),b=card.getBoundingClientRect();
  list.scrollTo({left:list.scrollLeft+b.left-a.left-(a.width-b.width)/2,behavior:'instant'})
 }
 function syncAttachment(){
  const tab=bank.querySelector('[data-gx3-sheet="proof"]');
  tab.toggleAttribute('data-attached',!!file.files.length);
  tab.setAttribute('aria-label',file.files.length?'Comprobante adjunto':'Comprobante')
 }
 const warning=document.createElement('p');warning.id='ix-warning';warning.hidden=true;
 warning.setAttribute('role','status');warning.textContent='Revisa el saldo actualizado antes de transferir.';
 $('#gx-bank-list').before(warning);
 for(const amount of [$('#gx-bank-amount'),$('#gx3-proof-amount')]){
  const btn=document.createElement('button');btn.className='ix-money';btn.type='button';btn.setAttribute('aria-label','Copiar importe exacto');
  btn.innerHTML='<svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><rect x="8" y="8" width="13" height="13" rx="3"/><path d="M4 16a2 2 0 0 1-1-2V6a3 3 0 0 1 3-3h8a2 2 0 0 1 2 1"/></svg>';
  const line=document.createElement('div');line.className='ix-amount';amount.before(line);line.append(amount,btn);
  btn.onclick=async()=>{
   const m=renderModel();
   if(!lastModal||!validTicket(m))return updateTicket();
   const raw=(m.cents/100).toFixed(2);
   try{
    await navigator.clipboard.writeText(raw);
    btn.classList.add('ix-ok');setTimeout(()=>btn.classList.remove('ix-ok'),1400);
    window.mostrarToastPago('Importe copiado · '+money(m.cents))
   }catch{
    const range=document.createRange();range.selectNodeContents(amount);
    const sel=getSelection();sel.removeAllRanges();sel.addRange(range);
    window.mostrarToastPago('Mantén pulsado el importe para copiarlo.',true)
   }
  }
 }
 // Buscar solo en los movimientos cargados por la cuenta activa.
 function installSearch(){
  const period=$('#gx3-history-period');
  if(!period||!ctx?.cliente?.historial_pagos?.length)return;
  const existing=$('#ix-query');if(existing){if(existing.value)existing.oninput();return}
  const list=$('#gx3-history .gx3-history-list'),total=$('#gx3-history .gx3-history-total');
  const panel=document.createElement('div');panel.className='ix-search';
  panel.innerHTML='<input id="ix-query" autocomplete="off" type="search" aria-label="Buscar en todos los meses" placeholder="Buscar importe, mes o estado"><div role="status"></div><ul hidden></ul>';
  period.before(panel);
  const field=panel.firstChild,info=field.nextSibling,out=panel.lastChild;
  const normalize=s=>s.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g,'').replace(/[$,]/g,'').trim();
  field.oninput=()=>{
   const term=normalize(field.value);
   period.hidden=!!term;list.hidden=!!term;if(total)total.hidden=!!term;
   out.hidden=!term;out.replaceChildren();info.textContent='';
   if(!term)return;
   const rows=ctx.cliente.historial_pagos,counts=new Map();
   for(const r of rows)counts.set(r.id,(counts.get(r.id)||0)+1);
   const labels={pagado:'Acreditado',abono:'Abono acreditado',incompleto:'Pago incompleto',revision:'En revisión',rechazado:'Rechazado'};
   for(const r of rows){
    if(!Number.isFinite(r.monto)||r.monto<0||!Number.isSafeInteger(Math.round(r.monto*100)))continue;
    const key=String(r.periodo||r.fecha||'').slice(0,7)+'-01';
    const op=[...period.options].find(x=>x.value===key)||[...period.options].find(x=>x.value==='unknown');
    if(!op)continue;
    const state=['pagado','abono'].includes(r.estado)&&counts.get(r.id)!==1?'Acreditación sin verificar':labels[r.estado]||'Estado no disponible';
    const price=money(Math.round(r.monto*100));
    const day=/^\d{4}-\d\d-\d\d$/.test(r.fecha_pago||'')?r.fecha_pago.split('-').reverse().join('/'):'';
    const detail=[day,state].filter(Boolean).join(' · ');
    const hay=normalize([op.text,price,detail,key.slice(0,7)].join(' '));
    if(!term.split(/\s+/).every(word=>hay.includes(word)))continue;
    const li=document.createElement('li'),b=document.createElement('button'),label=document.createElement('span'),sub=document.createElement('small'),value=document.createElement('b');
    b.type='button';label.textContent=op.text;sub.textContent=detail;value.textContent=price;label.append(sub);b.append(label,value);li.append(b);out.append(li);
    b.onclick=()=>{
     field.value='';field.oninput();period.value=op.value;
     period.dispatchEvent(new Event('change',{bubbles:true}));
     $('#gx3-history-period')?.focus({preventScroll:true})
    }
   }
   info.textContent=out.children.length===1?'1 movimiento · Toca para ver el mes':out.children.length?out.children.length+' movimientos · Toca para ver el mes':'Sin coincidencias en los meses cargados'
  }
 }
 // Cambiar sin soltar el archivo actual hasta validar el reemplazo local.
 const change=$('.btn-change-img'),replacement=document.createElement('input');
 replacement.type='file';replacement.accept=file.accept;replacement.hidden=true;replacement.setAttribute('aria-label','Reemplazar imagen');
 proof.append(replacement);
 change.onclick=()=>{
  if(lastModal!=='proof'||busy()||!validTicket(renderModel()))return;
  replacement.value='';replacement.click()
 };
 replacement.onchange=async()=>{
  const next=replacement.files[0],old=file.files[0],stamp=ticket;
  if(!next)return;
  const url=URL.createObjectURL(next);
  try{
   if(!next.type.startsWith('image/'))throw Error();
   const image=new Image();image.src=url;await image.decode();
   if(lastModal!=='proof'||busy()||ticket!==stamp||!validTicket(renderModel())||old!==file.files[0]||next!==replacement.files[0])return;
   const transfer=new DataTransfer();transfer.items.add(next);file.files=transfer.files;
   file.dispatchEvent(new Event('change',{bubbles:true}))
  }catch{window.mostrarToastPago('No se pudo abrir la nueva imagen. Se conserva la anterior.',true)}
  finally{URL.revokeObjectURL(url);if(next===replacement.files[0])replacement.value=''}
 };
 const remove=document.createElement('button');remove.type='button';remove.className='ix-remove';remove.textContent='×';remove.setAttribute('aria-label','Quitar imagen adjunta');
 remove.onclick=()=>{if(!busy()){window.reiniciarSubida();file.focus()}};
 change.after(remove);

 // V13. La cartera sigue usando las cuentas y la copia de CLABE del control original.
 const reducedMotion=matchMedia('(prefers-reduced-motion: reduce)');
 const wallet=$('#gx-bank-list'),dots=$('#gx-wallet-dots'),meta=bank.querySelector('.gx-wallet-meta');
 const copy=document.createElement('button');copy.type='button';copy.id='lab-clabe';
 meta.querySelector('span').replaceWith(copy);
 let idle,scrolling=false;
 function activeCard(){return wallet.querySelector('.is-active')}
 function syncBank(){
  const card=activeCard(),name=card?.querySelector('.gx-wallet-brand-name')?.textContent;
  copy.disabled=scrolling||!name||wallet.inert;
  const copied=card?.querySelector('.gx-clabe-copy.is-copied');
  copy.textContent=copied?'✓ CLABE copiada':'Copiar CLABE · '+(name||'');
  copy.dataset.bank=card?.dataset.bank||'';
  copy.hidden=!!card?.classList.contains('is-flipped')
 }
 function walletReady(){
  const cards=[...wallet.querySelectorAll('.gx-wallet-card')];
  dots.querySelectorAll('button').forEach((b,i)=>{
   b.textContent=cards[i]?.querySelector('.gx-wallet-brand-name')?.textContent||b.getAttribute('aria-label');
  });
  syncBank()
 }
 new MutationObserver(syncBank).observe(wallet,{attributes:true,subtree:true,attributeFilter:['class','inert']});
 wallet.addEventListener('scroll',()=>{
  scrolling=true;copy.disabled=true;clearTimeout(idle);
  idle=setTimeout(()=>{scrolling=false;syncBank()},125)
 },{passive:true});
 copy.onclick=async()=>{
  const card=activeCard();
  if(scrolling||!card||copy.dataset.bank!==card.dataset.bank||lastModal!=='bank'||!validTicket(renderModel()))return;
  await window.copiarClabePago(card.dataset.bank,card.querySelector('.gx-clabe-copy'))
 };
 for(const tabs of document.querySelectorAll('.gx3-sheet-tabs')){
  let start=null;
  tabs.addEventListener('touchstart',e=>{start=e.touches.length===1?e.touches[0]:null},{passive:true});
  tabs.addEventListener('touchcancel',()=>start=null);
  tabs.addEventListener('touchend',e=>{
   if(!start||e.touches.length){start=null;return}
   const dx=e.changedTouches[0].clientX-start.clientX,dy=e.changedTouches[0].clientY-start.clientY;
   start=null;
   if(Math.abs(dx)<42||Math.abs(dx)<Math.abs(dy)*2||lastModal!==tabs.dataset.tab)return;
   if(e.cancelable)e.preventDefault();
   if((dx<0)===(lastModal==='bank'))tabs.querySelector('button')?.click()
  },{passive:false})
 }
 let anims=[],swapTimer;
 function beginSwitch(from){
  if(!from||reducedMotion.matches)return null;
  const old=(from==='bank'?bank:proof).querySelector('[role=dialog]');
  const y=old.getBoundingClientRect().top;
  anims.forEach(a=>a.cancel());anims=[];clearTimeout(swapTimer);
  document.documentElement.classList.add('ix-switch');
  swapTimer=setTimeout(()=>document.documentElement.classList.remove('ix-switch'),390);
  return y
 }
 function finishSwitch(kind,y){
  if(y===null||reducedMotion.matches)return;
  const target=kind==='bank'?bank:proof;
  if(target.getAttribute('aria-hidden')!=='false')return;
  target.classList.add('show');
  const surface=target.querySelector('[role=dialog]'),delta=y-surface.getBoundingClientRect().top;
  const ease='cubic-bezier(.2,.76,.22,1)';
  anims.push(surface.animate([{transform:'translateY('+delta+'px)'},{transform:'translateY(0)'}],{duration:320,easing:ease}));
  for(const part of target.querySelectorAll('.gx-dialog-scroll > :not(.gx3-sheet-tabs)')){
   if(part.getClientRects().length)anims.push(part.animate([{opacity:.15,translate:(kind==='proof'?28:-28)+'px 0'},{opacity:1,translate:'0 0'}],{duration:270,easing:ease}))
  }
 }
 function enhanceDetails(){
  const block=$('#gx3-breakdown');
  if(!block||block.dataset.ixReady)return;
  block.dataset.ixReady='true';
  const lines=[...block.querySelectorAll('.gx3-money-list>div,.gx-20-bd-line')];
  const credits=lines.filter(el=>el.classList.contains('is-discount'));
  const paid=credits.filter(el=>/abono|abonado/i.test(el.firstElementChild.textContent)).length;
  const discounts=credits.length-paid;
  const charges=lines.filter(el=>el.classList.contains('is-surcharge')).length;
  const note=[discounts?(discounts===1?'1 descuento':discounts+' descuentos'):'',paid?(paid===1?'1 abono':paid+' abonos'):'',charges?(charges===1?'1 cargo':charges+' cargos'):''].filter(Boolean);
  if(note.length){
   const title=document.createElement('span');title.textContent='Desglose';
   const desc=document.createElement('small');desc.textContent=note.join(' · ');title.append(desc);
   block.querySelector('summary').firstChild.replaceWith(title)
  }
  block.addEventListener('toggle',()=>{
   if(!block.open||reducedMotion.matches)return;
   lines.forEach((el,i)=>el.animate([{opacity:.25,translate:'0 6px'},{opacity:1,translate:'0 0'}],{duration:215,delay:Math.min(i,5)*32,easing:'ease-out',fill:'backwards'}))
  })
 }

 function prepareSheet(m){
  for(const x of document.querySelectorAll('[data-gx3-scope]'))x.textContent=m.mixed?'Periodo '+m.mixed.periodo.slice(0,7):m.choice?.todo?m.dateLine:(m.when?'Pago del '+date(m.when):'Periodo vigente');
  $('#gx3-proof-amount').textContent=money(m.cents);
 }
 function openSheet(kind){
  const m=renderModel();
  if(!readReady()||!m?.allowed){window.mostrarToastPago?.('Consulta el saldo antes de continuar.',true);return;}
  const wasModal=lastModal;
  if(busy()&&wasModal)return;
  if(wasModal&&!validTicket(m)){
   window.mostrarToastPago('El pago cambió. Cierra y revisa el estado de cuenta.',true);return
  }
  if(!wasModal){
   window.reiniciarSubida();
   ticket=identity(m);
   if(lastOwner!==ctx.cliente.id){lastOwner=ctx.cliente.id;bankId=''}
  }
  if(wasModal==='bank')rememberBank();
  if(!wasModal)returnTo=document.activeElement?.id||'';
  const surfaceY=beginSwitch(wasModal);
  prepareSheet(m);
  $('.gx3-proof-result')?.remove();
  const warning=$('#gx3-proof-connection');if(warning){warning.hidden=true;warning.textContent=''}
  const args=[ctx.clienteKey,m.mixed?.ruta?m.mixed.periodo:ctx.periodoStr,(m.cents/100).toFixed(2),ctx.cliente.folio,ctx.cliente.nombre];
  if(kind==='proof'){
   window.cerrarDatosPago?.(null,true,false);
   proofScope=m.scope;
   window.abrirModalPago?.(...args);
  } else {
   if(wasModal==='proof'){
    proof.classList.remove('show');proof.setAttribute('aria-hidden','true');
   }
   window.GX3_LIVE.setPayment(args);
   window.abrirDatosPago?.();
  }
  lastModal=kind;
  updateTicket();syncAttachment();
  if(kind==='bank'){walletReady();requestAnimationFrame(restoreBank)}
  finishSwitch(kind,surfaceY);
  window.GX3_MOTION?.enterSheet(kind,Boolean(wasModal&&wasModal!==kind));
  requestAnimationFrame(()=>{const el=kind==='proof'?$('.close-modal'):$('.gx-bank-close');el?.focus({preventScroll:true})});
 }
 function refresh(){
  if(refreshing)return;
  beginRead();
  window.GX3_PULSO?.playIn($('#gx3-update'));
  window.dispatchEvent(new CustomEvent('goxion:realtime',{detail:{scope:'account_state'}}));
 }
 window.addEventListener('offline',()=>failRead('offline'));
 window.addEventListener('online',()=>{if(!readReady())refresh()});
 function reported(){
  const modal=$('#payment-modal');
  $('.gx3-proof-result')?.remove();
  const msg=document.createElement('p');
  msg.className='gx3-proof-result';msg.setAttribute('role','status');
  msg.textContent='Comprobante recibido. En espera de validación.';
  $('#btn-enviar-comprobante').insertAdjacentElement('afterend',msg);
  if(modal?.getAttribute('aria-hidden')!=='false')window.mostrarToastPago?.(msg.textContent);
  refresh();
 }
 document.addEventListener('click',e=>{
  const support=e.target.closest('#gx3-support');if(support)window.GX3_PULSO?.playIn(support);
  const el=e.target.closest('button');if(!el)return;
  if(el.matches('[data-gx3-mixed-period]')){const m=renderModel(),p=el.dataset.gx3MixedPeriod;if(readReady()&&!lastModal&&!m?.pendingReview&&(m?.scopes?.some(x=>x.periodo===p)||p==='native'&&m?.b2)){mixedPeriod=p;redraw();$('#gx3-proof')?.focus({preventScroll:true});}return;}
  if(el.matches('[data-gx3-select]'))return select(el.dataset.gx3Select);
  if(el.id==='gx3-pay'||el.id==='gx3-proof'){window.GX3_PULSO?.playIn(el);return openSheet(el.id==='gx3-pay'?'bank':'proof');}
  if(el.dataset.gx3Sheet)return openSheet(el.dataset.gx3Sheet);
  if(el.id==='gx3-retry'||el.id==='gx3-update')refresh();
  if(el.id==='gx3-preview-zoom'){
   const expanded=el.getAttribute('aria-expanded')==='true';
   const image=$('#preview-img'), before=image?.getBoundingClientRect();
   el.setAttribute('aria-expanded',String(!expanded));
   el.setAttribute('aria-label',expanded?'Ampliar imagen del comprobante':'Reducir imagen del comprobante');
   window.GX3_MOTION?.zoomImage(image,before);
   $('svg path',el)?.setAttribute('d',expanded?'M8 4H4v4m12-4h4v4M4 16v4h4m12-4v4h-4':'M4 8h4V4m12 4h-4V4M8 20v-4H4m12 4v-4h4');
  }
  if(el.id==='gx3-motion'){
   paused=!paused;document.documentElement.dataset.gx3Paused=String(paused);
   try{sessionStorage.setItem('goxion.index3.paused',String(paused))}catch{}
   el.setAttribute('aria-pressed',String(paused));el.innerHTML=motionControl();window.GX3_PULSO?.playIn(el);
   const cached=renderedBlocks.get('footer');if(cached)cached.html=accountFooter({blocked:cached.node.dataset.blocked==='true'});
  }
 },false);
 document.addEventListener('click',e=>{
  if(e.target.closest('#gx-bank-list button')&&!validTicket(renderModel())){
   e.preventDefault();e.stopImmediatePropagation();window.mostrarToastPago?.('Espera a verificar el saldo.',true);return;
  }
  if(!e.target.closest('#btn-enviar-comprobante'))return;
  const m=renderModel();
  if(lastModal!=='proof'||!validTicket(m)||m.scope!==proofScope){
   e.preventDefault();e.stopImmediatePropagation();window.mostrarToastPago?.('El importe cambió. Cierra y revisa el estado de cuenta.',true);return;
  }
  if(file.files.length&&!busy()&&!window.confirm('Esta acción envía la imagen a GOXION para revisar un pago real de '+money(m.cents)+'. Si solo estás probando, pulsa Cancelar. ¿Enviar?')){
   e.preventDefault();e.stopImmediatePropagation();
  }
 },true);
 document.addEventListener('toggle',e=>{
  if(!e.target.matches?.('#gx3-screen details'))return;
  if(e.target.open)openBlocks.add(e.target.id);else if(e.target.isConnected)openBlocks.delete(e.target.id);

 },true);
 document.addEventListener('keydown',e=>{
  if(!lastModal)return;
  const modal=lastModal==='bank'?$('#bank-modal'):$('#payment-modal');
  if(modal?.getAttribute('aria-hidden')!=='false')return;
  if(e.key==='Escape'){e.preventDefault();if(lastModal==='bank')window.cerrarDatosPago?.(null,true);else window.cerrarModalPago?.(null,true);}
  else if(e.key==='Tab'){
   const a=[...modal.querySelectorAll('button,a[href],input,[tabindex="0"]')].filter(x=>!x.disabled&&!x.hidden&&x.getClientRects().length&&getComputedStyle(x).visibility!=='hidden');
   if(a.length&&e.shiftKey&&document.activeElement===a[0]){e.preventDefault();a.at(-1).focus();}
   else if(a.length&&!e.shiftKey&&document.activeElement===a.at(-1)){e.preventDefault();a[0].focus();}
  }
 });
 let resumeLava=0;
 const stackObserver=new MutationObserver(()=>{
  clearTimeout(resumeLava);
  if([$('#bank-modal'),$('#payment-modal')].some(n=>n?.getAttribute('aria-hidden')==='false')){
   document.documentElement.dataset.gx3Sheet='true';
  }else{
   resumeLava=setTimeout(()=>{document.documentElement.dataset.gx3Sheet='false'},350);
  }
  const target=lastModal==='bank'?$('#bank-modal'):lastModal==='proof'?$('#payment-modal'):null;
  if(!target)return;
  const open=target.getAttribute('aria-hidden')==='false';
  $('#app').inert=open;
  if(!open){
   if(lastModal==='bank'){rememberBank();window.reiniciarSubida()}
   ticket='';lastModal=null;proofScope='';
   if(returnTo)document.getElementById(returnTo)?.focus({preventScroll:true});
  }
 });
 for(const modal of [$('#bank-modal'),$('#payment-modal')])stackObserver.observe(modal,{attributes:true,attributeFilter:['aria-hidden']});
 try{paused=sessionStorage.getItem('goxion.index3.paused')==='true'}catch{}
 document.documentElement.dataset.gx3Paused=String(paused);
 document.documentElement.dataset.gx3Hidden=String(document.hidden);
 document.addEventListener('visibilitychange',()=>{document.documentElement.dataset.gx3Hidden=String(document.hidden)});

})();
