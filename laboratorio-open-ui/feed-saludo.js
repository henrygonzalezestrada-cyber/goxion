/* GOXION Mi Espacio V2 · única interfaz: componentes del laboratorio, estados reales.
   Prototipo conectado en rama de integración; no reemplaza ayuda.html. */
(function(){
'use strict';
const data=window.GOXION_V2_DATA;
const continuity=window.GOXION_FEED_CONTINUITY;
const tabScroll=continuity?.createScroll();
let historyDigest='',snapshotError=false,scrollGeneration=0;
if(!data)return;
const $=id=>document.getElementById(id);
const esc=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const clean=v=>String(v||'').normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase();
const reduced=()=>data.motionReduced();
let benefitRevision=0;
const state={view:null,prices:[],savings:null,notificationItems:[],tab:'space',lastState:'',activeFilter:'all',showAllHistory:false,openHistory:null,refreshing:false,openService:null,serviceDigest:''};
// El espejo candidato usa los controladores autenticados reales; QA conserva su aislamiento.
// El backend valida identidad, permisos, importes y estados. No hay mutaciones al montar.
const ENABLE_WRITES=(window.GOXION_QA_ISOLATED===true&&location.pathname.endsWith('/ayuda-aceptacion-v2.html')&&window.GOXION_CORE?.SUPABASE_ORIGIN==='https://nsvybyvvdpdgbgtvydfb.supabase.co')||(!window.GOXION_QA_ISOLATED&&/\/(ayuda-espejo-feed-v2|ayuda)\.html$/.test(location.pathname)&&window.GOXION_CORE?.SUPABASE_ORIGIN==='https://hmpevcwodcgbkviarfic.supabase.co');
// M1 visual-only. This opt-in route never assigns missions or calls reward/push APIs.
const m1Requested=new URLSearchParams(location.search).get('m1');
const m1Stage=location.pathname.endsWith('/ayuda-espejo-feed-v2.html')&&document.documentElement.hasAttribute('data-gx-m1-visual')&&['bienvenida','avisos'].includes(m1Requested)?m1Requested:'';
let m1Sample=null;
const spinner={hidden:true},shell=$('gxi-shell'),loading={hidden:true};
let iconHandle=null;
function firstName(){return String(state.view?.cliente?.nombre||'Cliente').trim().split(/\s+/)[0]||'Cliente'}
const TOKEN=data.takeToken;
let loadFlight=null,refreshFlight=null,sessionToken='';
const reader=window.GOXION_FEED_READS;
const notifications=()=>window.GOXION_V2_NOTIFICATIONS||window.GOXION_CLIENT_NOTIFICATIONS;
function load(){
 const token=TOKEN();
 if(!token||navigator.onLine===false)return Promise.resolve();
 const identity=typeof getCurrentClientKey==='function'?getCurrentClientKey():window.goxionCurrentClientKey;
 if(!identity)return Promise.resolve();
 if(loadFlight?.token===token)return loadFlight.promise;
 if(state.view&&sessionToken===token)return refreshClient();
 const flight={token,promise:null};loadFlight=flight;
 flight.promise=(async()=>{
  try{
   const view=await data.load();
   if(!view){if(!TOKEN()&&loadFlight===flight){window.cerrarSesion?.();window.dispatchEvent(new Event('goxion:client-logout'))}return}
   if(TOKEN()!==token||loadFlight!==flight)return;
   await showClient(view,token);
  }catch(e){
   if(TOKEN()===token&&loadFlight===flight){
    window.dispatchEvent(new CustomEvent('goxion:v2-feed:error',{detail:{message:'No se pudo sincronizar tu información. Puedes reintentar sin cerrar sesión.'}}));
    console.warn('GOXION: el nuevo feed no pudo sincronizarse',e);
   }
  }finally{if(loadFlight===flight)loadFlight=null}
 })();
 return flight.promise;
}
async function showClient(view,token){
 const sameAccount=state.view&&sessionToken===token&&String(state.view.cliente.id)===String(view.cliente.id);
 sessionToken=token;
 if(sameAccount){state.view=continuity?.merge(state.view,view)||view;snapshotError=false;renderClient();window.dispatchEvent(new CustomEvent('goxion:v2-feed:rendered',{detail:{clientId:String(view.cliente.id||'')}}));return}
 benefitRevision++;
 wipeServiceSecrets();serviceOperation=null;heroStates?.reset();
 tabScroll?.reset();historyDigest='';snapshotError=false;
 state.view=continuity?.merge(null,view)||view;
 state.lastState='';
 state.activeFilter='all';
 state.showAllHistory=false;
 state.openHistory=null;
 state.openService=null;state.serviceDigest='';
  savingSeen=false;savingSignature='';savingCurrent=0;savingTarget=0;stopSavingsMotion();
 window.GOXION_V2_RESET_BENEFITS?.();
 state.notificationItems=[];
 window.GOXION_V2_CLIENT_ID=String(view.cliente.id||'');
 window.dispatchEvent(new CustomEvent('goxion:client-space:updated',{detail:{scope:'client_state'}}));
 spinner.hidden=true;loading.hidden=true;shell.hidden=false;
 $('gxi-account-name').textContent=String(view.cliente.nombre||'Mi Espacio')+' · Mi Espacio';
 renderClient();
 window.dispatchEvent(new CustomEvent('goxion:v2-feed:rendered',{detail:{clientId:String(view.cliente.id||'')}}));
 void loadPrices();
 if(!reader)void notifications()?.refresh();
}
function heroState(view){
 const c=view.cliente,review=clean(c.pago_revision_estado),st=clean(c.estado),account=view.estado_cuenta||{};
 const prepaid=window.GOXION_FINANCIAL?.prepaidBalance?.(account);
 const accountStatus=clean(account.estado||''),b2=view.finanzas_b2?.modo==='b2_multifecha'?view.finanzas_b2.calendario_financiero:null;
 const dateText=x=>/^\d{4}-\d{2}-\d{2}$/.test(String(x||''))?String(x).slice(8,10)+'/'+String(x).slice(5,7):'';
 const effective=x=>x.prorroga_estado==='aprobada'&&x.fecha_pactada&&Number(x.mora_centavos||0)<=0?x.fecha_pactada:x.vence;
 const pending=b2?.cobrable===true&&Array.isArray(b2.cargos)?b2.cargos.filter(x=>x.pagado!==true&&Number(x.total_centavos)>0&&dateText(effective(x))).sort((a,b)=>effective(a).localeCompare(effective(b))):null;
 const agreement=account.prorroga?.acuerdo?.activo?account.prorroga.acuerdo:account.acuerdo_cobro;
 const agreedDate=agreement?.fecha_pactada||account.fecha_pactada;
 const next=pending?.[0],serverDay=String(account.fecha_calculo||''),date=next?effective(next):agreedDate||account.fecha_corte;
 const when=dateText(date)?'Fecha de pago · '+dateText(date):'Consulta tu estado de cuenta';
 const fresh=!prepaid?.rows.length&&clean(c.origen_cliente)==='goxion'&&c.promo_nuevo_elegible===true&&Boolean(String(c.usuario_acceso||'').trim())&&!(view.servicios||[]).length&&!(view.pagos||[]).length;
 if(fresh)return ['new','Tu espacio está listo','Explora tu primer servicio','calm','spark'];
 if(review.includes('rechaz'))return ['correction','Tu comprobante necesita atención','Revisa la observación','attention','alert'];
 if(review.includes('incomplet'))return ['incomplete','Hay un pago incompleto','Revisa el importe faltante','attention','alert'];
 if(st.includes('suspend'))return ['suspended','Tu servicio está suspendido','Consulta tu situación','attention','alert'];
 if(c.pago_en_revision===true||review.includes('revision')||account.pago_en_revision===true||b2?.comprobante_en_revision===true)return ['review','Estamos revisando tu comprobante','Ya lo recibimos','review','clock'];
 if(view.finanzas_b2?.modo==='b2_sin_estado_cobrable')return ['incomplete','Tu calendario necesita revisión','Consulta tu estado de cuenta','attention','alert'];
 if(next){
  if(Number(next.mora_centavos||0)>0||(serverDay&&effective(next)<serverDay))return ['overdue','Tienes un pago vencido',when,'attention','clock'];
  if(next.prorroga_estado==='aprobada'&&next.fecha_pactada)return ['extension','Tu nueva fecha está registrada',when,'agreement','calendar'];
 }else if(!b2){
  const activeAgreement=account.prorroga_confirmada===true||agreement?.activo===true||(['activo','aprobado','aprobada','vigente'].includes(clean(agreement?.estado))&&!!agreedDate);
  if(activeAgreement&&!accountStatus.includes('vencid')&&!accountStatus.includes('incumpl')&&(!serverDay||!agreedDate||agreedDate>=serverDay))return ['extension','Tu nueva fecha está registrada',when,'agreement','calendar'];
  if(st.includes('vencid')||accountStatus.includes('vencid')||accountStatus.includes('incumpl'))return ['overdue','Tienes un pago vencido',when,'attention','clock'];
 }

 if(continuity?.financialUnavailable(view))return ['sync','Estamos sincronizando tu cuenta','Consulta los datos actualizados en tu estado de cuenta','muted','clock'];
 if((view.servicios||[]).some(x=>['solicitada','aprobada'].includes(clean(x.cancelacion?.estado))))return ['cancellation','Tu cancelación está en proceso','Consulta el seguimiento','review','layers'];
 if(prepaid?.packages>0)return ['soon','Tienes un saldo pendiente',(b2?'Exigible hoy · ':'Saldo pendiente · ')+data.money(prepaid.due/100),'due','calendar'];
 if(prepaid?.total===0&&prepaid.rows.length){const nextPack=prepaid.rows.map(x=>x.proximo_cobro).filter(dateText).sort()[0];if(nextPack)return ['clear','Todo al corriente','Renovación de paquete · '+dateText(nextPack),'calm','check']}
 if((pending&&pending.length===0)||(!b2&&(account.esta_pagado_periodo===true||st==='pagado')))return ['clear','Todo al corriente',dateText(account.fecha_corte)?when:'Fecha de pago principal · día '+(Number(c.dia_pago)||15),'calm','check'];
 return ['soon','Revisa tu próximo pago',dateText(date)?when:'Fecha principal · día '+(Number(c.dia_pago)||15),'due','calendar'];
}
const paths={alert:'M12 2 22 20H2L12 2z',clock:'M12 3a9 9 0 1 0 0 18a9 9 0 1 0 0-18',check:'M4 12l5 5L20 6',calendar:'M5 3v4M19 3v4M3 9h18M5 5h14a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2',layers:'M12 3 21 8 12 13 3 8 12 3z',spark:'M12 2v20M2 12h20M5 5l14 14M19 5 5 19'};
let greetingPending=false;
function greetingPrefix(code,hour){
 const byTime=hour<6||hour>=19?'Buenas noches':hour<12?'Buenos días':'Buenas tardes';
 switch(code){
  case 'new':return 'Un gusto';
  case 'clear':return hour>=12&&hour<19?'Qué gusto verte':byTime;
  case 'review':return 'Gracias';
  case 'extension':return 'Qué bueno verte';
  default:return byTime;
 }
}
function revealGreeting(){
 if(!greetingPending||!state.view||document.hidden||!document.body.classList.contains('gx-v2-private-visible')||
    document.body.classList.contains('gx-v2-handoff-active')||!$('gx-v2-handoff').hidden)return;
 const line=$('greeting').querySelector('.greeting-line');
 if(!line.getClientRects().length)return;
 greetingPending=false;
 if(reduced()||!line.animate)return;
 // Una sola entrada, sin separar el nombre del saludo ni ocultar el texto.
 line.getAnimations().forEach(animation=>{if(animation.id==='gx-greeting-in')animation.cancel()});
 line.animate([{transform:'translateY(4px)',opacity:.38},{transform:'translateY(0)',opacity:1}],
  {id:'gx-greeting-in',duration:380,easing:'cubic-bezier(.22,.75,.28,1)'});

}
function updateGreeting(name,code){
 const h=$('greeting'),line=h.querySelector('.greeting-line');
 const prefix=greetingPrefix(code,new Date().getHours());
 const phrase=prefix+', '+name;
 if(state.lastState&&h.getAttribute('aria-label')===phrase&&line.querySelector('.name'))return;
 const lead=document.createElement('span'),person=document.createElement('span');
 lead.className='word';lead.textContent=prefix+',';
 person.className='word name';person.textContent=name;
 person.style.overflowWrap='anywhere';
 line.replaceChildren(lead,' ',person);
 h.setAttribute('aria-label',phrase);
 greetingPending=true;
 requestAnimationFrame(revealGreeting);
}
window.addEventListener('goxion:v2-handoff:finished',revealGreeting);
new MutationObserver(revealGreeting).observe(document.body,{attributes:true,attributeFilter:['class']});
document.addEventListener('visibilitychange',()=>{
 if(document.hidden||!state.view||!state.lastState)return;
 updateGreeting(firstName(),state.lastState);
 revealGreeting();
});
// Gesto expresivo, independiente de la transición Morficons y del CTA.
const heroIcon=$('focus-icon');
const heroGestures=new Set(['check','alert','calendar','layers','spark']);
function replayHeroGesture(event){
 if(!heroGestures.has(heroIcon.dataset.icon)||reduced()||document.hidden)return;
 event.stopPropagation();
 heroIcon.classList.remove('gx-focus-once');
 void heroIcon.offsetWidth;
 heroIcon.classList.add('gx-focus-once');
}
heroIcon.addEventListener('click',replayHeroGesture);
heroIcon.addEventListener('keydown',event=>{
 if(!['Enter',' '].includes(event.key)||event.repeat||!heroGestures.has(heroIcon.dataset.icon))return;
 event.preventDefault();replayHeroGesture(event);
});
const heroStates=window.GOXION_HERO_STATES?.create({card:$('focus'),logo,openCancellation:id=>{const tile=[...$('gxs-list').querySelectorAll('.gxs-card')].find(el=>el.dataset.service===String(id));if(tile&&!serviceOperation){if(!tile.classList.contains('is-open'))tile.querySelector('.gxs-trigger').click();setServiceStage(tile,'cancel');tile.scrollIntoView({behavior:reduced()?'auto':'smooth',block:'start'})}}});
function renderHero(){
 const s=heroState(state.view),prev=state.lastState;state.lastState=s[0];
 const card=$('focus');card.dataset.state=s[0];card.dataset.tone=s[3];
 const title=$('focus-title');if(title.textContent!==s[1]){
  title.textContent=s[1];
  if(!reduced()&&title.animate)title.animate([{opacity:0,filter:'blur(10px)',transform:'translateY(20px)'},{opacity:1,filter:'blur(0)',transform:'translateY(0)'}],{duration:560,easing:'cubic-bezier(.18,.85,.2,1)'});
 }
 $('focus-meta').textContent=s[2];$('focus-action').textContent=s[0]==='new'?'Ver catálogo':s[0]==='cancellation'?'Ver seguimiento':'Ver mi cuenta';$('focus-action').setAttribute('aria-label',s[0]==='new'?'Abrir catálogo oficial':s[0]==='cancellation'?'Consultar la solicitud de cancelación':'Abrir mi estado de cuenta oficial');
 const icon=heroIcon;if(prev!==s[0])icon.classList.remove('gx-focus-once');icon.dataset.icon=s[4];
 const interactive=heroGestures.has(s[4])&&!reduced();
 if(interactive){icon.removeAttribute('aria-hidden');icon.setAttribute('role','button');icon.setAttribute('tabindex','0');icon.setAttribute('aria-label','Reproducir animación del icono de estado')}
 else{icon.setAttribute('aria-hidden','true');icon.removeAttribute('role');icon.removeAttribute('tabindex');icon.removeAttribute('aria-label')}
 const path=$('state-path'),shape=paths[s[4]]||paths.check;
 if(prev!==s[0]||path.getAttribute('d')!==shape){if(iconHandle){try{iconHandle.morphTo(shape,'smooth')}catch(_){path.setAttribute('d',shape)}}else path.setAttribute('d',shape);}
 updateGreeting(firstName(),s[0]);
 const c=state.view.cliente,account=state.view.estado_cuenta;
 const prepaid=window.GOXION_FINANCIAL?.prepaidBalance?.(account);
 $('gxi-account-info').textContent=account?.publicable===true&&prepaid?.rows.length
 ?(account.fuente_saldo==='obligaciones_b2'?'Exigible hoy · ':'Saldo pendiente · ')+data.money(prepaid.due/100)+'.'+(prepaid.total>prepaid.due?' Saldo con vencimientos futuros · '+data.money(prepaid.total/100)+'.':'')
 :account?.publicable===true && Number.isFinite(Number(account.total_actual))
 ?'Importe confirmado por GOXION: '+data.money(account.total_actual)+'. Fecha principal de pago: día '+(Number(c.dia_pago)||15)+'.'
 :'Consulta tus movimientos registrados. Cuando el estado de cuenta esté conciliado, GOXION confirmará los importes y fechas de pago.';
 card.setAttribute('aria-label',s[1]+'. '+s[2]+'. Estado informativo; utiliza el botón para consultar.');
 window.GOXION_PRORROGA?.sync?.(state.view,s[0]);
 heroStates?.update(state.view,s[0]);
}
$('focus-action').addEventListener('click',event=>{
 event.stopPropagation();
 if(state.lastState==='new'){navigate('catalog');return}
 if(state.lastState==='cancellation'){
  const s=state.view?.servicios?.find(x=>['solicitada','aprobada'].includes(clean(x.cancelacion?.estado)));
  const tile=[...$('gxs-list').querySelectorAll('.gxs-card')].find(el=>el.dataset.service===String(s?.id));
  if(tile){if(serviceOperation)return;if(!tile.classList.contains('is-open'))tile.querySelector('.gxs-trigger').click();setServiceStage(tile,'cancel');tile.scrollIntoView({behavior:reduced()?'auto':'smooth',block:'start'});return}
 }
 // Reutiliza la ruta original hacia index.html o B2 multifecha.
 if(typeof window.irAlTicket==='function'){window.irAlTicket();return}
 const toast=$('gxn-toast');
 toast.textContent='No pudimos abrir el estado de cuenta. Inténtalo nuevamente.';
 toast.hidden=false;
 window.setTimeout(()=>{toast.hidden=true},3700);
});
function missionInfo(view){
 const g=view.gamificacion||{};
 let tasks=g.misiones_activas===false?[]:String(g.tareas||'').split(/\r?\n/).map(x=>x.trim()).filter(Boolean);
 const pushOfficial=tasks.length===2&&["PUSH_OFICIAL_ACTIVAR","PUSH_OFICIAL_FEEDBACK"].every(tag=>tasks.some(task=>task.endsWith("["+tag+"]")));
 const claimedOfficial=g.push_campaign?.claimed===true;
 if(pushOfficial&&!claimedOfficial&&g.push_campaign?.active!==true)tasks=[];
 const version=Number(g.misiones_version||1);
 const doneSet=new Set((view.misiones_progreso||[]).filter(x=>x.misiones_version==null||Number(x.misiones_version)===version).map(x=>Number(x.mision_index)));
 const matchedM1=g.m1_round?.stage===1&&Number(g.m1_round.version)===version&&Number(g.m1_round.cycle)===Number(g.cupon_ciclo);
 if(matchedM1&&!g.m1_round.active&&!g.m1_round.claimed)tasks=[];
 const done=tasks.filter((x,i)=>doneSet.has(i)).length;
 const claimed=g.cupon_reclamado_ciclo!=null?Number(g.cupon_reclamado_ciclo)>=Math.max(1,Number(g.cupon_ciclo||1)):g.cupon_reclamado===true;
 const pushPilot=(tasks.length===2||tasks.length===3)&&["PUSH_PILOTO_ACTIVAR","PUSH_PILOTO_FEEDBACK"].every(tag=>tasks.some(task=>task.endsWith("["+tag+"]")));
 const welcome=matchedM1&&tasks.length===3&&['CATALOGO','SOPORTE','ESTADO'].every(tag=>tasks.some(task=>task.endsWith('['+tag+']')));
 return {welcome,pushPilot,pushOfficial:pushOfficial&&tasks.length>0,tasks,doneSet,done,total:tasks.length,ready:tasks.length>0&&done>=tasks.length,claimed:pushOfficial?claimedOfficial&&claimed:claimed,discount:Number(g.descuento||0)};
}
// The signed pilot gate owns access; no sample progress persists or enters state.view.
function m1Current(){
 if(!m1Stage||!state.view||!sessionToken||TOKEN()!==sessionToken||window.GOXION_PUSH_K3?.canInvite?.()!==true){m1Sample=null;return null}
 if(!m1Sample||m1Sample.session!==sessionToken||m1Sample.account!==String(state.view.cliente?.id)){
  const tasks=m1Stage==='bienvenida'?['Explora el catálogo [CATALOGO]','Conoce las opciones de soporte [SOPORTE]','Consulta tu estado de cuenta [ESTADO]']:['Activa tus avisos [PUSH_OFICIAL_ACTIVAR]','Comparte tu experiencia [PUSH_OFICIAL_FEEDBACK]'];
  m1Sample={session:sessionToken,account:String(state.view.cliente?.id),tasks,done:new Set(),claimed:false,discount:m1Stage==='bienvenida'?5:10};
 }
 return m1Sample;
}
function m1Detail(){
 const sample=m1Current();
 if(!sample)return {label:'Misiones',num:'—',unit:'vista previa',pct:0,meter:false,emoji:'🎯',title:'Vista previa de misiones',accent:'misiones',
  copy:'Disponible únicamente para el perfil de prueba autorizado.',note:'No se modificarán tus misiones reales.',progress:'Sin actividades',action:'',tasks:{total:0,done:0,doneSet:new Set(),claimed:false,ready:false,discount:0},phase:'none',preview:true};
 const {tasks,done:doneSet,claimed,discount}=sample,total=tasks.length,done=doneSet.size,ready=done===total,first=m1Stage==='bienvenida';
 return {label:'Misiones',num:done+'/'+total,unit:'de muestra',pct:100*done/total,meter:true,emoji:claimed?'✅':ready?'🏆':first?'🚀':'🔔',
  title:claimed?'Cupón reclamado':ready?'¡Recompensa disponible!':first?'Descubre tu espacio':'Conéctate a GOXION',
  accent:claimed?'reclamado':ready?'disponible!':first?'espacio':'GOXION',
  copy:'Vista previa · sin cambios en tus misiones reales.',note:'Ejemplo de recompensa: '+discount+'%. Esta revisión no genera beneficios ni envía avisos.',
  progress:done+' de '+total+' misiones',action:claimed?'Cerrar vista previa':ready?'Simular canje':'Continuar misión',
  tasks:{tasks,total,done,doneSet,ready,claimed,discount},phase:claimed?'claimed':ready?'ready':'active',preview:true};
}
function benefitState(key){
 if(key==='mission'&&m1Stage)return m1Detail();
 const v=state.view,c=v.cliente,mi=missionInfo(v),ref=v.referidos?.[0]||null;
 const effective=v.estado_cuenta?.lealtad?.pagos_efectivos;
 const verified=effective!=null&&Number.isFinite(Number(effective));
 const streak=verified?Math.max(0,Number(effective)):0;
 const lost=v.finanzas_b2?.calendario_financiero?.lealtad_global_perdida===true||v.estado_cuenta?.lealtad?.racha_reiniciada_virtual===true||c.racha_reiniciada_virtual===true||v.gamificacion?.racha_reiniciada_virtual===true||(streak===0&&v.pagos?.some((p,i)=>i===0&&clean(p.lealtad_efecto)==='reinicio'));
 if(key==='loyalty'){
  if(!verified&&!lost)return {label:'Lealtad',num:'—',unit:'por verificar',pct:0,meter:false,emoji:'⭐',title:'Verificando tu racha',accent:'racha',copy:'No pudimos consultar tu avance efectivo. Se sincronizará al recuperar la conexión.',note:'Solo mostramos pagos efectivos confirmados por el motor financiero.',progress:'Pendiente de sincronización',action:'Mis niveles',phase:'unknown'};
  const effectiveStreak=lost?0:streak;
  const target=effectiveStreak<4?4:9,shown=Math.min(effectiveStreak,target);
  return {label:'Lealtad',level:lost?0:(v.estado_cuenta?.lealtad?.nivel!=null&&[0,1,2].includes(Number(v.estado_cuenta.lealtad.nivel))?Number(v.estado_cuenta.lealtad.nivel):effectiveStreak>=9?2:effectiveStreak>=4?1:0),num:shown+'/'+target,unit:'pagos seguidos',pct:100*shown/target,meter:true,emoji:lost?'💔':'⭐',
   title:lost?'Tu racha se reinició':'Tu constancia crece',accent:lost?'reinició':'crece',
   copy:lost?'Puedes volver a acumular pagos puntuales para recuperar tu avance.':'Tu constancia se acredita con los pagos confirmados.',
   note:'Nivel 1: 4 pagos puntuales (3% de descuento). Nivel 2: 9 pagos puntuales (6%). La racha depende del estado oficial de lealtad.',progress:shown+' de '+target+' pagos',action:'Mis niveles',phase:lost?'lost':'active'};
 }
 if(key==='referral'){
  const months=Math.max(0,Math.min(3,Number(ref?.meses_efectivos??ref?.meses_override??ref?.meses??0)||0));
  const count=Number(ref?.plataformas??(Array.isArray(ref?.servicios)?ref.servicios.length:0))||0;
  const claimed=ref?.beneficio_reclamado===true,ready=!!ref&&!claimed&&count>=2&&months>=3;
  return {label:'Referidos',num:ref?months+'/3':'Invita',unit:ref?'meses válidos':'sin referidos',pct:months/3*100,meter:!!ref&&months>0,
   emoji:claimed?'💝':ready?'🎁':ref?'🎁':'🫂',title:claimed?'Beneficio reclamado':ready?'¡Beneficio desbloqueado!':ref?'Tu invitado avanza':'Invita y gana',
   accent:claimed?'reclamado':ready?'desbloqueado!':ref?'avanza':'gana',
   copy:ref?String(count)+' servicios · '+months+' meses validados.':'Comparte GOXION para comenzar a obtener beneficios.',
   note:'Para acceder al mes gratis se requieren al menos 2 servicios durante 3 meses válidos.',
   progress:months+' de 3 meses',action:claimed?'Ver historial':ready?'Reclamar mes gratis':'Compartir invitación',
   phase:claimed?'claimed':ready?'ready':ref?'active':'none'};
 }
 if(mi.welcome&&!mi.claimed&&!mi.ready)return {label:'Misiones',num:mi.done+'/'+mi.total,unit:'completadas',pct:100*mi.done/mi.total,meter:true,
  emoji:'🚀',title:'Descubre tu espacio',accent:'espacio',copy:'Explora tus servicios y las opciones de ayuda.',
  note:'Completa tus tres actividades para obtener el descuento de '+mi.discount+'% durante tu ronda.',progress:mi.done+' de '+mi.total+' misiones',
  action:'Continuar misión',tasks:mi,phase:'active'};
 if(mi.pushPilot)return {label:'Misiones',num:mi.done+'/'+mi.total,unit:'completadas',pct:100*mi.done/mi.total,meter:true,emoji:'🔔',title:'Conéctate a GOXION',accent:'GOXION',copy:mi.ready?'¡Completaste tus actividades!':'Recibe tus avisos donde estés.',note:'La activación y la respuesta se validan en el servidor. Canje del 20% pendiente de aprobación.',progress:mi.done+' de '+mi.total+' misiones',action:mi.ready?'Ver avisos':'Continuar misión',tasks:mi,phase:'active'};
 if(mi.pushOfficial&&!mi.claimed&&!mi.ready)return {label:'Misiones',num:mi.done+'/'+mi.total,unit:'completadas',pct:100*mi.done/mi.total,meter:true,emoji:'🔔',title:'Conéctate a GOXION',accent:'GOXION',copy:'Recibe tus avisos donde estés.',note:'10% para el próximo periodo elegible, sin acumular con otros descuentos. Completa y reclama durante la campaña.',progress:mi.done+' de '+mi.total+' misiones',action:'Continuar misión',tasks:mi,phase:'active'};
 return {label:'Misiones',num:mi.total?mi.done+'/'+mi.total:'—',unit:mi.total?'completadas':'sin tareas',pct:mi.total?100*mi.done/mi.total:0,meter:mi.total>0,
   emoji:mi.claimed?'✅':mi.ready?'🏆':'🎯',title:mi.claimed?'Cupón reclamado':mi.ready?'¡Recompensa disponible!':mi.total?'Tu progreso continúa':'Sin misiones activas',
   accent:mi.claimed?'reclamado':mi.ready?'disponible!':mi.total?'continúa':'activas',
   copy:mi.total?'Has completado '+mi.done+' de '+mi.total+' actividades.':'Vuelve pronto para descubrir nuevas actividades.',
   note:mi.pushOfficial?'10% para el próximo periodo elegible, sin acumular con otros descuentos. Completa y reclama durante la campaña.':'Las misiones solo se acreditan al validarse. El descuento aprobado es '+mi.discount+'%.',
   progress:mi.done+' de '+mi.total+' misiones',action:mi.claimed?'Ver historial':mi.ready?'Aplicar cupón':'Continuar misión',
   tasks:mi,phase:mi.claimed?'claimed':mi.ready?'ready':'active'};
}
function updateMini(tile,detail){
 tile.dataset.phase=detail.phase;tile.dataset.ready=String(detail.phase==='ready');
 tile.querySelector('.gxb-number').textContent=detail.num;
 tile.querySelector('.gxb-emoji').textContent=detail.emoji;
 tile.querySelector('.gxb-unit').textContent=detail.unit;
 const level=tile.querySelector('.gxb-level');if(level){level.hidden=!(detail.level>0);level.textContent=detail.level>0?'Nivel '+detail.level:'';}
 const progress=tile.querySelector('.gxb-mini-progress');
 progress.hidden=!detail.meter;progress.firstElementChild.style.setProperty('--gxb-pct',Math.max(0,Math.min(100,detail.pct))+'%');
 tile.setAttribute('aria-label',detail.label+(detail.level>0?', Nivel '+detail.level:'')+', '+detail.num+' '+detail.unit+', abrir detalle');
}
// La respuesta confirmada por la API de misiones es la fuente inmediata.
function celebrateBenefit(mission=false){
 if(reduced()||document.hidden)return;
 if(mission&&typeof window.mostrarMisionCompletada==='function')window.mostrarMisionCompletada();
 // Exactamente la celebración oficial. Una sola ráfaga por operación,
 // nunca tres ráfagas simultáneas desde el panel antiguo oculto.
 if(typeof window.lanzarConfeti==='function')window.lanzarConfeti();
}
function applyMissionReceipt(result,token){
 if(!state.view||TOKEN()!==token||result?.ok!==true||!Array.isArray(result.progreso))return;
 const version=Number(state.view.gamificacion?.misiones_version||1);
 if(Number(result.misiones_version??version)!==version){void refreshClient();return}
 const before=missionInfo(state.view).doneSet;
 const progress=result.progreso;
 state.view.misiones_progreso=progress;benefitRevision++;
 const after=missionInfo(state.view).doneSet;
 renderBenefits();
 if([...after].some(i=>!before.has(i))){
  const panel=$('gxb-panel');
  if(!panel.hidden&&panel.dataset.benefit==='mission')requestAnimationFrame(()=>panel.classList.add('gxb-task-checks-active'));
  celebrateBenefit(true);
 }
}
function bindOfficialMissionReceipts(){
 const api=window.goxionMissionAPI;if(!api)return;
 // El controlador oficial sigue completando las tareas en servidor.
 // Se conserva su actualización legacy, pero no se reproduce el confeti dos veces.
 const originalVisual=window.marcarMisionVisual;
 if(typeof originalVisual==='function')window.marcarMisionVisual=function(index,btn,celebrate=true){
  return originalVisual.call(this,index,btn,state.view?false:celebrate);
 };
 for(const name of ['completeIndex','completeType','importLegacy']){
  const original=api[name];if(typeof original!=='function')continue;
  api[name]=async function(...args){
   const token=TOKEN(),result=await original.apply(this,args);
   if(name==='importLegacy'){
    if(state.view&&TOKEN()===token&&result?.ok===true&&Array.isArray(result.progreso)){state.view.misiones_progreso=result.progreso;benefitRevision++;renderBenefits()}
   }else applyMissionReceipt(result,token);
   return result;
  };
 }
}
function renderBenefits(){
 document.querySelectorAll('#gxb-row .gxb-tile').forEach(tile=>updateMini(tile,benefitState(tile.dataset.gxb)));
 if(!$('gxb-panel').hidden){const key=$('gxb-panel').dataset.benefit;if(key){const digest=JSON.stringify(benefitState(key),(_k,v)=>v instanceof Set?[...v]:v);if($('gxb-panel').dataset.detailDigest!==digest)window.GOXION_V2_UPDATE_PANEL?.(key)}}
}
// Per-task hints explain the existing trigger without changing the trigger itself.
function missionInstruction(raw){
 const type=String((String(raw).match(/\[([^\]]+)\]\s*$/)||[])[1]||'MANUAL').toUpperCase().split(':')[0];
 const hints={
  CATALOGO:'Abre el Catálogo y revisa los servicios.',PAGO:'Envía tu comprobante de pago desde tu estado de cuenta.',
  SOPORTE:'Abre Soporte para consultar las opciones de ayuda.',FEEDBACK:'Envía tus comentarios desde el formulario de la misión.',
  REFERIDOS:'Abre el panel de Referidos desde esta misión.',COMPARTIR:'Comparte tu invitación de GOXION.',
  LINK:'Abre el enlace de esta actividad.',MI_ESPACIO:'Revisa tu Mi Espacio y sigue la indicación de la misión.',
  ESTADO:'Consulta tu estado de cuenta y sigue la indicación de la misión.',LEALTAD:'Consulta tu progreso de Lealtad.',
  BENEFICIOS:'Revisa tus beneficios en Mi Espacio.',MANUAL:'Sigue la instrucción de esta actividad y confirma cuando corresponda.',
  PUSH_PILOTO_GUIA:'Consulta cómo activar tus avisos.',PUSH_PILOTO_ACTIVAR:'Activa los avisos desde la campana. En iPhone, abre GOXION desde Inicio.',
  PUSH_PILOTO_FEEDBACK:'Envía un aviso de prueba y responde si te llegó desde la tarjeta inteligente.',
  PUSH_OFICIAL_ACTIVAR:'Activa los avisos desde la campana. En iPhone, abre GOXION desde Inicio.',PUSH_OFICIAL_FEEDBACK:'Envía un aviso de prueba y responde si te llegó desde la tarjeta inteligente.'
 };
 return hints[type]||'Sigue la indicación de esta actividad. Se acredita al validar su acción.';
}
function setBenefitPanel(detail,key){
 const titleNode=$('gxb-title');const full=detail.title,accent=detail.accent;const at=full.lastIndexOf(accent);
 titleNode.replaceChildren(document.createTextNode(full.slice(0,at>=0?at:full.length)));
 if(at>=0){const span=document.createElement('span');span.className='gxb-title-accent';span.textContent=accent;titleNode.append(span,document.createTextNode(full.slice(at+accent.length)))}
 const panel=$('gxb-panel');panel.dataset.benefit=key;panel.dataset.phase=detail.phase;panel.dataset.detailDigest=JSON.stringify(detail,(_k,v)=>v instanceof Set?[...v]:v);panel.toggleAttribute('data-gxb-push-pilot',key==='mission'&&(detail.preview===true||detail.tasks?.pushPilot===true||detail.tasks?.pushOfficial===true));
 $('gxb-copy').textContent=detail.copy;
 const content=$('gxb-content');
 const total=key==='loyalty'?(detail.num.split('/')[1]||'4'):key==='referral'?'3':String(detail.tasks.total);
 const now=key==='loyalty'?Number(detail.num.split('/')[0]):key==='referral'?Number(detail.progress.split(' ')[0]):detail.tasks.done;
 let html=detail.meter?'<div class="gxb-metric-head"><span>'+esc(detail.label)+'</span><strong>'+esc(detail.progress)+'</strong></div><div class="gxb-meter" role="progressbar" aria-valuemin="0" aria-valuemax="'+esc(total)+'" aria-valuenow="'+esc(now)+'"><span style="width:'+Math.max(0,Math.min(100,detail.pct))+'%"></span></div>':'';
 if(key==='mission'&&detail.tasks.total){
  html+='<ul class="gxb-tasks">'+detail.tasks.tasks.map((raw,index)=>{
   const done=detail.tasks.doneSet.has(index);
   const label=String(raw).replace(/\[[^\]]+\]/g,'').trim();
   const icon=done?'<svg viewBox="0 0 24 24"><path d="m5 12 4 4L19 6"/></svg>':'<svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="8"/><path d="M12 8v4l3 2"/></svg>';
   const row='<span class="gxb-task-main"><span class="gxb-task-check" aria-hidden="true">'+icon+'</span><span>'+esc(label)+'</span></span><small>'+(done?'Completada':'Pendiente')+'</small>';
   const hintId='gxb-task-hint-'+index;
   const info='<button type="button" class="gx-mission-task-info" data-gxb-mission-info="'+index+'" aria-label="Cómo completar '+esc(label)+'" aria-controls="'+hintId+'" aria-expanded="false"><svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M12 11v5m0-8h.01"/></svg></button><p class="gx-mission-task-hint" id="'+hintId+'" hidden>'+esc(detail.preview?'Actividad de muestra: tócala para ver cómo se marca, sin realizar ninguna acción real.':missionInstruction(raw))+'</p>';
   return '<li data-status="'+(done?'done':'pending')+'">'+(done?row:'<button type="button" class="gxb-task-row" data-gxb-mission="'+index+'" aria-label="Realizar '+esc(label)+'">'+row+'</button>'+info)+'</li>';
  }).join('')+'</ul>';
 }
 const level=Number(detail.level||0);
 let summary=key==='mission'&&detail.tasks.pushPilot?'Recompensa prevista: '+detail.tasks.discount+'% · Canje en validación.':key==='loyalty'?(detail.phase==='unknown'?'Avance pendiente de confirmar.':detail.phase==='lost'?'Tu siguiente pago puntual inicia una nueva racha.':level===2?'Nivel 2 alcanzado · 6% de descuento.':level===1?'Nivel 1 alcanzado · 3% de descuento.':'Al completar 4 pagos puntuales podrás alcanzar el Nivel 1.'):key==='referral'?(detail.phase==='claimed'?'Tu beneficio ya fue registrado.':detail.phase==='ready'?'Tu mes gratis está listo para reclamar.':detail.phase==='active'?'Cada mes válido te acerca a la recompensa de un mes gratis.':'Invita a alguien y podrás obtener un mes gratis.'):(detail.tasks.claimed?'Tu cupón ya fue registrado.':detail.tasks.ready?'Cupón disponible: '+detail.tasks.discount+'% de descuento.':detail.tasks.total?'Recompensa al completar tus actividades: '+detail.tasks.discount+'%.':'Las misiones te permiten obtener descuentos al completar actividades.');
 if(detail.preview)summary=detail.tasks.claimed?'Vista previa completada. No se generó un cupón real.':detail.tasks.total?'Recompensa de muestra: '+detail.tasks.discount+'%.':'Las misiones reales permanecen intactas.';
 const conditions=detail.preview?detail.note:key==='loyalty'?'Solo cuentan los pagos puntuales confirmados. Si pierdes la racha, puedes comenzar de nuevo.':key==='mission'&&!detail.tasks.total&&!detail.tasks.claimed?'Las actividades y sus recompensas se habilitan cuando hay una campaña activa.':detail.note;
 const levels='Nivel 1: 4 pagos puntuales · 3%. Nivel 2: 9 pagos puntuales · 6%.';
 html+='<div class="gxb-note-slot"><p class="gxb-note" data-gxb-note="summary" aria-hidden="false">'+esc(summary)+'</p><p class="gxb-note" id="gxb-inline-conditions" data-gxb-note="conditions" aria-hidden="true">'+esc(conditions)+'</p>'+(key==='loyalty'?'<p class="gxb-note" data-gxb-note="levels" aria-hidden="true">'+esc(levels)+'</p>':'')+'</div>';
 content.innerHTML=html;
 $('gxb-panel-emoji').textContent=detail.emoji;
 $('gxb-action').textContent=detail.action;$('gxb-action').hidden=key==='mission'&&!detail.tasks.total&&!detail.tasks.claimed;
 panel.dataset.infoMode='summary';
 $('gxb-rules').setAttribute('aria-expanded','false');
 $('gxb-rules').setAttribute('aria-label','Ver condiciones');
 $('gxb-action').removeAttribute('aria-expanded');
 if(key==='loyalty')$('gxb-action').setAttribute('aria-expanded','false');
 $('gxb-feedback').textContent='';
 panel.classList.remove('gxb-task-checks-active');
 panel.setAttribute('aria-label',detail.label+' · '+detail.title);
}
function setupBenefits(){
 const root=document.querySelector('.gxb-wrap'),row=$('gxb-row'),panel=$('gxb-panel');
 const tiles=[...row.querySelectorAll('.gxb-tile')],close=$('gxb-dismiss'),action=$('gxb-action'),rules=$('gxb-rules');
 const feedback=$('gxb-feedback'),expandedEmoji=$('gxb-panel-emoji');
 const text=id=>$(id),prefersReduced=reduced;
 let current=null,busy=false,missionBusy=false;
 const sourceFor=key=>tiles.find(tile=>tile.dataset.gxb===key);
 function updatePanel(key){const mode=panel.dataset.benefit===key&&!panel.hidden?panel.dataset.infoMode:'summary';setBenefitPanel(benefitState(key),key);if(mode&&mode!=='summary')setInfoOpen(mode)}
 window.GOXION_V2_UPDATE_PANEL=updatePanel;
 window.GOXION_V2_OPEN_BENEFIT=async key=>{if(busy)return false;if(current&&current!==key)await collapse();if(!current)await open(key);return current===key};
 window.GOXION_V2_RESET_BENEFITS=()=>{
  current=null;busy=false;
  panel.hidden=true;row.hidden=false;
  panel.style.opacity='';panel.style.visibility='';row.style.visibility='';row.style.opacity='';
  tiles.forEach(tile=>tile.setAttribute('aria-expanded','false'));
 };
 function reducedOrUnsupported(){return prefersReduced()||!Element.prototype.animate}
 function coordinates(rect){return {left:rect.left+'px',top:rect.top+'px',width:rect.width+'px',height:rect.height+'px'}}
 function snapshotEmoji(element){
  const rect=element.getBoundingClientRect();
  return {rect,text:element.textContent};
 }
 function animationFinished(animation){return animation?animation.finished.catch(()=>{}):Promise.resolve()}
 async function transition(sourceRect,targetRect,startEmoji,endEmoji,opening){
  if(reducedOrUnsupported())return;
  let surface=null,floating=null;
  const animations=[];
  try{
   surface=document.createElement('div');
   surface.className='gxb-morph-surface';
   Object.assign(surface.style,coordinates(sourceRect),{borderRadius:opening?'20px':'26px'});
   document.body.appendChild(surface);
   // Geometry captured before either original surface is hidden.
   const from=startEmoji.rect,to=endEmoji.rect;
   const emojiSize=Math.max(from.width,to.width,35);
   floating=document.createElement('span');
   floating.className='gxb-morph-emoji';
   floating.textContent=startEmoji.text;
   floating.style.fontSize=emojiSize+'px';
   floating.style.left=(from.left+from.width/2)+'px';
   floating.style.top=(from.top+from.height/2)+'px';
   document.body.appendChild(floating);
   const surfaceAnim=surface.animate([
     Object.assign({},coordinates(sourceRect),{borderRadius:opening?'20px':'26px',opacity:1}),
     Object.assign({},coordinates(targetRect),{borderRadius:opening?'26px':'20px',opacity:1})
   ],{duration:455,easing:'cubic-bezier(.18,.86,.22,1)',fill:'forwards'});
   animations.push(surfaceAnim);
   const eAnim=floating.animate([
     {left:(from.left+from.width/2)+'px',top:(from.top+from.height/2)+'px',opacity:opening?1:.34,transform:'translate(-50%,-50%) rotate('+(opening?-8:-12)+'deg) scale('+(from.width/emojiSize)+')'},
     {left:(to.left+to.width/2)+'px',top:(to.top+to.height/2)+'px',opacity:opening?.34:1,transform:'translate(-50%,-50%) rotate('+(opening?-12:-8)+'deg) scale('+(to.width/emojiSize)+')'}
   ],{duration:455,easing:'cubic-bezier(.22,.72,.18,1)',fill:'forwards'});
   animations.push(eAnim);
   // The real surface fades in underneath the moving surface, never popping in at the end.
   const realSurface=opening?panel:row;
   const reveal=realSurface.animate([{opacity:0},{opacity:1}],{
    duration:190,delay:255,easing:'ease-out',fill:'forwards'
   });
   animations.push(reveal);
   await Promise.all(animations.map(animationFinished));
   realSurface.style.opacity='1';
  }finally{
   animations.forEach(a=>{try{a.cancel()}catch(_){}});
   if(surface)surface.remove();
   if(floating)floating.remove();
  }
 }
 function animateContent(){
  const nodes=[panel.querySelector('.gxb-head'),text('gxb-copy'),text('gxb-content'),panel.querySelector('.gxb-foot')];
  if(reducedOrUnsupported())return;
  if(panel.querySelector('.gxb-tasks')){
   panel.classList.remove('gxb-task-checks-active');
   void panel.offsetWidth;
   panel.classList.add('gxb-task-checks-active');
  }
  nodes.forEach((node,index)=>{if(node)node.animate(
   [{opacity:0,transform:'translateY(9px)'},{opacity:1,transform:'translateY(0)'}],
   {duration:300,delay:45+index*27,easing:'cubic-bezier(.16,1,.3,1)'}
  )});
  const meter=panel.querySelector('.gxb-meter>span');
  if(meter)meter.animate([{transform:'scaleX(0)'},{transform:'scaleX(1)'}],
     {duration:850,easing:'cubic-bezier(.16,1,.3,1)'});
 }
 async function open(key){
  if(busy||current)return;
  const tile=sourceFor(key);if(!tile)return;
  busy=true;current=key;
  const sourceRect=tile.getBoundingClientRect();
  const sourceEmoji=snapshotEmoji(tile.querySelector('.gxb-emoji'));
  try{
   updatePanel(key);
   tiles.forEach(button=>button.setAttribute('aria-expanded',String(button===tile)));
   row.hidden=true;
   panel.hidden=false;
   panel.style.visibility='hidden';
   panel.style.opacity='0';
   const targetRect=panel.getBoundingClientRect();
   const targetEmoji=snapshotEmoji(expandedEmoji);
   if(!reducedOrUnsupported()){
    panel.style.visibility='visible'; // La superficie no aparece hasta completar el movimiento.
    expandedEmoji.style.visibility='hidden';
    await transition(sourceRect,targetRect,sourceEmoji,targetEmoji,true);
   }
   panel.style.visibility='';
   panel.style.opacity='';
   expandedEmoji.style.visibility='';
   animateContent();
   close.focus({preventScroll:true});
  }catch(e){
   panel.hidden=true;row.hidden=false;current=null;
   tiles.forEach(button=>button.setAttribute('aria-expanded','false'));
  }finally{
   panel.style.opacity='';panel.style.visibility='';expandedEmoji.style.visibility='';
   busy=false;
  }
 }
 async function collapse(){
  if(busy||!current)return;
  busy=true;
  const key=current;
  const tile=sourceFor(key);
  const sourceRect=panel.getBoundingClientRect();
  const sourceEmoji=snapshotEmoji(expandedEmoji);
  try{
   // Se mide la fila de destino en su flujo real sin mostrar una segunda tarjeta.
   panel.hidden=true;
   row.hidden=false;
   row.style.visibility='hidden';
   const targetRect=tile.getBoundingClientRect();
   const targetEmoji=snapshotEmoji(tile.querySelector('.gxb-emoji'));
   row.style.visibility='';
   row.style.opacity='0';
   if(!reducedOrUnsupported())await transition(sourceRect,targetRect,sourceEmoji,targetEmoji,false);
   row.style.opacity='';
   row.style.visibility='';
   tiles.forEach(button=>button.setAttribute('aria-expanded','false'));
   current=null;
   tile.focus({preventScroll:true});
  }catch(e){
   row.style.visibility='';
   row.hidden=false;panel.hidden=true;current=null;
  }finally{
   row.style.visibility='';row.style.opacity='';expandedEmoji.style.removeProperty('--gxb-info-lock');busy=false;
  }
 }
 // One reserved text slot; no additional surface or geometry changes.
 function setInfoOpen(mode){
  if(!['summary','conditions','levels'].includes(mode))mode='summary';
  if(mode==='levels'&&current!=='loyalty')mode='summary';
  panel.dataset.infoMode=mode;
  panel.querySelectorAll('[data-gxb-note]').forEach(node=>node.setAttribute('aria-hidden',String(node.dataset.gxbNote!==mode)));
  rules.setAttribute('aria-expanded',String(mode==='conditions'));
  rules.setAttribute('aria-label',mode==='conditions'?'Ocultar condiciones':'Ver condiciones');
  if(current==='loyalty')action.setAttribute('aria-expanded',String(mode==='levels'));
 }
 function invitation(){
  const client=state.view?.cliente;if(!client)return null;
  const phone=String(window.GOXION_CORE?.BUSINESS?.WHATSAPP||(typeof NUMERO_GOXION!=='undefined'?NUMERO_GOXION:'')).replace(/\D/g,'');
  if(!/^\d{10,15}$/.test(phone))return null;
  const msg='Hola, quiero unirme a GOXION. Vengo invitado por el cliente '+client.nombre+' ('+client.folio+').';
  return 'https://wa.me/'+phone+'?text='+encodeURIComponent(msg);
 }
 async function shareInvitation(){
  const token=TOKEN(),url=invitation();if(!url){feedback.textContent='No se pudo preparar la invitación.';return}
  try{
   const payload={text:'Conoce GOXION y sus servicios.',url};
   if(typeof navigator.share==='function'&&(!navigator.canShare||navigator.canShare(payload)))await navigator.share(payload);
   else{await navigator.clipboard.writeText(url);feedback.textContent='Enlace copiado.'}
   if(ENABLE_WRITES&&TOKEN()===token&&window.goxionMissionAPI){await window.goxionMissionAPI.completeType('compartir');if(TOKEN()===token)await window.goxionMissionAPI.completeType('referidos')}
  }catch(e){if(e?.name!=='AbortError'&&TOKEN()===token)feedback.textContent='No fue posible completar la acción.'}
 }
 async function runMission(index){
  if(missionBusy||!state.view)return;
  if(m1Stage){
   const sample=m1Current();
   if(!sample||sample.claimed||!Number.isInteger(index)||index<0||index>=sample.tasks.length||sample.done.has(index))return;
   sample.done.add(index);renderBenefits();
   if(!panel.hidden&&panel.dataset.benefit==='mission')requestAnimationFrame(()=>panel.classList.add('gxb-task-checks-active'));
   if(!reduced()&&!document.hidden&&typeof window.lanzarConfeti==='function')window.lanzarConfeti();
   feedback.textContent='Actividad de muestra completada.';
   return;
  }
  const mi=missionInfo(state.view),raw=mi.tasks[index];if(!raw||mi.doneSet.has(index))return;
  const tag=(raw.match(/\[([^\]]+)\]/)||[])[1]||'',kind=clean(tag).trim(),token=TOKEN(),version=Number(state.view.gamificacion?.misiones_version||1);
  missionBusy=true;
  try{
   if(mi.pushOfficial&&kind.startsWith('push_oficial_')){await collapse();if(TOKEN()===token)window.GOXION_PUSH_K3?.openMission(kind);return}
   if(mi.pushPilot&&kind.startsWith('push_piloto_')){await collapse();if(TOKEN()===token)window.GOXION_PUSH_K3?.openMission(kind);return}
   if(!ENABLE_WRITES)return;
   if(kind==='estado'&&mi.welcome){
    if(typeof window.irAlTicket!=='function'||!window.GOXION_M1_ACCOUNT_VIEW?.begin(state.view.cliente,state.view.gamificacion)){feedback.textContent='No fue posible preparar tu estado de cuenta. Inténtalo nuevamente.';return}
    if(TOKEN()===token&&Number(state.view?.gamificacion?.misiones_version||1)===version)window.irAlTicket();
    return;
   }
   if(kind==='pago'){if(typeof window.irAlTicket==='function')window.irAlTicket();return}
   if(kind==='catalogo'||kind==='soporte'){await collapse();if(TOKEN()===token)navigate(kind==='catalogo'?'catalog':'support');return}
   if(kind==='feedback'){window.openFeedbackModal?.(index,state.view.cliente.folio);return}
   if(kind==='referidos'){await collapse();if(TOKEN()!==token)return;await open('referral');if(TOKEN()===token)await window.goxionMissionAPI.completeType('referidos');return}
   if(kind==='compartir'){await shareInvitation();return}
   if(kind.startsWith('link:')){
    let url=tag.slice(5).trim();if(!/^https?:\/\//i.test(url))url='https://'+url;
    try{const parsed=new URL(url);if(!['http:','https:'].includes(parsed.protocol)||!parsed.hostname.includes('.'))throw Error();url=parsed.href}catch{feedback.textContent='Enlace no válido.';return}
    const tab=window.open(url,'_blank');if(!tab){feedback.textContent='Permite abrir el enlace para continuar.';return}try{tab.opener=null}catch{}
   }else if(kind){feedback.textContent='Esta actividad se valida mediante su acción oficial.';return}
   if(TOKEN()===token&&Number(state.view?.gamificacion?.misiones_version||1)===version)await window.goxionMissionAPI.completeIndex(index);
  }catch(e){if(TOKEN()===token)feedback.textContent=e.message||'No fue posible completar la actividad.'}
  finally{missionBusy=false}
 }
 $('gxb-content').addEventListener('click',event=>{
  const info=event.target.closest('[data-gxb-mission-info]');
  if(info){
   const next=info.getAttribute('aria-expanded')!=='true';
   for(const button of $('gxb-content').querySelectorAll('[data-gxb-mission-info]')){
    const open=button===info&&next;button.setAttribute('aria-expanded',String(open));
    const hint=$(button.getAttribute('aria-controls'));if(hint)hint.hidden=!open;
   }
   return;
  }
  const task=event.target.closest('[data-gxb-mission]');if(task)void runMission(Number(task.dataset.gxbMission));
 });
 tiles.forEach(tile=>tile.addEventListener('click',()=>open(tile.dataset.gxb)));
 close.addEventListener('click',collapse);
 panel.addEventListener('keydown',event=>{if(event.key==='Escape'){event.preventDefault();collapse()}});
 rules.addEventListener('click',()=>setInfoOpen(panel.dataset.infoMode==='conditions'?'summary':'conditions'));

 action.addEventListener('click',async()=>{
  if(!current||!state.view)return;
  const d=benefitState(current);
  if(current==='loyalty'){setInfoOpen(panel.dataset.infoMode==='levels'?'summary':'levels');return}
  if(current==='referral'){
   if(d.phase==='claimed'){navigate('space');$('gxm-history').scrollIntoView({behavior:reduced()?'auto':'smooth'});return}
   if(d.phase==='ready'){
    if(!ENABLE_WRITES){feedback.textContent='La solicitud estará disponible después de validar la migración.';return}
    if(!confirm('¿Deseas reclamar el mes gratis disponible?'))return;
    beginFeedBusy(action,'Registrando beneficio…');
    try{const token=TOKEN(),r=await data.post('mi-espacio',{modo:'reclamar_mes_referido'},token);if(TOKEN()!==token)return;await settleFeedBusy(action);if(TOKEN()!==token)return;
     if(r.beneficio_reclamado===true&&state.view?.referidos?.[0]){state.view.referidos[0].beneficio_reclamado=true;state.view.referidos[0].beneficio_reclamado_at=r.reclamado_at;benefitRevision++;renderBenefits();if(!r.ya_reclamado)celebrateBenefit()}
     void refreshClient();feedback.textContent='Beneficio reclamado correctamente.'}
    catch(e){feedback.textContent=e.message||'No se pudo registrar el beneficio.'}
    finally{endFeedBusy(action)}return;
   }
   await shareInvitation();
   return;
  }
  if(current==='mission'){
   if(m1Stage){
    const sample=m1Current();if(!sample)return;
    if(sample.claimed){await collapse();return}
    if(sample.done.size===sample.tasks.length){sample.claimed=true;renderBenefits();if(!reduced()&&!document.hidden&&typeof window.lanzarConfeti==='function')window.lanzarConfeti();feedback.textContent='Simulación terminada. No se generó un cupón.';return}
    const pending=sample.tasks.findIndex((_,i)=>!sample.done.has(i));if(pending>=0)await runMission(pending);return;
   }
   const mi=missionInfo(state.view);
   if(mi.pushPilot){const index=mi.tasks.findIndex((_,i)=>!mi.doneSet.has(i));if(index>=0){await runMission(index);return}const token=TOKEN();await collapse();if(TOKEN()===token)window.GOXION_PUSH_K3?.openSettings();return}
   if(mi.claimed){$('gxm-history').scrollIntoView({behavior:reduced()?'auto':'smooth'});return}
   if(mi.ready){
    if(!ENABLE_WRITES){feedback.textContent='La recompensa se habilitará cuando termine la validación de la V2.';return}
    if(!confirm('¿Deseas aplicar el cupón de '+mi.discount+'%?'))return;
    beginFeedBusy(action,'Registrando cupón…');
    try{const token=TOKEN(),r=await data.post('mi-espacio',{modo:'reclamar_cupon'},token);if(TOKEN()!==token)return;await settleFeedBusy(action);if(TOKEN()!==token)return;
     if(r.cupon_reclamado===true&&state.view?.gamificacion){const g=state.view.gamificacion;g.cupon_reclamado=true;g.cupon_reclamado_ciclo=Number(r.ciclo??g.cupon_ciclo??1);g.cupon_reclamado_at=r.reclamado_at;if(g.push_campaign)g.push_campaign={...g.push_campaign,claimed:true,active:false};benefitRevision++;renderBenefits();if(!r.ya_reclamado)celebrateBenefit()}
     void refreshClient();feedback.textContent='Cupón registrado.'}
    catch(e){feedback.textContent=e.message||'No fue posible aplicar el cupón.'}
    finally{endFeedBusy(action)}return;
   }
   const pending=mi.tasks.findIndex((x,i)=>!mi.doneSet.has(i));
   if(pending<0){feedback.textContent='No hay tareas pendientes.';return}
   await runMission(pending);
  }
 });
}
function logo(name){
 const s=clean(name);
 if(s.includes('netflix'))return './logos/netflix.PNG';
 if(s.includes('disney'))return './logos/disney.PNG';
 if(s.includes('hbo')||s.includes('max'))return './logos/hbo-max.PNG';
 if(s.includes('youtube'))return './logos/youtube.PNG';
 if(s.includes('prime')||s.includes('amazon'))return './logos/prime-video.PNG';
 if(s.includes('vix'))return './logos/vix.PNG';
 if(s.includes('crunchy'))return './logos/crunchyroll.PNG';
 if(s.includes('microsoft')||s.includes('365'))return './logos/microsoft.PNG';
 if(s.includes('google'))return './logos/google-one.PNG';
 return './logo2.PNG';
}
function serviceDetail(s){
 const cancel=clean(s.cancelacion?.estado),notice=s.credencial_pendiente||s.novedades?.length;
 if(cancel.includes('solicit'))return ['Cancelación en revisión','pending'];
 if(cancel.includes('aprobad'))return ['Cancelación aprobada','caution'];
 if(cancel.includes('rechaz'))return ['Cancelación no autorizada','danger'];
 if(s.credencial_pendiente)return ['Nueva contraseña','notice'];
 if(notice)return ['Actualización disponible','notice'];
 if((s.accesos||[]).some(a=>clean(a.estado_invitacion).includes('pendiente')))return ['Invitación pendiente','pending'];
 if(typeof gxServiceHasAlert==='function'&&gxServiceHasAlert(s.nombre))return ['Temporalmente inactivo','caution'];
 return ['Activo','active'];
}
function accessRow(label,value,action,dataValue){
 const dataAttribute=dataValue?(' data-gxs-value="'+esc(dataValue)+'"'):'';
 const buttons=action?'<button type="button" class="gxs-rowbutton" data-gxi-action="'+esc(action)+'">'+(action==='pin'?'Mostrar':'Copiar')+'</button>':'';
 return '<div class="gxs-accessrow"><span class="gxs-copy"><small>'+esc(label)+'</small><strong'+dataAttribute+'>'+esc(value)+'</strong></span>'+buttons+'</div>';
}
function invitationLabel(value){
 const raw=String(value||'').trim(),key=clean(raw).replace(/[\s-]+/g,'_');
 const labels={sin_verificar:'Pendiente de verificación',pendiente:'Pendiente',pendiente_aceptacion:'Pendiente de aceptación',pendiente_verificacion:'Pendiente de verificación',verificado:'Verificada',aceptada:'Aceptada',activo:'Activa',activa:'Activa',rechazada:'Rechazada',expirada:'Caducada'};
 return labels[key]||(raw?raw.replace(/[_-]+/g,' ').replace(/^./,m=>m.toUpperCase()):'Pendiente de verificación');
}
// Estado común de carga indeterminada: no inventa progreso ni bloquea acciones locales.
const feedBusyButtons=new WeakMap();
function beginFeedBusy(button,label='Cargando…'){
 if(!button||feedBusyButtons.has(button))return;
 const saved={disabled:button.disabled,aria:button.getAttribute('aria-label'),width:button.getBoundingClientRect().width,started:performance.now()};
 feedBusyButtons.set(button,saved);
 button.style.setProperty('--gx-busy-width',Math.max(38,saved.width)+'px');
 button.disabled=true;button.setAttribute('aria-busy','true');button.setAttribute('aria-label',label);
 button.classList.add('gx-feed-busy');
 // Commit the initial width before shrinking; Safari must not interpolate max-content.
 void button.offsetWidth;
 button.style.setProperty('--gx-busy-width','38px');
}
function endFeedBusy(button){
 const saved=feedBusyButtons.get(button);if(!saved)return;
 button.classList.remove('gx-feed-busy');button.style.removeProperty('--gx-busy-width');
 button.removeAttribute('aria-busy');if(saved.aria===null)button.removeAttribute('aria-label');else button.setAttribute('aria-label',saved.aria);
 button.disabled=saved.disabled;feedBusyButtons.delete(button);
}
async function settleFeedBusy(button){
 const start=feedBusyButtons.get(button)?.started;
 if(start==null||reduced()||document.hidden)return;
 const remaining=320-(performance.now()-start);
 if(remaining>0)await new Promise(r=>setTimeout(r,remaining));
}
let serviceOperation=null;
const heldSecrets=new Map();
function wipeServiceSecrets(){
 const hadSecret=heldSecrets.size>0;
 for(const panel of document.querySelectorAll('#gxs-list .gxs-credential-result')){panel.querySelector('.gxs-secret')?.replaceChildren();panel.hidden=true}
 for(const input of document.querySelectorAll('#gxs-list .gxs-pin-input'))input.value='';
 for(const row of document.querySelectorAll('#gxs-list [data-gxi-action="pin"]')){const node=row.closest('.gxs-accessrow')?.querySelector('.gxs-copy strong');if(node)node.textContent='••••';row.textContent='Mostrar'}
 heldSecrets.clear();
 if(hadSecret){state.serviceDigest='';for(const panel of document.querySelectorAll('#gxs-list .gxs-credential-panel')){panel.hidden=true;const notice=panel.previousElementSibling;if(notice?.matches('[data-gxi-action="credential-open"]')&&panel.querySelector('.gxs-pin-input')?.disabled)notice.hidden=true}}
}
const serviceById=id=>state.view?.servicios?.find(s=>String(s.id)===String(id));
// Una sola etapa visible por servicio. Los datos de acceso nunca se duplican.
const cancellationPending=s=>['solicitada','aprobada'].includes(clean(s?.cancelacion?.estado));
function morphServiceStage(tile,mutate,animate=true){
 const body=tile.querySelector('.gxs-body');if(!body){mutate();return}
 body._gxStageMotion?.cancel();
 const before=body.getBoundingClientRect().height;
 mutate();
 const after=body.getBoundingClientRect().height;
 if(!animate||reduced()||!body.animate||!tile.classList.contains('is-open')||!before||!after)return;
 const motion=body.animate([{height:before+'px',overflow:'hidden'},{height:after+'px',overflow:'hidden'}],{duration:300,easing:'cubic-bezier(.22,.82,.24,1)'});
 body._gxStageMotion=motion;
 const visible=body.querySelector('.gxs-detail-stage:not([hidden]),.gxs-more:not([hidden]),.gxs-cancel-panel:not([hidden]),.gxs-experience:not([hidden])');
 visible?.animate?.([{opacity:0,transform:'translateY(5px)'},{opacity:1,transform:'translateY(0)'}],{duration:240,easing:'cubic-bezier(.22,.82,.24,1)'});
}
function setServiceStage(tile,stage,animate=true,focus=false){
 if(!tile)return;
 const detail=tile.querySelector('.gxs-detail-stage'),options=tile.querySelector('.gxs-more'),cancel=tile.querySelector('.gxs-cancel-panel'),report=tile.querySelector('.gxs-report'),rating=tile.querySelector('.gxs-rating');
 if(!detail||!options||!cancel)return;
 if(tile.dataset.stage===stage)return;
 if(stage!=='detail'&&animate)wipeServiceSecrets();
 morphServiceStage(tile,()=>{
  tile.dataset.stage=stage;detail.hidden=stage!=='detail';options.hidden=stage!=='options';cancel.hidden=stage!=='cancel';if(report)report.hidden=stage!=='report';if(rating)rating.hidden=stage!=='rating';
  detail.querySelector('[data-gxi-action="options"]')?.setAttribute('aria-expanded',String(stage==='options'));
 },animate);
 if(focus){const target=(stage==='detail'?detail:stage==='options'?options:stage==='report'?report:stage==='rating'?rating:cancel)?.querySelector('[data-gxs-stage-heading],button:not([disabled])');target?.focus({preventScroll:true})}
}
function replaceCancelContent(tile,markup,animate=true){
 const panel=tile.querySelector('.gxs-cancel-panel');
 morphServiceStage(tile,()=>{panel.innerHTML=markup},animate);
}
const cancelBack=(label='Consultar mis accesos')=>'<button type="button" class="gxs-ghost gxs-stage-back" data-gxi-action="service-back">'+label+'</button>';
// PulsoIcon 6.2.0: mismo trazo check de circle-check; reloj con las
// manecillas separadas de Morficons aprobadas en la tarjeta principal.
// Revisión: file-search de PulsoIcon (ISC), sin repetir el reloj.
function cancelStepIcon(kind){
 const paths={check:'<path d="m16 9-5.5 5.5L8 12"/>',review:'<path d="M6 22a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h8a2.4 2.4 0 0 1 1.704.706l3.588 3.588A2.4 2.4 0 0 1 20 8v12a2 2 0 0 1-2 2z"/><path d="M14 2v5a1 1 0 0 0 1 1h5"/><circle cx="11.5" cy="14.5" r="2.5"/><path d="M13.3 16.3 15 18"/>',minus:'<path d="M8 12h8"/>'};
 return '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true" focusable="false"'+(kind==='check'?' data-gx-pulso="check"':'')+'>'+paths[kind]+'</svg>';
}
function cancelSymbol(type){
 const paths={confirm:'<circle cx="12" cy="12" r="9"/><path d="M8 12h8"/>',pending:'<circle cx="12" cy="12" r="9"/><path d="M12 7v5"/><path class="gxs-clock-hand" d="M12 12l3 2"/>',approved:'<rect x="3" y="5" width="18" height="16" rx="3"/><path d="M7 3v4m10-4v4M3 10h18m-13 5 3 3 5-5"/>',rejected:'<circle cx="12" cy="12" r="9"/><path d="M12 8v5m0 3h.01"/>',retained:'<circle cx="12" cy="12" r="9"/><path d="m8 12 3 3 5-6"/>'};
 return '<span class="gxs-stage-symbol" aria-hidden="true"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round">'+paths[type]+'</svg></span>';
}
// Promoción: protagonismo del ahorro, sin superficies anidadas ni cifras simuladas.
function retentionOfferMarkup(offer,s){
 const final=Number(offer.monto_final),saving=Number(offer.monto_descuento);
 const original=offer.monto_final!=null&&offer.monto_descuento!=null&&Number.isFinite(final)&&Number.isFinite(saving)&&saving>0&&final>=0?'<s>'+esc(data.money(final+saving))+'</s>':'';
 return '<section class="gxs-stage-offer"><div class="gxs-offer-hero"><div class="gxs-offer-light" aria-hidden="true"></div><div class="gxs-offer-reveal" aria-hidden="true"><i></i><i></i><b></b></div><h3 class="gxs-offer-title" tabindex="-1" data-gxs-stage-heading>¡Tenemos algo para ti!</h3><div class="gxs-offer-discount"><div class="gxs-offer-number"><svg class="gxs-offer-spark gxs-offer-spark-a" viewBox="0 0 24 24" aria-hidden="true"><path d="M12 0 15 9 24 12 15 15 12 24 9 15 0 12 9 9Z"/></svg><strong>−'+esc(offer.porcentaje)+'<span>%</span></strong><svg class="gxs-offer-spark gxs-offer-spark-b" viewBox="0 0 24 24" aria-hidden="true"><path d="M12 0 15 9 24 12 15 15 12 24 9 15 0 12 9 9Z"/></svg></div><small>en tu próximo pago</small></div><div class="gxs-offer-price"><div>'+original+'<strong>'+esc(data.money(offer.monto_final))+'</strong></div><span class="gxs-offer-saving">Ahorras '+esc(data.money(offer.monto_descuento))+'</span></div></div><p class="gxs-offer-terms">Válido una vez por cuenta, solo en este servicio y durante un periodo.</p><div class="gxs-offer-actions"><button type="button" class="gx-retention-accept gx-action-morph" data-gxi-action="retention-accept"><span class="gx-action-label">Aceptar beneficio</span></button><button type="button" class="gxs-ghost gxs-offer-decline" data-gxi-action="retention-decline">Continuar con la cancelación</button></div><p class="gxs-feedback" role="status" aria-live="polite"></p></section>';
}
// Reveal de una sola ejecución: WAAPI, escalonado y sin ocultar contenido si no está disponible.
// No se reinicia al reinsertar el panel por sincronización. No se modifica el estado de negocio.
function playRetentionReveal(tile){
 const stage=tile.querySelector('.gxs-stage-offer');
 if(!stage||stage.dataset.revealed==='true')return;
 stage.dataset.revealed='true';
 if(reduced()||typeof stage.animate!=='function')return;
 const play=(selector,frames,duration,delay=0,easing='cubic-bezier(.2,.8,.2,1)')=>{
  const node=stage.querySelector(selector);if(!node)return;
  node.animate(frames,{duration,delay,easing,fill:'backwards'});
 };
 play('.gxs-offer-reveal i:first-child',[{transform:'translateX(0) scaleX(.45)',opacity:0},{transform:'translateX(0) scaleX(1)',opacity:.65,offset:.22},{transform:'translateX(-115%) scaleX(.65)',opacity:0}],590);
 play('.gxs-offer-reveal i:nth-child(2)',[{transform:'translateX(0) scaleX(.45)',opacity:0},{transform:'translateX(0) scaleX(1)',opacity:.65,offset:.22},{transform:'translateX(115%) scaleX(.65)',opacity:0}],590);
 play('.gxs-offer-reveal b',[{transform:'scale(.14)',opacity:0},{transform:'scale(.72)',opacity:.65,offset:.36},{transform:'scale(1.25)',opacity:0}],620);
 play('.gxs-offer-discount',[{transform:'translateY(10px) scale(.65)',opacity:0},{transform:'translateY(-2px) scale(1.045)',opacity:1,offset:.76},{transform:'translateY(0) scale(1)',opacity:1}],550,110);
 play('.gxs-offer-title',[{transform:'translateY(5px)',opacity:0},{transform:'translateY(0)',opacity:1}],290);
 play('.gxs-offer-price',[{transform:'translateY(8px)',opacity:0},{transform:'translateY(0)',opacity:1}],330,310);
 play('.gxs-offer-spark-a',[{transform:'translate(12px,8px) scale(.12) rotate(-35deg)',opacity:0},{transform:'translate(0,0) scale(1.25) rotate(0)',opacity:1,offset:.48},{transform:'translate(-5px,-7px) scale(.65)',opacity:0}],720,140);
 play('.gxs-offer-spark-b',[{transform:'translate(-9px,-5px) scale(.1) rotate(35deg)',opacity:0},{transform:'translate(0,0) scale(1.12) rotate(0)',opacity:1,offset:.48},{transform:'translate(5px,7px) scale(.6)',opacity:0}],680,230);
 play('.gxs-offer-saving',[{transform:'scale(.86)',opacity:0},{transform:'scale(1.045)',opacity:1,offset:.72},{transform:'scale(1)',opacity:1}],340,450);
}
function cancellationPanel(s){
 const c=s.cancelacion,st=clean(c?.estado),pending=cancellationPending(s),approved=st==='aprobada',rejected=st==='rechazada';
 const kind=approved?'approved':pending?'pending':rejected?'rejected':'confirm';
 const title=approved?(c?.fecha_efectiva?'Tu próxima baja':'Baja pendiente'):pending?'Solicitud recibida':rejected?'No se autorizó la baja':'¿Cancelar tu servicio?';
 const note=approved?'Tu servicio continúa activo hasta que la baja sea efectiva.':pending?'Tu servicio sigue activo durante la revisión.':rejected?'Tu servicio continúa activo. Puedes enviar una nueva solicitud.':'Los cargos ya generados se mantienen. Revisaremos tu solicitud antes de efectuar la baja.';
 const progress=pending?'<div class="gxs-stage-timeline" aria-label="'+(approved?'Solicitud y revisión completadas; baja pendiente':'Solicitud recibida; revisión en curso')+'"><span class="gxs-step is-done"><i aria-hidden="true">'+cancelStepIcon('check')+'</i><small>Solicitud</small></span><span class="gxs-step '+(approved?'is-done':'is-current')+'"><i aria-hidden="true">'+cancelStepIcon(approved?'check':'review')+'</i><small>Revisión</small></span><span class="gxs-step"><i aria-hidden="true">'+cancelStepIcon('minus')+'</i><small>Baja efectiva</small></span></div>':'';
 const effective=approved&&c?.fecha_efectiva?'<strong class="gxs-stage-date">'+esc(dateLabel(c.fecha_efectiva))+'</strong>':'';
 const extra=(c?.fecha_efectiva&&!approved?'<p>Fecha prevista: '+esc(dateLabel(c.fecha_efectiva))+'</p>':'')+(c?.created_at?'<p>Solicitud: '+esc(dateLabel(c.created_at))+'</p>':'')+(c?.nota_admin?'<p><strong>Nota de GOXION:</strong> '+esc(c.nota_admin)+'</p>':'');
 const details=extra?'<details class="gxs-stage-info"><summary>'+(rejected?'Consultar motivo':'Información de la solicitud')+'</summary><div>'+extra+'</div></details>':'';
 return '<div class="gxs-stage-copy" data-cancel-tone="'+kind+'">'+cancelSymbol(kind)+'<h3 tabindex="-1" data-gxs-stage-heading>'+title+'</h3>'+effective+'<p class="gxi-note">'+note+'</p>'+progress+details+'</div>'+(pending?'':'<div class="gx-cancel-submit-zone"><button type="button" class="gx-service-cancel-submit gx-action-morph" data-gxi-action="cancel-submit"><span class="gx-action-label">'+(rejected?'Enviar nueva solicitud':'Solicitar cancelación')+'</span></button></div>')+cancelBack(pending||rejected?'Consultar mis accesos':'Volver')+'<p class="gxs-feedback" role="status" aria-live="polite"></p>';
}
function credentialPanel(s){
 if(!s.credencial_pendiente?.id)return '';
 return '<section class="gxs-credential-panel" hidden><p class="gxi-note">Consulta única. Ingresa tu PIN de GOXION; no el PIN del perfil.</p><label class="gxi-note">PIN de GOXION<input class="gxs-pin-input" type="password" inputmode="numeric" maxlength="4" autocomplete="off" aria-label="PIN de GOXION"></label><button type="button" class="gxs-pill" data-gxi-action="credential-reveal">Ver contraseña</button><div class="gxs-credential-result" hidden><strong class="gxs-secret"></strong><button type="button" class="gxs-pill" data-gxi-action="credential-copy">Copiar contraseña</button><button type="button" class="gxs-ghost" data-gxi-action="credential-close">Terminar</button></div><p class="gxs-feedback" role="status" aria-live="polite"></p></section>';
}

