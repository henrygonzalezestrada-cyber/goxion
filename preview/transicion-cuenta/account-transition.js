/* GOXION · Transición B · adaptador visual compartido. Sin cálculo ni permisos de cobro. */
(() => {
 'use strict';
 const mode=document.documentElement.dataset.gxAccountTransition;
 if(!mode)return;
 const root=new URL('../../',document.currentScript.src);
 const official=document.documentElement.dataset.gxAccountSurface==='official';
 const source=new URL(official?'ayuda.html':'ayuda-espejo-feed-v2.html',root);
 const globalIndex=new URL(official?'index.html':'index-espejo-transicion.html',root);
 const b2Index=new URL(official?'preview/integracion-b2/index.html':'preview/transicion-cuenta/preview/integracion-b2/index.html',root);
 const marker=official?'goxion:account-navigation':'goxion:mirror-account-navigation';
 const get=(k)=>{try{return sessionStorage.getItem(k)}catch{return null}};
 const set=(k,v)=>{try{sessionStorage.setItem(k,v)}catch{}};
 const remove=(k)=>{try{sessionStorage.removeItem(k)}catch{}};
 const token=()=>window.GOXION_CORE?.getClientToken?.()||'';
 const key=()=>String(window.goxionCurrentClientKey||(typeof getCurrentClientKey==='function'?getCurrentClientKey():'')||'').trim();
 if(mode==='source'){
  let busy=false, saved=null, signal=null, notice=null, noticeTimer=null, request=null;
  function clearNotice(){clearTimeout(noticeTimer);notice?.remove();notice=null}
  function showNotice(message){
   clearNotice();notice=document.createElement('div');notice.className='gx-account-notice';notice.setAttribute('role','status');
   notice.textContent=message;document.body.append(notice);noticeTimer=setTimeout(clearNotice,6500);
  }
  function start(){
   clearNotice();
   const button=document.getElementById('focus-action');
   const rect=button?.getBoundingClientRect();
   if(button&&rect?.width&&rect.bottom>0&&rect.top<innerHeight&&!button.disabled){
    saved={button,disabled:button.disabled,label:button.getAttribute('aria-label'),ariaBusy:button.getAttribute('aria-busy')};
    button.style.setProperty('--gx-account-width',Math.max(44,rect.width)+'px');
    button.classList.add('gx-account-busy');button.disabled=true;button.setAttribute('aria-busy','true');
    button.setAttribute('aria-label','Abriendo tu cuenta');void button.offsetWidth;
    button.style.setProperty('--gx-account-width','44px');
   }else{
    signal=document.createElement('div');signal.className='gx-account-signal';signal.setAttribute('role','status');
    signal.setAttribute('aria-label','Abriendo tu cuenta');signal.innerHTML='<span class="gx-account-ring" aria-hidden="true"></span>';
    document.body.append(signal);
   }
  }
  function reset(){
   busy=false;signal?.remove();signal=null;
   if(saved){
    const {button,disabled,label,ariaBusy}=saved;
    button.classList.remove('gx-account-busy');button.style.removeProperty('--gx-account-width');
    for(const [attr,val] of [['aria-label',label],['aria-busy',ariaBusy]]){if(val===null)button.removeAttribute(attr);else button.setAttribute(attr,val)}
    button.disabled=disabled;saved=null;
   }
  }
  function navigate(destination,client){
   const url=new URL(destination);
   url.searchParams.set('cliente',client);
   if(destination===b2Index)url.searchParams.set('f3','1');
   set(marker,JSON.stringify({from:source.pathname,at:Date.now()}));
   location.assign(url.href);
  }
  window.irAlTicket=async function(){
   if(busy)return;
   const currentKey=key(), currentToken=token();
   if(!currentKey||!currentToken){showNotice('Vuelve a iniciar sesión para consultar tu cuenta.');return}
   busy=true;start();
   const memory='goxion_f5_regimen:'+currentKey;
   const controller=new AbortController();request=controller;
   const timeout=setTimeout(()=>controller.abort(),10000);
   let leaving=false;
   try{
    const response=await fetch(window.GOXION_CORE.endpoint('estado-financiero-b2-beta'),{
     method:'POST',cache:'no-store',headers:{'Content-Type':'application/json','X-Client-Token':currentToken},
     body:JSON.stringify({accion:'mi_estado',datos:{}}),signal:controller.signal
    });
    const json=await response.json();
    if(key()!==currentKey||token()!==currentToken)return;
    if(json.modo==='b2_sin_estado_cobrable'){
     set(memory,'b2');showNotice('Tu calendario necesita revisión. Contacta a soporte antes de pagar.');return;
    }
    if(response.ok&&json.ok===true&&json.modo==='b2_multifecha'){
     set(memory,'b2');if(!/^[\w-]{2,80}$/.test(currentKey))throw Error('Identidad inválida');
     navigate(b2Index,currentKey);leaving=true;return;
    }
    if(response.ok&&json.ok===true&&json.modo==='oficial'){
     set(memory,'global');navigate(globalIndex,currentKey);leaving=true;return;
    }
    // Mantener la salida mensual original; Index verifica el régimen antes de mostrar datos.
    if(get(memory)!=='b2'){navigate(globalIndex,currentKey);leaving=true;return}
    showNotice('No pudimos verificar tu calendario. Toca nuevamente para reintentar.');
   }catch{
    if(key()!==currentKey||token()!==currentToken)return;
    if(get(memory)!=='b2'){navigate(globalIndex,currentKey);leaving=true;return}
    showNotice('No pudimos abrir tu cuenta. Toca nuevamente para reintentar.');
   }finally{
    clearTimeout(timeout);if(request===controller)request=null;
    if(!leaving)reset();
   }
  };
  window.addEventListener('pagehide',()=>{request?.abort()});
  window.addEventListener('pageshow',event=>{
   if(event.persisted||performance.getEntriesByType('navigation')[0]?.type==='back_forward'){reset();clearNotice();remove(marker)}
  });
  return;
 }
 if(mode!=='index')return;
 function isReturn(anchor){
  if(official)return false; // Los enlaces canónicos de Index ya apuntan a Ayuda oficial.
  try{const url=new URL(anchor.href);return url.origin===source.origin&&url.pathname===new URL('ayuda.html',root).pathname}catch{return false}
 }
 const rewrite=()=>{
  for(const a of document.querySelectorAll('a[href]'))if(isReturn(a)){
   const previous=new URL(a.href);const next=new URL(source);next.hash=previous.hash;a.href=next.href;
  }
 };
 function fromSource(){
  try{
   const last=JSON.parse(get(marker)||'null');
   const ref=new URL(document.referrer);
   return ref.origin===source.origin&&ref.pathname===source.pathname&&last?.from===source.pathname&&Date.now()-last.at<3600000&&history.length>1;
  }catch{return false}
 }
 document.addEventListener('click',event=>{
  const link=event.target.closest?.('a[href]');if(!link||event.defaultPrevented||event.button!==0||event.metaKey||event.ctrlKey||event.shiftKey||event.altKey)return;
  if(isReturn(link))rewrite();
  const url=new URL(link.href);
  if(url.origin===source.origin&&url.pathname===source.pathname&&!url.hash&&fromSource()){
   event.preventDefault();history.back();
  }else if(link.classList.contains('gx3-skip')){
   const screen=document.getElementById('gx3-screen');if(screen){event.preventDefault();screen.focus();screen.scrollIntoView({block:'start'})}
  }
 });
 if(!official){const observer=new MutationObserver(rewrite);observer.observe(document.body,{childList:true,subtree:true});rewrite();}
 // Un fallo real de arranque debe seguir teniendo salida, no quedar en un aro infinito.
 setTimeout(()=>{
  if(document.documentElement.classList.contains('gx3-shell-ready'))return;
  const status=document.querySelector('.gx-account-arrival-status');if(!status)return;
  status.className='gx-account-arrival-error';
  status.innerHTML='<span>No pudimos cargar tu cuenta.</span><button type="button">Reintentar</button>';
  status.querySelector('button').addEventListener('click',()=>location.reload());
 },15000);
})();
