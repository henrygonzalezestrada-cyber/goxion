/* Index 3.0: authenticated connection to existing financial owners.
 * No demo mode, no fallback balance and no payment calculation. */
(() => {
 'use strict';
 const core=window.GOXION_CORE;
 const params=new URLSearchParams(location.search);
 const b2Path=/\/preview\/integracion-b2\/index\.html$/.test(location.pathname);
 const f3=b2Path&&params.get('f3')==='1'&&!params.has('demo')&&params.get('cliente')!=='b2-demo';
 const store=window.GOXION_B2_PREVIEW={demo:false,f3,quote:null,blocked:false,mode:null,error:''};
 const officialFetch=window.fetch.bind(window);
 const date=()=>new Intl.DateTimeFormat('sv-SE',{timeZone:'America/Mexico_City',year:'numeric',month:'2-digit',day:'2-digit'}).format(new Date());
 window.GX3_LIVE={today:date,setPayment:()=>{}};
 const uuid=v=>typeof v==='string'&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(v);
 const cents=n=>Number.isSafeInteger(n)&&n>=0;
 const iso=s=>typeof s==='string'&&/^\d{4}-\d{2}-\d{2}$/.test(s)&&Number.isFinite(Date.parse(s+'T00:00:00Z'));
 const blank=()=>new Response('{}',{status:200,headers:{'Content-Type':'application/json','Cache-Control':'no-store'}});
 const call=async(action)=>{
  const token=core.getClientToken();if(!token)throw Error('Sesión requerida');
  const response=await core.request('estado-financiero-b2-beta',{headers:{'Content-Type':'application/json'},body:JSON.stringify({accion:action,datos:{}}),token,tokenHeader:'X-Client-Token',cache:'no-store'});
  const {json}=await core.parseJSON(response);
  if(!response.ok||json?.ok!==true)throw Error('Consulta no disponible');
  return json;
 };
 window.fetch=async(input,init)=>{
  const url=typeof input==='string'?input:input?.url||'';
  if(!url.includes('clientes.json'))return officialFetch(input,init);
  store.quote=null;store.mode=null;store.blocked=true;
  if(params.has('demo')||(b2Path&&!f3)||!core.getClientToken())return blank();
  const result=await officialFetch(input,init);
  if(!result.ok)return result;
  const data=await result.json();
  const key=params.get('cliente')?.toLowerCase().trim();
  const client=Object.hasOwn(data,key||'')?data[key]:null;
  const e=client?.estado_cuenta;
  const audit=window.__GOXION_INDEX_FINANCE_AUDIT;
  if(!client?.id||e?.ok!==true||e.publicable!==true||audit?.source!=='hybrid-official'||audit?.financial_valid!==true)return new Response(JSON.stringify(data),{status:200});
  const mode=e.fuente_saldo;
  if(mode==='global_legacy'&&!b2Path){
   store.mode=mode;store.blocked=false;
  }else if(mode==='obligaciones_b2'&&f3){
   try{
    const response=await call('mi_estado'),q=response.calendario_financiero;
    const valid=response.modo==='b2_multifecha'&&q?.ok===true&&q.cobrable===true&&uuid(q.ciclo_id)&&
      Array.isArray(q.cargos)&&q.cliente_id===client.id&&q.cargos.length>0&&new Set(q.cargos.map(r=>r.cargo_id)).size===q.cargos.length&&
      q.cargos.every(r=>uuid(r.cargo_id)&&uuid(r.acceso_id)&&typeof r.servicio==='string'&&Number.isInteger(r.ordinal)&&
      cents(r.total_centavos)&&typeof r.pagado==='boolean'&&(r.pagado?r.total_centavos===0:iso(r.vence)))&&
      q.cargos.reduce((n,r)=>n+(r.pagado?0:r.total_centavos),0)===e.total_pendiente_centavos&&
      (!e.prepagos?.length||q.total_exigible_centavos===e.total_exigible_centavos)&&
      String(q.periodo||'').slice(0,7)===String(e.periodo||'').slice(0,7);
    if(valid){store.quote=q;store.mode=mode;store.blocked=false;}
   }catch{}
  }
  if(!store.blocked){
   // This lookup is independent from saldo; a failure hides this optional control.
   try{const a=await call('mi_prorroga');if(a.modo===(mode==='obligaciones_b2'?'b2_multifecha':'global'))e.prorroga=a;}catch{}
  }
  return new Response(JSON.stringify(data),{status:200,headers:{'Content-Type':'application/json','Cache-Control':'no-store'}});
 };
})();