const experienceReasons={interrumpido:'Servicio interrumpido',frecuente:'Fallas frecuentes',sin_acceso:'Sin acceso a la plataforma',otro:'Otra afectación'};
const starLabels=['Selecciona una calificación','Muy mala','Mala','Regular','Buena','Excelente'];
const experienceBack='<button type="button" class="gxs-ghost gxs-stage-back" data-gxi-action="experience-back">Volver a más opciones</button>';
function localDay(){const parts=new Intl.DateTimeFormat('en-CA',{timeZone:'America/Mexico_City',year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(new Date());return ['year','month','day'].map(k=>parts.find(p=>p.type===k)?.value).join('-')}
function experiencePanels(s){
 const date=localDay();
 const shield='<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 3 4 6v6c0 5 4 8 8 9 4-1 8-4 8-9V6l-8-3Z"/><path d="m8.5 12 2.5 2.5 4.5-5"/></svg>';
 const star='<svg viewBox="0 0 24 24" aria-hidden="true"><path d="m12 2 3.1 6.4 7.1 1-5.1 5 .9 7.1-6-3.3-6 3.3.9-7.1-5.1-5 7.1-1Z"/></svg>';
 return '<section class="gxs-experience gxs-report" hidden><span class="gxs-experience-symbol">'+shield+'</span><h3 tabindex="-1" data-gxs-stage-heading>Tu servicio importa.</h3><p class="gxi-note gxs-report-intro">Cuéntanos qué ocurrió. Revisaremos tu caso conforme a nuestra política de trato justo.</p><div class="gxs-experience-fields"><label>Tipo de afectación<select class="gxs-report-reason"><option value="">Seleccionar</option>'+Object.entries(experienceReasons).map(([k,v])=>'<option value="'+k+'">'+v+'</option>').join('')+'</select></label><label>¿Desde cuándo?<input class="gxs-report-day" type="date" value="'+date+'" max="'+date+'"></label><label>Detalles (opcional)<textarea class="gxs-report-comment" maxlength="500" rows="2" placeholder="Cuéntanos qué ocurrió"></textarea></label><small>No incluyas contraseñas, PIN ni datos de acceso.</small></div><button type="button" class="gxs-pill gxs-experience-submit" data-gxi-action="report-submit">Registrar reporte</button><p class="gxs-feedback" role="status" aria-live="polite"></p><div class="gxs-report-receipt" hidden><a class="gxs-pill gxs-experience-submit gxs-wa-link" target="_blank" rel="noopener noreferrer">Contactar por WhatsApp</a></div>'+experienceBack+'</section>'+
 '<section class="gxs-experience gxs-rating" hidden><h3 tabindex="-1" data-gxs-stage-heading>¿Qué tal tu experiencia?</h3><p class="gxi-note">Califica tu experiencia con '+esc(s.nombre)+'. Tu opinión es privada.</p><div class="gxs-stars" role="group" aria-label="Calificación de una a cinco estrellas">'+[1,2,3,4,5].map(n=>'<button type="button" data-gxi-action="rating-star" data-rating="'+n+'" aria-label="'+n+' '+(n===1?'estrella':'estrellas')+'" aria-pressed="false">'+star+'</button>').join('')+'</div><span class="gxs-rating-label">'+starLabels[0]+'</span><div class="gxs-experience-fields"><label>Comentario (opcional)<textarea class="gxs-rating-comment" maxlength="500" rows="2" placeholder="Cuéntanos más"></textarea></label><small>No incluyas datos de acceso.</small></div><button type="button" class="gxs-pill gxs-experience-submit" data-gxi-action="rating-submit" disabled>Guardar calificación</button><p class="gxs-feedback" role="status" aria-live="polite"></p>'+experienceBack+'</section>';
}
function setStars(panel,n,animate=false){
 panel.dataset.rating=String(n);panel.querySelector('.gxs-rating-label').textContent=starLabels[n]||starLabels[0];
 panel.querySelectorAll('[data-rating]').forEach(b=>{const selected=Number(b.dataset.rating)<=n;b.classList.toggle('is-selected',selected);b.setAttribute('aria-pressed',String(Number(b.dataset.rating)===n));if(animate&&Number(b.dataset.rating)===n&&!reduced())b.animate?.([{transform:'scale(.86)'},{transform:'scale(1.12)'},{transform:'scale(1)'}],{duration:300,easing:'cubic-bezier(.2,.8,.2,1)'})});
 panel.querySelector('[data-gxi-action="rating-submit"]').disabled=!n||panel.dataset.busy==='true';
}
async function loadRating(tile,s){
 const panel=tile.querySelector('.gxs-rating');if(panel.dataset.loaded==='true'||panel.dataset.busy==='true')return;
 const token=TOKEN(),out=panel.querySelector('.gxs-feedback');panel.dataset.busy='true';out.textContent='Consultando tu calificación…';
 panel.querySelectorAll('button:not([data-gxi-action="experience-back"]),textarea').forEach(b=>b.disabled=true);
 try{const res=await data.post('experiencia-servicio',{accion:'consultar',datos:{cliente_servicio_id:s.id}},token);if(TOKEN()!==token||!panel.isConnected)return;
 const prev=res.calificacion;panel.dataset.loaded='true';panel.querySelector('.gxs-rating-comment').value=prev?.comentario||'';setStars(panel,Number(prev?.calificacion)||0);out.textContent=prev?'Puedes actualizar tu calificación.':'';
 }catch(e){if(panel.isConnected&&TOKEN()===token)out.textContent='No pudimos consultar tu opinión. Puedes reintentar al volver.'}
 finally{if(panel.isConnected&&TOKEN()===token){panel.dataset.busy='false';panel.querySelectorAll('[data-rating],textarea').forEach(b=>b.disabled=panel.dataset.loaded!=='true');setStars(panel,Number(panel.dataset.rating)||0)}}
}
async function submitExperience(tile,s,kind,button){
 if(!ENABLE_WRITES||!s?.id||!TOKEN()||serviceOperation)return;
 const isReport=kind==='report-submit',panel=tile.querySelector(isReport?'.gxs-report':'.gxs-rating'),out=panel.querySelector('.gxs-feedback'),token=TOKEN();
 let datos={cliente_servicio_id:s.id};
 if(isReport){
  const motivo=panel.querySelector('.gxs-report-reason').value,day=panel.querySelector('.gxs-report-day').value,descripcion=panel.querySelector('.gxs-report-comment').value.trim();
  if(!experienceReasons[motivo]||!day||day>localDay()){out.textContent='Selecciona el motivo y una fecha válida.';return}
  if(!panel._gxReportId){if(!crypto.randomUUID){out.textContent='Actualiza tu navegador para registrar el reporte.';return}panel._gxReportId=crypto.randomUUID()}
  datos={...datos,id:panel._gxReportId,motivo,afectacion_desde:day,descripcion};
 }else{
  const calificacion=Number(panel.dataset.rating),comentario=panel.querySelector('.gxs-rating-comment').value.trim();
  if(panel.dataset.loaded!=='true'||!Number.isInteger(calificacion)||calificacion<1||calificacion>5)return;
  datos={...datos,calificacion,comentario};
 }
 panel.dataset.busy='true';serviceOperation=String(s.id);beginFeedBusy(button,isReport?'Registrando reporte…':'Guardando calificación…');
 panel.querySelectorAll('button,textarea,select,input').forEach(b=>b.disabled=true);out.textContent='';
 try{
  const res=await data.post('experiencia-servicio',{accion:isReport?'reportar':'calificar',datos},token);
  if(TOKEN()!==token||!panel.isConnected)return;
  await settleFeedBusy(button);if(TOKEN()!==token||!panel.isConnected)return;
  if(isReport){
   const r=res.reporte;if(!r?.id)throw Error('No recibimos la confirmación del reporte.');
   const phone=String(window.GOXION_CORE?.BUSINESS?.WHATSAPP||(typeof NUMERO_GOXION!=='undefined'?NUMERO_GOXION:'')).replace(/\D/g,'');
   panel.querySelector('h3').textContent='Reporte registrado';panel.querySelector('.gxs-report-intro').hidden=true;out.textContent='GOXION recibió tu reporte. Pendiente de revisión.';
   panel.dataset.reported='true';button.hidden=true;panel.querySelector('.gxs-experience-fields').hidden=true;
   const receipt=panel.querySelector('.gxs-report-receipt'),link=receipt.querySelector('a');
   if(/^\d{10,15}$/.test(phone)){
    const message=['Hola GOXION, quiero compartir un reporte de trato justo.','Referencia: '+r.id,'GOXION ID: '+String(res.folio||'No disponible'),'Plataforma: '+r.plataforma,'Afectación: '+experienceReasons[r.motivo],'Desde: '+r.afectacion_desde,r.descripcion?'Detalles: '+r.descripcion:''].filter(Boolean).join('\n');
    link.href='https://wa.me/'+phone+'?text='+encodeURIComponent(message);receipt.hidden=false;
   }else out.textContent='GOXION recibió tu reporte. El contacto por WhatsApp no está disponible.';
  }else{if(!res.calificacion)throw Error('No recibimos confirmación.');out.textContent='Calificación guardada. ¡Gracias!';button.querySelector('.gx-action-label')?.remove();}
 }catch(e){if(panel.isConnected&&TOKEN()===token)out.textContent=e.message||'No pudimos guardar. Intenta nuevamente.'}
 finally{endFeedBusy(button);serviceOperation=null;if(panel.isConnected&&TOKEN()===token){panel.dataset.busy='false';panel.querySelectorAll('button,textarea,select,input').forEach(b=>b.disabled=false);if(!isReport)setStars(panel,Number(panel.dataset.rating)||0)}}
}

function renderServices(){
 const v=state.view,services=v.servicios||[];
 const digest=JSON.stringify(services);if(state.serviceDigest===digest)return;
 if(serviceOperation)return;
 if(heldSecrets.size){if([...heldSecrets.keys()].every(id=>services.some(s=>String(s.id)===id&&s.lecturas?.cliente_accesos!==false&&s.lecturas?.credenciales_entregas!==false)))return;wipeServiceSecrets()}

 state.serviceDigest=digest;const host=$('gxs-list');
 const previous=[...host.querySelectorAll('.gxs-card')].find(el=>el.dataset.service===state.openService);
 const keepStage=previous?.dataset.stage||'detail';
 const priorOffer=previous?._gxOffer,priorRetained=previous?.dataset.retained==='true';
 const priorExperience=keepStage==='report'||keepStage==='rating'?previous?.querySelector('.gxs-'+keepStage):null;
 const priorPanel=(priorOffer||priorRetained)?previous.querySelector('.gxs-cancel-panel'):null;
 const infoOpen=previous?.querySelector('.gxs-stage-info')?.open;
 const activeAction=previous?.contains(document.activeElement)?document.activeElement?.dataset.gxiAction:null;
 const oldPositions=new Map([...host.querySelectorAll('.gxs-card')].map(el=>[el.dataset.service,el.getBoundingClientRect().top]));
 const removed=[...oldPositions.keys()].some(id=>!services.some(s=>String(s.id)===id));
 host.replaceChildren();
 if(state.openService&&!services.some(s=>String(s.id)===state.openService))state.openService=null;
 $('gxs-count').textContent=services.length+' '+(services.length===1?'plataforma':'plataformas');
 if(!services.length){host.innerHTML='<div class="gxm-empty">Todavía no tienes servicios activos.</div>';return}
 services.forEach((s,index)=>{
  // Los accesos de contratos homónimos conservan sus propias acciones.
  const peers=services.filter(x=>x.nombre===s.nombre).slice().sort((a,b)=>
   String(a.created_at||'').localeCompare(String(b.created_at||''))||String(a.id).localeCompare(String(b.id)));
  const serviceLabel=peers.length>1?s.nombre+' · Acceso '+(peers.findIndex(x=>x.id===s.id)+1):s.nombre;
  const status=serviceDetail(s),accesses=s.lecturas?.cliente_accesos===false?[]:Array.isArray(s.accesos)&&s.accesos.length?s.accesos:[s];
  const isInvite=(accesses.length?accesses:[s]).every(a=>clean(a.modo_acceso).includes('invit')||/youtube|microsoft/i.test(a.servicio||s.nombre));
  const id='gxi-service-'+index,article=document.createElement('article');
  article.className='gxs-card gxc-surface';article.dataset.service=String(s.id||index);article.dataset.tone=status[1];article.dataset.index=String(index);article.dataset.stage='detail';
  const access=accesses.map((a,i)=>{
   const invite=clean(a.modo_acceso).includes('invit')||/youtube|microsoft/i.test(a.servicio||s.nombre);
   const email=String(a.correo||(a===s?s.correo_login:'')||''),profile=String(a.perfil_nombre||''),pin=String(a.perfil_pin||'');
   return '<div class="gxs-access-group" data-access-index="'+i+'">'+(accesses.length>1?'<p class="gxs-subtitle">'+esc(a.servicio||s.nombre)+' · '+(invite?'Invitación':'Perfil')+' '+esc(a.ordinal||i+1)+'</p>':'')+(email?accessRow(invite?'Correo personal':'Correo',email,'copy',email):'')+(profile?accessRow('Perfil',profile):'')+(pin?accessRow('PIN de perfil','••••','pin',''):'')+(invite&&a.estado_invitacion?accessRow('Invitación',invitationLabel(a.estado_invitacion)):'')+(!email&&!profile&&!pin&&!a.estado_invitacion?'<p class="gxi-note">Sin datos de acceso disponibles.</p>':'')+'</div>';
  }).join('');
  const notes=(s.novedades||[]).slice().sort((a,b)=>Number(b.prioridad||0)-Number(a.prioridad||0));
  let note=notes.map(n=>'<p class="gxs-notice"><strong>'+esc(n.titulo||'Actualización disponible')+'</strong>'+(n.resumen?' · '+esc(n.resumen):'')+'</p>').join('');
  if(s.credencial_pendiente)note+='<button type="button" class="gxs-pill gxs-credential-notice" data-gxi-action="credential-open">Nueva contraseña · Consultar con PIN</button>'+credentialPanel(s);
  if(s.lecturas?.cliente_accesos===false||s.lecturas?.credenciales_entregas===false||s.lecturas?.novedades_servicio===false)note+='<p class="gxi-note">Algunas novedades o accesos no pudieron sincronizarse.</p>';
  article.innerHTML='<button class="gxs-trigger" type="button" aria-expanded="false" aria-controls="'+id+'" data-gxi-toggle="'+index+'" aria-label="'+esc(serviceLabel+', '+status[0])+', abrir detalles">'+
   '<img class="gxs-logo" alt="" src="'+esc(logo(s.nombre))+'" decoding="async" loading="lazy">'+
   '<span class="gxs-summary"><strong class="gxs-name">'+esc(serviceLabel)+'</strong><span class="gxs-status">'+esc(status[0])+'</span></span>'+
   '<span class="gxs-icon" aria-hidden="true"><svg class="gxs-chevron" viewBox="0 0 24 24"><path d="m5 9 7 7 7-7"/></svg><svg class="gxs-x" viewBox="0 0 24 24"><path d="M6 6 18 18M18 6 6 18"/></svg></span></button>'+
   '<div class="gxs-reveal" id="'+id+'"><div class="gxs-reveal-inner" inert aria-hidden="true"><div class="gxs-body"><section class="gxs-detail-stage">'+note+
   '<div class="gxs-subtitle">'+(isInvite?'Tu invitación':'Tus accesos')+'</div><div class="gxs-accesslist">'+(access||'<p class="gxi-note">Sin datos de acceso disponibles.</p>')+'</div>'+
   '<div class="gxs-actions"><button class="gxs-pill" type="button" data-gxi-action="'+(cancellationPending(s)?'cancel':'options')+'"'+(cancellationPending(s)?'':' aria-expanded="false"')+'>'+(cancellationPending(s)?'Ver seguimiento':'Más opciones')+'</button>'+
   '<button class="gxs-ghost" type="button" data-gxi-action="support">Soporte</button></div>'+
   '<span class="gxs-feedback" role="status" aria-live="polite"></span></section>'+
   '<section class="gxs-more" hidden><button type="button" class="gxs-stage-option" data-gxi-action="report">Reportar un fallo</button><button type="button" class="gxs-stage-option" data-gxi-action="rating">Calificar plataforma</button><button type="button" class="gxs-stage-option" data-gxi-action="cancel">'+(clean(s.cancelacion?.estado)==='rechazada'?'Ver cancelación':'Solicitar cancelación')+'</button>'+cancelBack('Volver a mis accesos')+'</section>'+
   '<section class="gxs-cancel-panel gx-service-view" hidden>'+cancellationPanel(s)+'</section>'+experiencePanels(s)+'</div></div></div>';
  if(state.openService===article.dataset.service){
   article.classList.add('is-open');article.querySelector('.gxs-trigger').setAttribute('aria-expanded','true');const panel=article.querySelector('.gxs-reveal-inner');panel.inert=false;panel.setAttribute('aria-hidden','false');
   if(keepStage==='cancel'&&priorPanel&&!cancellationPending(s)){
    if(priorOffer)article._gxOffer=priorOffer;
    if(priorRetained)article.dataset.retained='true';
    article.querySelector('.gxs-cancel-panel').replaceWith(priorPanel);
   }
   if(priorExperience){article.querySelector('.gxs-'+keepStage)?.replaceWith(priorExperience)}
   setServiceStage(article,keepStage==='options'&&cancellationPending(s)?'cancel':keepStage,false);
   if(infoOpen){const info=article.querySelector('.gxs-stage-info');if(info)info.open=true}
  }
  host.append(article);
  if(removed&&!reduced()&&article.animate&&oldPositions.has(article.dataset.service)){
   const dy=oldPositions.get(article.dataset.service)-article.getBoundingClientRect().top;
   if(Math.abs(dy)>1)article.animate([{transform:'translateY('+dy+'px)'},{transform:'translateY(0)'}],{duration:320,easing:'cubic-bezier(.22,.82,.24,1)'});
  }
  if(state.openService===article.dataset.service&&activeAction){const target=[...article.querySelectorAll('[data-gxi-action]')].find(el=>el.dataset.gxiAction===activeAction&&!el.closest('[hidden]')&&!el.disabled);target?.focus({preventScroll:true})}
 });
}
async function cancellationAction(tile,kind,button,s){
 if(!ENABLE_WRITES||!s?.id||!TOKEN()||serviceOperation)return;
 const token=TOKEN(),id=String(s.id),panel=tile.querySelector('.gxs-cancel-panel');
 const valid=()=>TOKEN()===token&&serviceById(id)&&tile.isConnected;
 const status=()=>panel.querySelector('.gxs-feedback');
 const morph=(b,phase,label)=>{if(typeof gxCancellationActionState==='function')gxCancellationActionState(b,phase,label);else{b.disabled=phase==='loading'||phase==='success';b.classList.remove('gx-action-loading','gx-action-success','gx-action-error');b.classList.add('gx-action-'+phase);b.querySelector('.gx-action-label').textContent=phase==='error'?'Reintentar':'';}};
 const wait=ms=>new Promise(r=>setTimeout(r,reduced()||document.hidden?0:Math.max(0,ms)));
 const settleLoading=settleFeedBusy;
 const success=async (b,label)=>{
  await settleLoading(b);if(!valid())return false;
  endFeedBusy(b);morph(b,'success');
  b.setAttribute('aria-label',label);
  const mark=document.createElement('span');mark.className='gxs-confirm-mark';mark.setAttribute('aria-hidden','true');mark.innerHTML=cancelStepIcon('check');b.append(mark);
  // Draw after the next paint; independent of the network and server result.
  if(!reduced()&&!document.hidden){requestAnimationFrame(()=>{if(b.isConnected&&valid())window.GOXION_PULSO_CANCEL?.play(mark.querySelector('svg'))})}
  return true;
 };
 const api=(accion,datos)=>data.post('cancelaciones-cliente',{accion,datos},token);
 serviceOperation=id;
 try{
  if(kind==='cancel-submit'){
   if(s.lecturas?.cancelaciones===false)throw Error('No se pudo comprobar el estado de la solicitud. Reintenta al sincronizar.');
   if(['solicitada','aprobada'].includes(clean(s.cancelacion?.estado)))return;
   beginFeedBusy(button,'Consultando beneficios…');status().textContent='';
   const evaluation=await api('evaluar_retencion',{cliente_servicio_id:s.id});
   if(!valid())return;
   if(evaluation.elegible===true&&evaluation.oferta?.id){
    await settleLoading(button);if(!valid())return;
    const offer=evaluation.oferta;tile._gxOffer=offer;
    replaceCancelContent(tile,retentionOfferMarkup(offer,s));playRetentionReveal(tile);
    panel.querySelector('[data-gxs-stage-heading]')?.focus({preventScroll:true});
    return;
   }
  }else{
   const offer=tile._gxOffer;if(!offer?.id)throw Error('La oferta ya no está disponible.');
   beginFeedBusy(button,kind==='retention-accept'?'Registrando beneficio…':'Registrando solicitud…');
   panel.querySelectorAll('button').forEach(b=>b.disabled=true);
   if(kind==='retention-accept'){
    const result=await api('aceptar_retencion',{oferta_id:offer.id});
    if(!valid())return;
    if(!await success(button,'Beneficio confirmado'))return;status().textContent='Beneficio confirmado. La cancelación no fue enviada.';delete tile._gxOffer;benefitRevision++;
    await wait(820);
    if(valid()){tile.dataset.retained='true';replaceCancelContent(tile,'<div class="gxs-stage-copy" data-cancel-tone="retained">'+cancelSymbol('retained')+'<h3 tabindex="-1" data-gxs-stage-heading>Beneficio confirmado</h3><strong class="gxs-stage-date">Ahorras '+esc(data.money(offer.monto_descuento))+'</strong><p class="gxi-note">Tu servicio sigue activo. No se envió una cancelación.</p></div>'+cancelBack('Listo')+'<p class="gxs-feedback" role="status" aria-live="polite"></p>');panel.querySelector('[data-gxs-stage-heading]')?.focus({preventScroll:true})}
    return;
   }
   await api('rechazar_retencion',{oferta_id:offer.id});if(!valid())return;endFeedBusy(button);delete tile._gxOffer;
   replaceCancelContent(tile,cancellationPanel(s));button=panel.querySelector('[data-gxi-action="cancel-submit"]');
   if(!button)throw Error('La solicitud ya está abierta.');
  }
  beginFeedBusy(button,'Registrando solicitud…');
  status().textContent='';
  const receipt=await api('crear',{cliente_servicio_id:s.id,motivo:'Solicitud desde Mi Espacio'});
  if(!valid())return;
  const confirmed=receipt.solicitud;
  if(!confirmed?.id||!['solicitada','aprobada'].includes(clean(confirmed.estado)))throw Error('No se recibió confirmación de la solicitud. Consulta su estado.');
  const current=serviceById(id);current.cancelacion={...confirmed,cliente_servicio_id:id};
  state.view.cancelaciones=[...(state.view.cancelaciones||[]).filter(c=>c.id!==confirmed.id),current.cancelacion];
  benefitRevision++;if(!await success(button,'Solicitud registrada'))return;status().textContent='Solicitud registrada. Tu servicio sigue activo durante la revisión.';
  renderHero();drawHistory();
  await wait(820);
  if(valid()){replaceCancelContent(tile,cancellationPanel(current));tile.dataset.tone=serviceDetail(current)[1];tile.querySelector('.gxs-status').textContent=serviceDetail(current)[0];const mainAction=tile.querySelector('.gxs-actions [data-gxi-action="options"]');if(mainAction){mainAction.dataset.gxiAction='cancel';mainAction.textContent='Ver seguimiento';mainAction.removeAttribute('aria-expanded')}panel.querySelector('[data-gxs-stage-heading]')?.focus({preventScroll:true})}
 }catch(e){if(valid()){endFeedBusy(button);panel.querySelectorAll('button').forEach(b=>b.disabled=false);if(button?.isConnected&&button.classList.contains('gx-action-morph')){button.removeAttribute('aria-busy');morph(button,'error','Reintentar');}const out=status();if(out)out.textContent=e.message||'No pudimos completar la operación.'}}
 finally{endFeedBusy(button);serviceOperation=null;void refreshClient()}
}
function queueServiceNoticeRead(tile,service){
 if(!ENABLE_WRITES||!service?.id||!(service.novedades||[]).some(x=>clean(x.tipo)!=='password'))return;
 const token=TOKEN(),id=String(service.id);
 setTimeout(async()=>{if(TOKEN()!==token||state.tab!=='space'||state.openService!==id||!tile.isConnected||!tile.classList.contains('is-open'))return;
  try{await data.post('novedades-cliente',{accion:'marcar_servicio',datos:{cliente_servicio_id:id}},token);if(TOKEN()===token)void refreshClient()}catch(_){}
 },850);
}
$('gxs-list').addEventListener('click',async event=>{
 const tile=event.target.closest('.gxs-card');if(!tile)return;
 const toggle=event.target.closest('[data-gxi-toggle]');
 if(toggle){
  if(serviceOperation)return;
  wipeServiceSecrets();
  const isOpen=tile.classList.contains('is-open');state.openService=isOpen?null:tile.dataset.service;
  $('gxs-list').querySelectorAll('.gxs-card').forEach(el=>{
   const active=el===tile&&!isOpen;
   el.classList.toggle('is-open',active);
   el.querySelector('.gxs-trigger').setAttribute('aria-expanded',String(active));
   const body=el.querySelector('.gxs-reveal-inner');
   body.inert=!active;body.setAttribute('aria-hidden',String(!active));
   if(active){const service=serviceById(el.dataset.service);if(cancellationPending(service))setServiceStage(el,'cancel',false);queueServiceNoticeRead(el,service)}
   if(!active){if(el.dataset.retained==='true'){delete el.dataset.retained;const service=serviceById(el.dataset.service);if(service)replaceCancelContent(el,cancellationPanel(service),false)}setServiceStage(el,'detail',false)}
  });
  return;
 }
 const action=event.target.closest('[data-gxi-action]');if(!action)return;
 const kind=action.dataset.gxiAction;
 const feedback=tile.querySelector('.gxs-detail-stage > .gxs-feedback'),row=action.closest('.gxs-accessrow');
 if(kind==='copy'&&row){const v=row.querySelector('[data-gxs-value]')?.dataset.gxsValue||'';
  navigator.clipboard?.writeText(v).then(()=>feedback.textContent='Correo copiado.',()=>feedback.textContent='No se pudo copiar.');return}
 if(kind==='pin'&&row){
   const currentService=serviceById(tile.dataset.service);
   if(snapshotError||navigator.onLine===false||sessionToken!==TOKEN()||currentService?.lecturas?.cliente_accesos===false){feedback.textContent='El acceso está pendiente de sincronización.';return}
   const ai=Number(row.closest('[data-access-index]')?.dataset.accessIndex||0);
   const currentAccess=currentService?.accesos?.length?currentService.accesos[ai]:currentService;
   const secret=String(currentAccess?.perfil_pin||'');
   if(!secret){feedback.textContent='El PIN no está disponible para este acceso.';return}
   const node=row.querySelector('.gxs-copy strong');
   const isHidden=node.textContent==='••••';node.textContent=isHidden?secret:'••••';
   action.textContent=isHidden?'Ocultar':'Mostrar';return
  }
 if(kind==='options'){if(!serviceOperation)setServiceStage(tile,'options',true,true);return}
 if(kind==='service-back'){if(serviceOperation)return;if(tile.dataset.retained==='true'){delete tile.dataset.retained;const s=serviceById(tile.dataset.service);if(s)replaceCancelContent(tile,cancellationPanel(s),false)}setServiceStage(tile,'detail',true,true);void refreshClient();return}
 const service=serviceById(tile.dataset.service);
 if(kind==='support'){wipeServiceSecrets();navigate('support');setTimeout(()=>{if(!service||typeof gxSupportButtonForService!=='function')return;const b=gxSupportButtonForService(service.nombre);if(b&&typeof selectPlatform==='function')selectPlatform(service.nombre,b,null)},420);return}
 if(kind==='experience-back'){if(!serviceOperation)setServiceStage(tile,'options',true,true);return}
 if(kind==='report'||kind==='rating'){if(!serviceOperation&&service?.id){setServiceStage(tile,kind,true,true);if(kind==='rating')void loadRating(tile,service)}return}
 if(kind==='rating-star'){const panel=tile.querySelector('.gxs-rating');if(panel.dataset.busy!=='true'){setStars(panel,Number(action.dataset.rating),true);panel.querySelector('.gxs-feedback').textContent=''}return}
 if(kind==='report-submit'||kind==='rating-submit'){await submitExperience(tile,service,kind,action);return}
 if(kind==='cancel'){if(!serviceOperation)setServiceStage(tile,'cancel',true,true);return}
 if(['cancel-submit','retention-accept','retention-decline'].includes(kind)){await cancellationAction(tile,kind,action,service);return}
 const credential=tile.querySelector('.gxs-credential-panel');
 if(kind==='credential-open'&&credential){if(serviceOperation)return;credential.hidden=!credential.hidden;if(credential.hidden){wipeServiceSecrets();void refreshClient()}return}
 if(kind==='credential-close'&&credential){wipeServiceSecrets();credential.hidden=true;state.serviceDigest='';void refreshClient();return}
 if(kind==='credential-copy'&&credential){const secret=credential.querySelector('.gxs-secret')?.textContent;try{if(secret&&heldSecrets.has(tile.dataset.service)){await navigator.clipboard.writeText(secret);credential.querySelector('.gxs-feedback').textContent='✓ Copiada.'}}catch{credential.querySelector('.gxs-feedback').textContent='Mantén presionada la contraseña para copiarla.'}return}
 if(kind==='credential-reveal'&&credential&&service?.credencial_pendiente?.id){
  if(!ENABLE_WRITES||serviceOperation)return;
  const input=credential.querySelector('.gxs-pin-input'),pin=input.value.trim(),out=credential.querySelector('.gxs-feedback');
  if(!/^\d{4}$/.test(pin)){out.textContent='Ingresa tu PIN de GOXION de 4 dígitos.';return}
  const token=TOKEN(),id=tile.dataset.service;serviceOperation=id;beginFeedBusy(action,'Validando PIN…');out.textContent='Validando…';input.value='';
  try{const reply=await data.post('credenciales-cliente',{accion:'revelar',datos:{entrega_id:service.credencial_pendiente.id,pin}},token);
   if(!reply.password)throw Error('No se recibió una contraseña autorizada.');
   if(TOKEN()!==token||!tile.isConnected)return;
   await settleFeedBusy(action);if(TOKEN()!==token||!tile.isConnected)return;
   const current=serviceById(id);if(current)current.credencial_pendiente=null;benefitRevision++;
   if(document.hidden||state.tab!=='space'||!tile.classList.contains('is-open')||credential.hidden){credential.hidden=true;credential.previousElementSibling.hidden=true;state.serviceDigest='';return}
   heldSecrets.set(id,true);credential.querySelector('.gxs-secret').textContent=String(reply.password);credential.querySelector('.gxs-credential-result').hidden=false;input.disabled=true;action.hidden=true;
   out.textContent='Consulta única. Al salir de esta tarjeta se ocultará definitivamente.';
  }catch(e){out.textContent=e.message||'No fue posible consultar la contraseña.';action.disabled=false}
  finally{endFeedBusy(action);serviceOperation=null;if(!heldSecrets.size)void refreshClient()}
 }
});
function dateLabel(raw){
 const s=String(raw||'').slice(0,10),ms=Date.parse(s+'T12:00:00Z');
 return Number.isFinite(ms)?new Date(ms).toLocaleDateString('es-MX',{day:'numeric',month:'short',year:'numeric',timeZone:'UTC'}):'Fecha no disponible';
}
function historyRows(){
 const view=state.view,items=[];
 for(const p of view.pagos||[]){
  if(!p.id)continue;
  const st=clean(p.estado),pending=st.includes('pend')||st.includes('revisi'),rejected=st.includes('rechaz'),approved=['pagado','acreditado','aprobado'].includes(st);
  const effect=clean(p.lealtad_efecto),loyalty=approved?(effect==='sumo'?'Sumó lealtad':effect==='reinicio'?'Racha reiniciada':effect==='sin_cambio'?'Sin cambio de lealtad':p.puntual===true?'Pago en tiempo':p.puntual===false?'No sumó lealtad':''):'';
  items.push({id:'p-'+p.id,date:p.fecha||p.created_at||'',title:rejected?'Comprobante rechazado':pending?'Pago en revisión':approved?'Pago acreditado':'Pago registrado',subject:p.periodo||'',amount:data.money(p.monto),detail:[String(p.estado||'Registrado'),loyalty].filter(Boolean).join(' · '),kind:'payment',movementStatus:rejected?'rejected':pending?'pending':approved?'approved':'registered'});
 }
 // Los comprobantes B2 son registros separados del pago global anterior.
 const links=view.historial?.vinculos_b2||[],linked=new Set(links.map(x=>String(x.operation_id)));
 for(const p of view.historial?.comprobantes_b2||[]){
  if(!p.id||!p.creado_en)continue;
  const st=clean(p.estado),approved=st==='aprobado',rejected=st==='rechazado',pending=['pendiente','revision','en_revision','reportado'].includes(st);
  const allocations=links.filter(x=>String(x.reporte_id)===String(p.id));
  const cents=approved?allocations.reduce((sum,x)=>sum+Math.max(0,Number(x.monto_centavos)||0),0):Number(p.monto_reportado_centavos);
  const confirmed=approved&&allocations.length>0&&cents>0;
  items.push({id:'b2-proof-'+p.id,date:approved?(p.aprobado_en||p.creado_en):p.creado_en,title:confirmed?'Abono acreditado':approved?'Comprobante aprobado':rejected?'Comprobante rechazado':pending?'Pago en revisión':'Comprobante registrado',subject:p.periodo||'',amount:(!approved||confirmed)&&Number.isFinite(cents)&&cents>0?data.money(cents/100):'',detail:confirmed?'Abono aplicado a '+new Set(allocations.map(x=>x.cargo_id)).size+' cargo(s) de tu calendario.':approved?'Aprobación registrada; importe aplicado pendiente de consultar.':rejected?'El comprobante no fue acreditado.':pending?'Pendiente de validación.':'Estado registrado: '+String(p.estado||'Pendiente'),kind:'payment',movementStatus:approved?'approved':rejected?'rejected':pending?'pending':'registered'});
 }
 for(const a of view.historial?.abonos_b2||[]){
  if(!a.operation_id||linked.has(String(a.operation_id))||!a.fecha_aprobacion||!Number.isFinite(Number(a.monto_centavos))||Number(a.monto_centavos)<=0)continue;
  items.push({id:'b2-credit-'+a.operation_id,date:a.fecha_aprobacion,title:'Abono acreditado',subject:'Calendario de pagos',amount:data.money(Number(a.monto_centavos)/100),detail:'Abono confirmado y aplicado al cargo correspondiente.',kind:'payment',movementStatus:'approved'});
 }
 for(const c of view.cancelaciones||[]){
  const st=clean(c.estado);if(!['solicitada','efectiva','efectuada','completada','aprobada','rechazada'].includes(st)||!c.id)continue;
  items.push({id:'c-'+c.id,date:['efectiva','efectuada','completada'].includes(st)?(c.efectiva_at||c.fecha_efectiva||c.resuelta_at||''):st==='solicitada'?(c.solicitada_at||c.created_at||''):(c.resuelta_at||c.updated_at||''),title:st==='solicitada'?'Cancelación solicitada':st==='aprobada'?'Cancelación aprobada':st==='rechazada'?'Cancelación no autorizada':'Baja de servicio registrada',subject:String(c.servicio_nombre||c.nombre||'Servicio'),amount:'',detail:['efectiva','efectuada','completada'].includes(st)?'La baja del servicio se hizo efectiva.':st==='aprobada'&&c.fecha_efectiva?'Baja programada para '+dateLabel(c.fecha_efectiva)+'.':'Estado confirmado: '+String(c.estado),kind:'cancellation'});
 }
 // Registro de alta, no una afirmación de activación o renovación.
 for(const service of view.historial?.altas||[]){
  const date=service.created_at;
  if(!service.id||!/^\d{4}-\d{2}-\d{2}/.test(String(date||'')))continue;
  items.push({id:'a-'+service.id,date,title:'Servicio registrado',subject:String(service.nombre||'Servicio'),amount:'',detail:'Registro de incorporación del servicio a tu cuenta.',kind:'acquisition'});
 }
 // Beneficios reservados: el origen y su referencia distinguen ciclos y reclamos.
 const benefits=view.historial?.beneficios||[];
 for(const b of benefits){
  if(!b.id||!b.created_at||!['misiones','referidos'].includes(b.origen))continue;
  const mission=b.origen==='misiones',cycle=String(b.origen_ref||'').match(/:ciclo:(\d+)$/)?.[1];
  const ref=String(b.origen_ref||'').split(':reclamo:')[0];
  const id=mission&&cycle?'coupon-'+cycle:!mission&&ref?'ref-'+ref+'-'+b.id:'benefit-'+b.id;
  items.push({id,date:b.created_at,title:mission?'Cupón reclamado':'Recompensa reclamada',subject:mission?'Misiones':'Referidos',amount:'',detail:'Beneficio registrado para su aplicación conforme al cobro oficial.',kind:'benefit'});
 }
 const g=view.gamificacion;
 const cycle=String(g?.cupon_reclamado_ciclo||g?.cupon_ciclo||1);
 if(g?.cupon_reclamado_at&&Number(g.cupon_reclamado_ciclo||0)>0&&!benefits.some(b=>b.origen==='misiones'&&String(b.origen_ref||'').endsWith(':ciclo:'+cycle)))items.push({id:'coupon-'+cycle,date:g.cupon_reclamado_at,title:'Cupón reclamado',subject:'Misiones',amount:'',detail:'Recompensa registrada; su aplicación depende del cobro oficial.',kind:'benefit'});
 for(const r of view.referidos||[])if(r.id&&r.beneficio_reclamado===true&&r.beneficio_reclamado_at&&!benefits.some(b=>b.origen==='referidos'&&String(b.origen_ref||'').startsWith(String(r.id)+':reclamo:')))items.push({id:'ref-'+r.id,date:r.beneficio_reclamado_at,title:'Recompensa reclamada',subject:'Referidos',amount:'',detail:'Mes gratis reclamado. Su aplicación depende del cobro oficial.',kind:'benefit'});
 for(const a of view.historial?.aplicaciones||[]){
  if(!a.id||!a.created_at||a.estado!=='consumido'||a.monto_aplicado==null||!Number.isFinite(Number(a.monto_aplicado))||Number(a.monto_aplicado)<=0)continue;
  const b=benefits.find(x=>x.id===a.beneficio_id);
  items.push({id:'applied-'+a.id,date:a.created_at,title:'Beneficio aplicado',subject:b?.origen==='misiones'?'Misiones':b?.origen==='referidos'?'Referidos':'Descuento',amount:data.money(a.monto_aplicado),detail:'Descuento aplicado al periodo '+String(a.periodo||'registrado')+'.',kind:'benefit'});
 }
 // Renovaciones: no se deducen de pagos ni de ciclos financieros.
 return [...new Map(items.filter(x=>x.id).map(x=>[x.id,x])).values()].sort((a,b)=>String(b.date).localeCompare(String(a.date)));
}
function drawHistory(){
 const list=$('gxm-list');
 const records=historyRows().filter(x=>state.activeFilter==='all'||(state.activeFilter==='payment'?x.kind==='payment':x.kind!=='payment'));
 const shown=state.showAllHistory?records:records.slice(0,3);
 const signature=JSON.stringify([shown,records.length,state.activeFilter,state.showAllHistory,state.view.lecturas?.historial,state.view.lecturas?.cancelaciones,state.view.historial?.limitado]);
 if(historyDigest===signature)return;historyDigest=signature;
 const focused=list.contains(document.activeElement)?document.activeElement.closest('.gxm-entry')?.dataset.movement:null;
 list.replaceChildren();
 if(!shown.length){list.innerHTML='<div class="gxm-empty">No hay movimientos registrados para este filtro.</div>'}
 const glyph={
  payment:'<path d="M5 12.5 10 17l9-10"/>',
  acquisition:'<path d="M12 5v14M5 12h14"/>',
  renewal:'<path d="M20 11a8 8 0 1 0-2.3 5.7M20 5v6h-6"/>',
  cancellation:'<path d="M5 12h14"/>',benefit:'<path d="M12 3l2.7 5.5 6.1.9-4.4 4.3 1 6.1-5.4-2.9-5.4 2.9 1-6.1-4.4-4.3 6.1-.9z"/>'
 };
 shown.forEach((item,i)=>{
  const row=document.createElement('div');row.className='gxm-entry';row.dataset.kind=item.kind;row.dataset.movement=item.id;if(item.movementStatus)row.dataset.movementStatus=item.movementStatus;
  const expanded=state.openHistory===item.id;row.classList.toggle('is-open',expanded);
  const b=document.createElement('button');b.type='button';b.className='gxm-entry-button';
  b.setAttribute('aria-expanded',String(expanded));b.setAttribute('aria-controls','gxm-detail-'+i);
  b.innerHTML='<span class="gxm-icon" aria-hidden="true"><svg viewBox="0 0 24 24">'+(item.kind==='payment'&&item.movementStatus!=='approved'?(item.movementStatus==='pending'?'<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>':item.movementStatus==='rejected'?'<path d="M6 6l12 12M18 6 6 18"/>':'<path d="M6 3h12v18l-3-2-3 2-3-2-3 2zM9 8h6M9 12h6"/>'):(glyph[item.kind]||glyph.acquisition))+'</svg></span>'+
   '<span class="gxm-entry-copy"><strong>'+esc(item.title)+'</strong><small>'+esc(dateLabel(item.date)+(item.subject?' · '+item.subject:''))+'</small></span>'+
   '<span class="gxm-entry-value">'+esc(item.amount)+'</span>'+
   '<span class="gxm-arrow gxs-icon" aria-hidden="true"><svg class="gxs-chevron" viewBox="0 0 24 24"><path d="m5 9 7 7 7-7"/></svg><svg class="gxs-x" viewBox="0 0 24 24"><path d="M6 6 18 18M18 6 6 18"/></svg></span>';
  const detail=document.createElement('p');detail.id='gxm-detail-'+i;detail.className='gxm-detail';detail.textContent=item.detail;detail.hidden=!expanded;
  b.addEventListener('click',()=>{
   const opening=detail.hidden;state.openHistory=opening?item.id:null;
   list.querySelectorAll('.gxm-entry').forEach(other=>{
    const opened=opening&&other===row;
    other.classList.toggle('is-open',opened);
    other.querySelector('.gxm-entry-button')?.setAttribute('aria-expanded',String(opened));
    const d=other.querySelector('.gxm-detail');if(d)d.hidden=!opened;
   });
  });
  row.append(b,detail);list.append(row);
 });
 const foot=document.querySelector('#gxm-history .gxm-footnote');if(foot)foot.textContent=state.view.lecturas?.historial===false||state.view.lecturas?.cancelaciones===false?'Algunos movimientos están pendientes de sincronización.':state.view.historial?.limitado?'Mostramos los movimientos más recientes.':'Movimientos registrados en GOXION.';
 if(focused){[...list.querySelectorAll('.gxm-entry')].find(e=>e.dataset.movement===focused)?.querySelector('button')?.focus({preventScroll:true})}
 const more=$('gxm-more');more.hidden=records.length<=3;more.textContent=state.showAllHistory?'Mostrar menos':'Ver '+Math.max(0,records.length-3)+' '+(records.length===4?'movimiento':'movimientos')+' más';
}
$('gxm-more').addEventListener('click',()=>{state.showAllHistory=!state.showAllHistory;drawHistory()});
$('gxm-filter-toggle').addEventListener('click',()=>{$('gxm-filters').hidden=!$('gxm-filters').hidden;$('gxm-filter-toggle').setAttribute('aria-expanded',String(!$('gxm-filters').hidden))});
$('gxm-filters').addEventListener('click',event=>{
 const b=event.target.closest('[data-gxm-filter]');if(!b)return;
 state.activeFilter=b.dataset.gxmFilter;state.showAllHistory=false;state.openHistory=null;
 $('gxm-filter-toggle').dataset.selected=String(state.activeFilter!=='all');
 $('gxm-filter-label').textContent=state.activeFilter==='all'?'Filtrar':state.activeFilter==='payment'?'Pagos':'Servicios';
 $('gxm-filters').querySelectorAll('button').forEach(x=>x.setAttribute('aria-pressed',String(x===b)));
 $('gxm-filters').hidden=true;$('gxm-filter-toggle').setAttribute('aria-expanded','false');drawHistory();
});
async function loadPrices(){
 if(!state.view)return;
 try{state.prices=await data.getPriceReferences();renderSavings()}
 catch(_){$('gxv-savings').hidden=true}
}
/* Ahorro · misma animación y distribución adaptativa del laboratorio aprobado. */
const savingsFormatter=new Intl.NumberFormat('es-MX',{style:'currency',currency:'MXN',minimumFractionDigits:2,maximumFractionDigits:2});
const savingsMoney=value=>savingsFormatter.format(value).replace(/\.00$/, '');
let savingCurrent=0,savingTarget=0,savingFrame=0,savingSeen=false,savingObserver=null,savingSignature='';
function stopSavingsMotion(){if(savingFrame){cancelAnimationFrame(savingFrame);savingFrame=0}}
const savingsWholeFormatter=new Intl.NumberFormat('es-MX',{style:'currency',currency:'MXN',minimumFractionDigits:0,maximumFractionDigits:0});
function showSavingAmount(value,animated=false){
 const node=$('gxv-amount'),amount=animated?savingsWholeFormatter.format(Math.floor(Math.max(0,value)+1e-8)):savingsMoney(value);
 node.textContent=amount;node.dataset.long=String(amount.length>7);
}
function animateSavings(next,initial=false){
 stopSavingsMotion();
 const start=initial?0:savingCurrent,change=next-start;
 if(reduced()||document.hidden||Math.abs(change)<.01){savingCurrent=next;showSavingAmount(next);return}
 const startTime=performance.now(),duration=initial?1050:760;
 function frame(now){
  const p=Math.min(1,Math.max(0,(now-startTime)/duration));
  const ease=p<.5?4*p*p*p:1-Math.pow(-2*p+2,3)/2;
  savingCurrent=Math.round((start+change*ease)*100)/100;
  if(p<1)showSavingAmount(savingCurrent,true);
  if(p<1)savingFrame=requestAnimationFrame(frame);else{savingFrame=0;savingCurrent=next;showSavingAmount(next)}
 }
 savingCurrent=start;showSavingAmount(start,true);
 savingFrame=requestAnimationFrame(frame);
}
function observeSavings(){
 const card=$('gxv-savings');
 if(savingObserver)return;
 if(!('IntersectionObserver' in window)){card.classList.add('is-visible');animateSavings(savingTarget,!savingSeen);savingSeen=true;return}
 savingObserver=new IntersectionObserver(entries=>{
  const visible=entries.some(entry=>entry.isIntersecting);
  card.classList.toggle('is-visible',visible);
  if(visible){if(!savingSeen||Math.abs(savingTarget-savingCurrent)>.01){animateSavings(savingTarget,!savingSeen);savingSeen=true}}
  else {stopSavingsMotion();savingCurrent=savingTarget;showSavingAmount(savingTarget)}
 },{threshold:.15});
 savingObserver.observe(card);
}
function renderSavings(){
 const sum=data.savings(state.view,state.prices);state.savings=sum;
 const previousTarget=savingTarget;
 const card=$('gxv-savings');let details=$('gxi-saving-note');
 if(!sum||sum.difference<=0){card.hidden=true;if(details)details.hidden=true;stopSavingsMotion();savingSeen=false;return}
 card.hidden=false;
 savingTarget=sum.difference;
 // Las plataformas visuales NO dependen de si conocemos su precio público.
 // Una plataforma por marca, conservando orden original de servicios reales.
 const platforms=[];const seen=new Set();
 for(const service of state.view.servicios||[]){
  const name=String(service.nombre||service.servicio_nombre||'').trim();if(!name)continue;
  const src=logo(name);const key=src==='./logo2.PNG'?clean(name):src;
  if(seen.has(key))continue;seen.add(key);platforms.push({name,src});
 }
 const signatures=platforms.map(p=>p.name+':'+p.src).join('|');
 if(signatures!==savingSignature){
  savingSignature=signatures;
  const logos=$('gxv-logos');logos.replaceChildren();logos.dataset.count=String(Math.min(4,platforms.length));
  platforms.slice(0,4).forEach(e=>{
   const slot=document.createElement('span');slot.className='gxv-slot';
   const img=document.createElement('img');img.src=e.src;img.alt=e.name;img.loading='lazy';img.decoding='async';
   slot.append(img);logos.append(slot);
  });
  if(platforms.length>4){const more=document.createElement('span');more.className='gxv-more';more.textContent='+'+(platforms.length-4);more.setAttribute('aria-label','y '+(platforms.length-4)+' plataformas más');logos.append(more)}
 }
 if(!details){
  details=document.createElement('details');details.id='gxi-saving-note';details.className='gxi-saving-note';
  const summary=document.createElement('summary');summary.textContent='Cómo calculamos el ahorro';
  const p=document.createElement('p');details.append(summary,p);
  card.insertAdjacentElement('afterend',details);
 }
 $('gxv-context').textContent='Frente a suscripciones directas'+(sum.covered<sum.total?' · '+sum.covered+' de '+sum.total+' servicios incluidos':'');
 card.setAttribute('aria-label','Ahorro estimado de '+savingsMoney(savingTarget)+' al mes entre '+sum.covered+' servicios comparables. Las imágenes representan las plataformas contratadas.');
 if(details){
  details.hidden=false;
  const newest=sum.entries.map(e=>e.reference.revisado_el).filter(Boolean).sort().at(-1)||'';
  details.querySelector('p').textContent='Comparamos el precio mensual de contratación directa con lo que pagas en GOXION por los servicios con referencia disponible. Los perfiles, invitaciones y almacenamiento compartido pueden diferir de una suscripción completa; Google One usa como referencia la oferta pública de 2 TB con AI Plus, sin implicar que tu acceso incluya IA. No se incluyen promociones ni anualidades. Tarifas revisadas: '+(newest||'fecha no disponible')+'.';
 }
 if(!savingObserver){showSavingAmount(savingTarget);observeSavings();}
 else if(card.classList.contains('is-visible')&&savingSeen&&Math.abs(savingTarget-savingCurrent)>.01&&(!savingFrame||previousTarget!==savingTarget))animateSavings(savingTarget);
 else if(card.classList.contains('is-visible')&&!savingSeen){animateSavings(savingTarget,true);savingSeen=true}
 else if(!card.classList.contains('is-visible')){stopSavingsMotion();savingCurrent=savingTarget;showSavingAmount(savingTarget)}
}
document.addEventListener('visibilitychange',()=>{
 const card=$('gxv-savings');if(!card)return;
 card.dataset.motionPaused=String(document.hidden);
 $('focus-icon').dataset.motionPaused=String(document.hidden);
 document.querySelector('.gxb-wrap').dataset.motionPaused=String(document.hidden);
 if(document.hidden){stopSavingsMotion();savingCurrent=savingTarget;showSavingAmount(savingTarget)}
});
function navigate(name,skipScroll){
 if(!['space','catalog','support'].includes(name))return;
 const previous=state.tab,changed=previous!==name;
 if(changed&&state.view)tabScroll?.remember(previous,currentScroll());
 if(name!=='space')wipeServiceSecrets();
 const generation=++scrollGeneration;
 state.tab=name;
 if(typeof window.switchTab==='function')window.switchTab(name==='space'?'inicio':name==='catalog'?'catalogo':'soporte',{preserveScroll:skipScroll||changed});
 document.querySelectorAll('#gxn-nav .gxn-tab').forEach(b=>{
  if(b.dataset.gxnTarget===name)b.setAttribute('aria-current','page');else b.removeAttribute('aria-current')
 });
 $('gxn-profile-menu').hidden=true;
 if(!skipScroll&&changed){const y=state.view?(tabScroll?.get(name)||0):0;requestAnimationFrame(()=>{if(generation===scrollGeneration&&state.tab===name)window.scrollTo({top:y,behavior:'instant'})})}
}
window.GOXION_V2_OPEN_OFFICIAL=name=>navigate(name==='catalog'?'catalog':name==='support'?'support':'space');
window.GOXION_V2_GO_SPACE=()=>navigate('space');
window.GOXION_V2_NOTIFICATION_DESTINATION=(action,ref)=>{
 if(!TOKEN()||!['referral','coupon','service','services','catalog'].includes(action))return false;
 const token=TOKEN();
 if(action==='catalog'){navigate('catalog');return true}
 navigate('space',true);
 const generation=scrollGeneration;
 const valid=()=>TOKEN()===token&&sessionToken===token&&state.tab==='space'&&scrollGeneration===generation;
 const scroll=(node,block='start')=>{if(valid())node?.scrollIntoView({behavior:reduced()?'auto':'smooth',block})};
 const tileFor=()=>[...$('gxs-list').querySelectorAll('.gxs-card')].find(el=>el.dataset.service===String(ref));
 void (async()=>{
  if(!state.view||sessionToken!==token)await load();
  if(!valid())return;
  if(action==='referral'||action==='coupon'){
   const opened=await window.GOXION_V2_OPEN_BENEFIT?.(action==='referral'?'referral':'mission');
   scroll(opened?$('gxb-panel'):document.querySelector('.gxb-wrap'));return
  }
  let tile=ref?tileFor():null;
  if(ref&&!tile){await refreshClient();if(!valid())return;tile=tileFor()}
  if(!valid())return;
  if(tile&&!serviceOperation){
   if(!tile.classList.contains('is-open'))tile.querySelector('.gxs-trigger').click();
   scroll(tile,'center');
  }else scroll($('gxs-list'));
 })().catch(()=>{scroll($('gxs-list'))});
 return true;
};
window.GOXION_V2_SYNC_TAB=name=>{if(name!=='space')wipeServiceSecrets();if(state.tab!==name)scrollGeneration++;state.tab=name};
document.querySelectorAll('#gxn-nav [data-gxn-target]').forEach(b=>b.addEventListener('click',()=>navigate(b.dataset.gxnTarget)));
$('gxn-profile-trigger').addEventListener('click',()=>{
 const menu=$('gxn-profile-menu'),next=menu.hidden;
 notifications()?.close();menu.hidden=!next;
 $('gxn-profile-trigger').setAttribute('aria-expanded',String(next));
});
document.addEventListener('pointerdown',e=>{
 if(!e.target.closest('#gxn-profile-trigger,#gxn-profile-menu')){
  $('gxn-profile-menu').hidden=true;$('gxn-profile-trigger').setAttribute('aria-expanded','false');
 }
});
$('gxn-logout').addEventListener('click',()=>{
 $('gxn-profile-menu').hidden=true;state.view=null;
 if(typeof window.cerrarSesion==='function')window.cerrarSesion();
 window.dispatchEvent(new Event('goxion:client-logout'));
});
function currentScroll(){return Math.max(0,window.scrollY||0,document.scrollingElement?.scrollTop||0,document.documentElement.scrollTop||0,document.body.scrollTop||0)}
let lastY=currentScroll(),travel=0,frame=0;
function updateScroll(){
 frame=0;const y=currentScroll(),d=y-lastY;lastY=y;
 if(y<95){$('gxn-nav').dataset.mode='expanded';travel=0;return}
 if(Math.abs(d)>220){$('gxn-nav').dataset.mode=d<0?'expanded':'compact';return}
 if(Math.sign(travel)!==Math.sign(d))travel=d;else travel=Math.max(-100,Math.min(100,travel+d));
 if(d>0&&y>150&&travel>32){$('gxn-nav').dataset.mode='compact';travel=0}
 if(d<0&&travel< -26){$('gxn-nav').dataset.mode='expanded';travel=0}
}
const scheduleScroll=()=>{if(!frame)frame=requestAnimationFrame(updateScroll)};
window.addEventListener('scroll',scheduleScroll,{passive:true});
document.addEventListener('scroll',scheduleScroll,{passive:true,capture:true});
window.visualViewport?.addEventListener('scroll',scheduleScroll,{passive:true});
function mountGoxy(){
 const host=$('gxn-goxy-slot');if(!host||reduced())return;
 const mount=()=>{try{if(!window.GOXY_ROBOT?.mount)return;const observer=new MutationObserver(()=>{if(host.childElementCount){$('gxn-avatar').classList.add('gxn-robot-ready');observer.disconnect()}});observer.observe(host,{childList:true,subtree:true});window.GOXY_ROBOT.mount(host);if(host.childElementCount){$('gxn-avatar').classList.add('gxn-robot-ready');observer.disconnect()}}catch(_){/* El fallback original sigue visible. */}};
 if(window.GOXY_ROBOT?.mount){mount();return}
 const s=document.createElement('script');s.async=true;s.src='./preview/goxion-ai/goxy-heads.bundle.js';s.onload=mount;document.head.append(s);
}
function syncNotice(){const card=$('focus');let notice=$('gx-feed-stale');const stale=snapshotError||Boolean(state.view?.staleReads?.length);if(!notice){notice=document.createElement('p');notice.id='gx-feed-stale';notice.className='gx-feed-stale';notice.setAttribute('role','status');card.insertAdjacentElement('afterend',notice)}const message=snapshotError?'No pudimos actualizar tu información. Último estado disponible.':stale?'Algunos datos están pendientes de sincronización.':'';if(notice.textContent!==message)notice.textContent=message;notice.hidden=!stale;}
async function finishM1AccountView(){
 if(m1Stage||!document.documentElement.hasAttribute('data-gx-m1-evolution')||!state.view||!sessionToken||TOKEN()!==sessionToken||!window.goxionMissionAPI)return;
 const version=window.GOXION_M1_ACCOUNT_VIEW?.take(state.view.cliente,state.view.gamificacion);
 if(!version)return;
 try{await window.goxionMissionAPI.completeType('estado',version)}catch(error){console.warn('M1: vuelve a consultar tu estado de cuenta para completar la misión.')}
}
function renderClient(){renderHero();renderBenefits();renderServices();drawHistory();renderSavings();syncNotice();void finishM1AccountView()}
window.addEventListener('pageshow',()=>void finishM1AccountView());
function refreshClient(){
 const token=TOKEN();
 if(!state.view||!token||sessionToken!==token||document.hidden||navigator.onLine===false)return Promise.resolve();
 if(refreshFlight?.token===token){refreshFlight.again=true;return refreshFlight.promise}
 const flight={token,again:false,promise:null};refreshFlight=flight;
 flight.promise=(async()=>{
  do{
   flight.again=false;
   const id=state.view?.cliente?.id,revision=benefitRevision;
   if(!id||TOKEN()!==token||refreshFlight!==flight||sessionToken!==token||document.hidden||navigator.onLine===false)break;
   try{
    const next=await data.restore(token);
    if(TOKEN()!==token||refreshFlight!==flight||sessionToken!==token||!next||String(next.cliente.id)!==String(id))break;
    if(revision!==benefitRevision){flight.again=true;continue}
    state.view=continuity?.merge(state.view,next)||next;snapshotError=false;renderClient();
   }catch(error){
    if(TOKEN()!==token||refreshFlight!==flight||sessionToken!==token)break;
    if(error?.status===401){wipeServiceSecrets();window.dispatchEvent(new CustomEvent('goxion:realtime:client-session',{detail:{status:401}}));window.cerrarSesion?.();window.dispatchEvent(new Event('goxion:client-logout'));break}
    snapshotError=true;wipeServiceSecrets();syncNotice();
   }
  }while(flight.again);
 })().finally(()=>{if(refreshFlight===flight)refreshFlight=null});
 return flight.promise;
}
$('focus-icon').dataset.motionPaused=String(document.hidden);
 document.querySelector('.gxb-wrap').dataset.motionPaused=String(document.hidden);
 $('gxv-savings').dataset.motionPaused=String(document.hidden);
 setupBenefits();bindOfficialMissionReceipts();mountGoxy();
document.addEventListener('goxion:prorroga-activada',()=>void refreshClient());
if(m1Stage){
 window.addEventListener('goxion:push-k3-feedback',()=>{if(state.view&&sessionToken===TOKEN())renderBenefits()});
 window.addEventListener('goxion:client-logout',()=>{m1Sample=null});
}
window.addEventListener('goxion:push-mission',()=>{const token=TOKEN();if(state.view)void refreshClient();else if(loadFlight?.token===token)void loadFlight.promise?.then(()=>{if(TOKEN()===token)void refreshClient()});});
let realtimeTimer=0;
if(reader)reader.subscribe(()=>void refreshClient());
else window.addEventListener('goxion:realtime',event=>{if(!['account_state','rewards','referrals','client_state','client_access','cancellations','resync'].includes(event.detail?.scope||''))return;clearTimeout(realtimeTimer);realtimeTimer=setTimeout(()=>void refreshClient(),220)});
window.GOXION_V2_RETRY_FEED=()=>load();
window.addEventListener('goxion:client-ready',()=>{void load()});
window.addEventListener('goxion:client-logout',()=>{window.GOXION_M1_ACCOUNT_VIEW?.clear();loadFlight=null;refreshFlight=null;sessionToken='';clearTimeout(realtimeTimer);tabScroll?.reset();historyDigest='';snapshotError=false;scrollGeneration++;heroStates?.reset();wipeServiceSecrets();serviceOperation=null;greetingPending=false;$('greeting').querySelector('.greeting-line').replaceChildren();$('greeting').setAttribute('aria-label','Hola');stopSavingsMotion();state.view=null;state.serviceDigest='';$('gxs-list').replaceChildren();$('gxm-list').replaceChildren();shell.hidden=true;window.GOXION_V2_CLIENT_ID=''});
if(typeof getCurrentClientKey==='function'&&getCurrentClientKey())void load();
// Se conserva Morphicons del laboratorio aprobado; icono SVG nativo si no hay red.
if(!reduced())import('https://esm.sh/morphicons@2.0.2/dom?bundle').then(mod=>{
 if(typeof mod.createMorph==='function')iconHandle=mod.createMorph($('state-path'),paths[$('focus-icon').dataset.icon]||paths.check,{reducedMotion:'user'});
}).catch(()=>{});
window.addEventListener('online',()=>{if(TOKEN()&&!document.hidden&&(!state.view||sessionToken!==TOKEN())){void load();return}if(state.view&&!document.hidden){if(reader)reader.schedule('resync');else void refreshClient();void notifications()?.refresh({realtime:true})}});
window.addEventListener('offline',()=>{if(state.view){snapshotError=true;wipeServiceSecrets();syncNotice()}});
setInterval(()=>{if(!document.hidden&&state.view&&navigator.onLine!==false){void refreshClient();void notifications()?.refresh({realtime:true})}},45000);
document.addEventListener('visibilitychange',()=>{if(document.hidden){wipeServiceSecrets();return}if(state.view&&(!reader||window.GOXION_REALTIME?.getStatus?.()!=='SUBSCRIBED')){if(reader)reader.schedule('resync');else void refreshClient()}});
window.addEventListener('storage',event=>{if(reader&&(event.key===window.GOXION_CORE?.STORAGE?.CLIENT_TOKEN||event.key===null)&&sessionToken&&TOKEN()!==sessionToken){window.dispatchEvent(new Event('goxion:client-logout'))}});
})();
