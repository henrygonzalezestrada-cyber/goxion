/* GOXION Index 3.0 · official document transport. PDF, dates and signature are server-owned. */
(() => {
 'use strict';
 const $=(q,p=document)=>p.querySelector(q);
 const esc=x=>String(x??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
 const iso=s=>typeof s==='string'&&/^\d{4}-(0[1-9]|1[0-2])-\d{2}$/.test(s)&&Number.isFinite(Date.parse(s+'T12:00:00Z'));
 const date=s=>new Intl.DateTimeFormat('es-MX',{day:'numeric',month:'short',year:'numeric',timeZone:'UTC'}).format(new Date(s+'T12:00:00Z'));
 const month=s=>new Intl.DateTimeFormat('es-MX',{month:'long',year:'numeric',timeZone:'UTC'}).format(new Date(s+'T12:00:00Z'));
 const money=n=>new Intl.NumberFormat('es-MX',{style:'currency',currency:'MXN'}).format(n/100);
 const pulso=n=>window.GX3_PULSO?.markup(n)||'';
 const refValid=s=>typeof s==='string'&&/^(pago|parcial|b2-reporte|b2-abono|captura):[0-9a-f-]{36}$/i.test(s);
 let state={key:'',ready:false,version:0,catalog:null,loading:false,error:'',selectedStatement:'',selectedReceipt:'',prepared:{},busy:null};
 let current=null,lastBody=null;
 const token=()=>window.GOXION_CORE?.getClientToken()||'';
 const usable=()=>current?.ready===true&&current.token===token()&&!!current.id;
 function invalidate(keep=false){
  state.version++;state.catalog=null;state.loading=false;state.error='';state.prepared={};state.busy=null;
  if(!keep){state.selectedStatement='';state.selectedReceipt=''}lastBody=null;
 }
 function render(m,ctx){
  const tk=token(),id=ctx?.cliente?.id||'',ready=!!id&&!!tk&&!m.blocked&&m.readReady!==false;
  const key=id+'|'+tk;if(state.key!==key){invalidate();state.key=key}
  if(state.ready&&!ready)invalidate(true);state.ready=ready;current={id,token:tk,ready};
  return m.blocked?'':'<details class="gx3-details gx3-tool-detail" id="gx3-documents"><summary><span>'+pulso('files')+'Documentos</span><svg data-gx3-disclosure viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" aria-hidden="true"><path d="M5 12h14"/><path class="gx3-plus-vertical" d="M12 5v14"/></svg></summary><div class="gx3-tool-body" id="gx3-doc-body"></div></details>';
 }
 async function request(action,datos){
  const core=window.GOXION_CORE,tk=token(),id=current?.id;
  const r=await core.request('documentos-cuenta',{headers:{'Content-Type':'application/json'},body:JSON.stringify({accion:action,datos}),token:tk,tokenHeader:'X-Client-Token',cache:'no-store'});
  const {json}=await core.parseJSON(r);
  if(!r.ok||json?.ok!==true||json.cliente_id!==id||id!==current?.id||tk!==token())throw Error('No se pudo consultar el documento.');
  return json;
 }
 function sections(){
  if(!usable())return '<p class="gx3-tool-note">Actualiza tu cuenta para consultar documentos.</p>';
  if(state.loading)return '<p class="gx3-tool-note" role="status">Consultando documentos…</p>';
  if(state.error&&!state.catalog)return '<p class="gx3-tool-note" role="status">'+esc(state.error)+'</p><button id="gx3-doc-retry" type="button" class="gx3-action-pill">Reintentar</button>';
  const cat=state.catalog;if(!cat)return '<p class="gx3-tool-note">Abre para consultar tus documentos.</p>';
  const periods=cat.periodos,receipts=cat.recibos;
  if(!periods.length&&!receipts.length)return '<p class="gx3-tool-note">Todavía no hay documentos disponibles.</p>';
  if(!periods.some(p=>p.periodo===state.selectedStatement))state.selectedStatement=periods[0]?.periodo||'';
  if(!receipts.some(r=>r.ref===state.selectedReceipt))state.selectedReceipt='';
  const action=(kind,n,label,selected)=>'<button id="gx3-'+kind+'" class="gx3-action-pill" type="button"'+(!selected?' disabled':'')+'>'+pulso(n)+'<span>'+label+'</span></button>';
  return (periods.length?'<div class="gx3-doc-section"><label class="gx3-doc-label" for="gx3-statement-period">Estado de cuenta</label><select id="gx3-statement-period" class="gx3-period-select">'+periods.map(p=>'<option value="'+esc(p.periodo)+'"'+(p.periodo===state.selectedStatement?' selected':'')+'>'+esc(month(p.periodo)+(p.actual?' · Corte actual':''))+'</option>').join('')+'</select>'+action('statement','file-chart-column','Preparar PDF',state.selectedStatement)+'</div>':'')+
  (receipts.length?'<div class="gx3-doc-section"><label class="gx3-doc-label" for="gx3-receipt-select">Recibos de pago</label><select id="gx3-receipt-select" class="gx3-period-select"><option value="">Seleccionar recibo</option>'+receipts.map(r=>'<option value="'+esc(r.ref)+'"'+(r.ref===state.selectedReceipt?' selected':'')+'>'+esc(date(r.fecha)+' · '+money(r.centavos)+(r.concepto.startsWith('Abono')?' · Abono':'')+(receipts.some(v=>v.ref!==r.ref&&v.fecha===r.fecha&&v.centavos===r.centavos)?' · '+r.ref.slice(-8):''))+'</option>').join('')+'</select>'+action('receipt','receipt','Preparar recibo',state.selectedReceipt)+'</div>':'')+
  '<p id="gx3-doc-status" class="gx3-tool-note" role="status" hidden></p>';
 }
 function status(s){const el=$('#gx3-doc-status');if(el){el.hidden=!s;el.textContent=s}}
 function buttons(){
  const selection={statement:state.selectedStatement,receipt:state.selectedReceipt};
  for(const [kind,selector] of [['statement','#gx3-statement-period'],['receipt','#gx3-receipt-select']]){
   const s=$(selector),b=$('#gx3-'+kind);if(!s||!b)continue;
   s.disabled=!usable()||!!state.busy;b.disabled=!usable()||!selection[kind]||!!state.busy;
   const label=b.querySelector('span');if(label)label.textContent=state.busy===kind?'Preparando…':state.prepared[kind]?(kind==='receipt'?'Descargar recibo':'Descargar PDF'):(kind==='receipt'?'Preparar recibo':'Preparar PDF');
  }
 }
 function hydrate(force=false){
  const d=$('#gx3-documents'),b=$('#gx3-doc-body');if(!d||!b)return;
  if(force||lastBody!==b){b.innerHTML=sections();lastBody=b;window.GX3_PULSO?.bind(b)}
  buttons();if(d.open&&usable()&&!state.catalog&&!state.loading&&!state.error)loadCatalog();
 }
 async function loadCatalog(){
  if(!usable()||state.loading)return;const version=state.version;
  state.loading=true;state.error='';hydrate(true);
  try{
   const data=await request('catalogo',{});
   if(version!==state.version||!usable())return;
   if(!Array.isArray(data.periodos)||!Array.isArray(data.recibos))throw Error();
   if(!data.periodos.every(p=>iso(p.periodo)&&p.periodo.endsWith('-01'))||!data.recibos.every(r=>refValid(r.ref)&&iso(r.fecha)&&iso(r.periodo)&&Number.isSafeInteger(r.centavos)&&r.centavos>0&&typeof r.concepto==='string'))throw Error();
   state.catalog={periodos:data.periodos,recibos:data.recibos};
  }catch{if(version===state.version)state.error='No pudimos consultar tus documentos.'}
  finally{if(version===state.version){state.loading=false;hydrate(true)}}
 }
 function download(doc,kind){
  const url=URL.createObjectURL(new Blob([doc.bytes],{type:'application/pdf'})),a=document.createElement('a');
  a.href=url;a.download='GOXION-'+(kind==='receipt'?'recibo':'estado-de-cuenta')+'-'+doc.id+'.pdf';a.rel='noopener';document.body.append(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(url),60000);
 }
 async function emit(kind,button){
  if(!usable()||state.busy||!state.catalog)return;
  const ref=kind==='receipt'?state.selectedReceipt:state.selectedStatement;if(!ref)return;
  if(state.prepared[kind]?.ref===ref){download(state.prepared[kind],kind);window.GX3_PULSO?.playIn(button);return}
  const version=state.version;state.busy=kind;status('');buttons();
  try{
   const data=await request('emitir',{tipo:kind,ref});
   if(version!==state.version||!usable())return;
   if(typeof data.id!=='string'||!/^[0-9a-f-]{36}$/i.test(data.id)||typeof data.pdf_base64!=='string'||data.pdf_base64.length>1400000)throw Error();
   const bytes=Uint8Array.from(atob(data.pdf_base64),c=>c.charCodeAt(0));
   if(bytes.length<100||new TextDecoder().decode(bytes.slice(0,5))!=='%PDF-')throw Error();
   state.prepared[kind]={ref,id:data.id,bytes};status('Listo para descargar.');window.GX3_PULSO?.playIn(button);
  }catch{if(version===state.version)status('No se pudo preparar el documento. Intenta otra vez.')}
  finally{if(version===state.version){state.busy=null;buttons();if(button.isConnected)button.focus({preventScroll:true})}}
 }
 document.addEventListener('toggle',e=>{if(e.target.id==='gx3-documents'&&e.target.open)hydrate()},true);
 document.addEventListener('change',e=>{
  if(e.target.id==='gx3-receipt-select'){state.selectedReceipt=e.target.value;delete state.prepared.receipt;status('');buttons()}
  if(e.target.id==='gx3-statement-period'){state.selectedStatement=e.target.value;delete state.prepared.statement;status('');buttons()}
 });
 document.addEventListener('click',e=>{
  const button=e.target.closest('button');if(!button)return;
  if(button.id==='gx3-doc-retry')loadCatalog();
  if(button.id==='gx3-statement')emit('statement',button);
  if(button.id==='gx3-receipt')emit('receipt',button);
 });
 window.GX3_DOCUMENTS={render,hydrate};
})();