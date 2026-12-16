/* Presentation only: global alerts and existing cancellation states. */
(function(){
'use strict';
const norm=v=>String(v||'').normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase().replace(/[^a-z0-9]+/g,' ').trim();
const str=(v,n=100)=>String(v||'').trim().slice(0,n);
const all=n=>['todos','todos los servicios'].includes(norm(n));
function globalItem(a,logo){
 if(a?.activa!==true)return null;
 const name=str(a.plataforma,65)||'Todos los servicios',type=str(a.falla),detail=str(a.mensaje,480),maintenance=norm(type).includes('mantenimiento');
 return {id:'global',kind:'global',name,title:all(name)?'Incidencia general':name+' '+(maintenance?'en mantenimiento':'presenta una incidencia'),meta:type||'Incidencia activa',detail,logo:all(name)?'':logo(name),tone:maintenance?'caution':'alert',priority:90,sig:JSON.stringify([a.id,name,type,detail,a.updated_at||''])};
}
function collect(v,primary,logo){
 const items=[],a=globalItem(v?.alertas,logo);if(a)items.push(a);
 const extension=window.GOXION_PRORROGA?.presentation?.(v,primary);if(extension)items.push(extension);
 (v?.servicios||[]).filter(s=>['solicitada','aprobada'].includes(norm(s.cancelacion?.estado))).forEach((s,i)=>{
 if(primary==='cancellation'&&i===0)return;const c=s.cancelacion,approved=norm(c.estado)==='aprobada';
 items.push({id:'cancel:'+String(c.id||s.id),kind:'cancel',serviceId:String(s.id),name:str(s.nombre,65),title:approved?'Cancelación confirmada':'Cancelación en proceso',meta:str(s.nombre,65),detail:approved&&c.fecha_efectiva?'Fecha efectiva: '+str(c.fecha_efectiva):'Consulta el seguimiento de tu solicitud.',tone:'caution',priority:approved?60:65});
 });
 return items.sort((a,b)=>b.priority-a.priority||a.id.localeCompare(b.id));
}
function create({card,logo,openCancellation,storage=true,seconds=5}){
 const doc=card.ownerDocument,win=doc.defaultView,copy=card.querySelector('.focus-copy'),icon=card.querySelector('.focus-icon'),bottom=card.querySelector('.focus-bottom'),primary=bottom.querySelector('.focus-action');
 const glyphs={prorroga:'M7 2v4M17 2v4M3 9h18M5 4h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2M12 11v5l3 2',global:'M12 3 22 20H2L12 3zM12 9v5M12 17v1',cancel:'M12 2a10 10 0 1 0 0 20a10 10 0 0 0 0-20M8 12h8',resolved:'M4 12l5 5L20 6',more:'M5 12h1m5 0h1m5 0h1','push-feedback':'M18 8a6 6 0 0 0-12 0c0 7-3 7-3 9h18c0-2-3-2-3-9M10 21h4'};
 function el(tag,cls,t){const n=doc.createElement(tag);n.className=cls||'';if(t)n.textContent=t;return n}
 function art(item){const a=el('span','gx-state-art');a.setAttribute('aria-hidden','true');const draw=()=>{const svg=doc.createElementNS('http://www.w3.org/2000/svg','svg');svg.setAttribute('viewBox','0 0 24 24');const path=doc.createElementNS(svg.namespaceURI,'path');path.setAttribute('d',glyphs[item.kind==='prorroga-acuerdo'?'prorroga':item.kind]||glyphs.more);if(item.kind==='push-feedback'){path.setAttribute('d','M3.262 15.326A1 1 0 0 0 4 17h16a1 1 0 0 0 .74-1.673C19.41 13.956 18 12.499 18 8A6 6 0 0 0 6 8c0 4.499-1.411 5.956-2.738 7.326');path.setAttribute('class','gx-k3-pulso-body');const clapper=doc.createElementNS(svg.namespaceURI,'path');clapper.setAttribute('d','M10.268 21a2 2 0 0 0 3.464 0');clapper.setAttribute('class','gx-k3-pulso-clapper');svg.append(path,clapper);a.classList.add('gx-k3-pulse-once')}else svg.append(path);a.append(svg)};if(item.logo){const img=el('img');img.alt='';img.src=item.logo;img.onerror=()=>{img.remove();draw()};a.append(img)}else draw();if(item.kind==='cancel'||item.kind==='resolved')win.GOXION_PULSO_HERO?.prepare(a,item.kind);return a}
 const bubbles=el('div','gx-state-bubbles');bubbles.hidden=true;bubbles.setAttribute('role','group');bubbles.setAttribute('aria-label','Otros estados importantes');bottom.append(bubbles);
 const panel=el('div','gx-state-panel'),body=el('div','gx-state-body'),title=el('div','focus-title'),meta=el('span','focus-meta'),detail=el('div','gx-state-detail'),picture=el('span','gx-state-hero-art'),actions=el('div','focus-bottom'),back=el('button','focus-action','Volver a mi estado'),follow=el('button','focus-action','Ver seguimiento'),list=el('div','gx-state-overflow');
 panel.hidden=true;panel.setAttribute('aria-label','Detalle de estado');title.setAttribute('aria-live','polite');back.type=follow.type='button';body.append(title,meta,detail,list);actions.append(follow,back);panel.append(body,picture,actions);card.append(panel);
 const surveyYes=el('button','focus-action gx-k3-survey-yes','Sí, me llegó'),surveyNo=el('button','focus-action gx-k3-survey-no','No me llegó'),surveyBack=el('button','focus-action gx-k3-survey-back');surveyYes.type=surveyNo.type=surveyBack.type='button';surveyBack.setAttribute('aria-label','Volver a mi estado');surveyBack.innerHTML='<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path stroke-linejoin="round" d="M19 12H5m7-7-7 7 7 7"/></svg>';surveyYes.hidden=surveyNo.hidden=surveyBack.hidden=true;actions.prepend(surveyYes,surveyNo,surveyBack);
 let items=[],account='',last=null,seen='',seenProrroga='',timer=0,opened=null,queued=null,automatic=false,anim=null,closing=false,lastKey='',returnFocus=null,travel=null,exitParts=[],latestView=null,latestPrimary='';
 const reduced=()=>win.matchMedia('(prefers-reduced-motion: reduce)').matches;
 const visible=()=>!doc.hidden&&card.getClientRects().length>0&&(!doc.getElementById('view-dashboard')||doc.body.classList.contains('gx-v2-private-visible'));
 const key=()=>account?'goxion:hero-alert:v1:'+account:'';
 function save(){if(storage&&key())try{win.localStorage.setItem(key(),JSON.stringify({last,seen,seenProrroga}))}catch(_){}}
 function read(id){if(account===id)return;reset();account=id;if(storage&&key())try{const v=JSON.parse(win.localStorage.getItem(key())||'null');if(v){last=v.last?.kind==='global'?v.last:null;seen=typeof v.seen==='string'?v.seen:'';seenProrroga=typeof v.seenProrroga==='string'?v.seenProrroga:''}}catch(_){}}
 function stopExit(){picture.style.visibility='';for(const b of bubbles.children)b.style.visibility='';travel?.remove();travel=null;for(const a of exitParts)a.cancel();exitParts=[];card.classList.remove('gx-state-returning');}
 function render(){const sig=JSON.stringify(items);if(sig===lastKey)return;lastKey=sig;const old=primary.getBoundingClientRect();bubbles.replaceChildren();bubbles.hidden=!items.length;
 for(const item of items.slice(0,2)){const b=el('button','gx-state-bubble');b.type='button';b.dataset.stateId=item.id;b.dataset.tone=item.tone;b.setAttribute('aria-label',item.title);b.append(art(item));b.onclick=()=>show(item,false,b);bubbles.append(b)}
 if(items.length>2){const b=el('button','gx-state-bubble gx-state-more','+'+(items.length-2));b.type='button';b.setAttribute('aria-label','Ver '+(items.length-2)+' estados adicionales');b.onclick=()=>show({id:'more',kind:'more',title:'Otros estados importantes',meta:'Selecciona para consultar',tone:'neutral'},false,b);bubbles.append(b)}
 const now=primary.getBoundingClientRect();if(!reduced()&&old.width&&now.width&&Math.abs(old.left-now.left)>1)primary.animate?.([{transform:'translateX('+(old.left-now.left)+'px)'},{transform:'translateX(0)'}],{duration:280,easing:'cubic-bezier(.2,.8,.2,1)'});
 }
 function hide(immediate=false){
 clearTimeout(timer);timer=0;if(!opened&&!closing)return;
 const old=opened,wasAuto=automatic;opened=null;automatic=false;closing=true;anim?.cancel();stopExit();
 const finish=()=>{if(opened)return;panel.hidden=true;card.classList.remove('gx-state-presenting');stopExit();copy.inert=icon.inert=bottom.inert=false;closing=false;if(!wasAuto&&returnFocus){const b=[...bubbles.children].find(x=>x.dataset.stateId===old?.id)||returnFocus;if(b.isConnected)b.focus({preventScroll:true});else primary.focus({preventScroll:true})}returnFocus=null;drain()};
 if(immediate||reduced()||!panel.animate||!old){finish();return}
 // Shared-element travel in card coordinates: one logo, separate crossfade of text and actions.
 // No fading ancestor around the travelling art; target revealed only on arrival.
 const target=[...bubbles.children].find(b=>b.dataset.stateId===old.id),source=picture.querySelector('.gx-state-art'),destination=target?.querySelector('.gx-state-art');
 const a=source?.getBoundingClientRect(),b=destination?.getBoundingClientRect(),c=card.getBoundingClientRect();
 const duration=460,easing='cubic-bezier(.22,.72,.25,1)';
 card.classList.add('gx-state-returning');
 if(a?.width&&b?.width&&c.width){
  travel=source.cloneNode(true);travel.classList.add('gx-state-flight');travel.setAttribute('aria-hidden','true');
  travel.style.cssText='left:'+(a.left-c.left-card.clientLeft)+'px;top:'+(a.top-c.top-card.clientTop)+'px;width:'+a.width+'px;height:'+a.height+'px;color:'+win.getComputedStyle(picture).color;
  card.append(travel);picture.style.visibility='hidden';target.style.visibility='hidden';
  const dx=b.left+b.width/2-a.left-a.width/2,dy=b.top+b.height/2-a.top-a.height/2,scale=b.width/a.width;
  const flight=travel.animate([{transform:'translate3d(0,0,0) scale(1)'},{transform:'translate3d('+dx+'px,'+dy+'px,0) scale('+scale+')'}],{duration,easing,fill:'both'});exitParts.push(flight);
 }
 const fadeOut=[{opacity:1,transform:'translateY(0)'},{opacity:0,transform:'translateY(-5px)'}],fadeIn=[{opacity:0,transform:'translateY(6px)'},{opacity:1,transform:'translateY(0)'}];
 exitParts.push(body.animate(fadeOut,{duration:240,easing:'ease-out',fill:'both'}),actions.animate([{opacity:1},{opacity:0}],{duration:190,fill:'both'}));
 for(const node of [copy,icon,bottom])exitParts.push(node.animate(fadeIn,{duration:330,delay:90,easing,fill:'both'}));
 if(!travel&&!picture.hidden)exitParts.push(picture.animate([{opacity:1,transform:'scale(1)'},{opacity:0,transform:'scale(.78)'}],{duration:300,easing,fill:'both'}));
 const cleanup=()=>{picture.style.visibility='';if(target)target.style.visibility=''};
 // Master animation acts only as a clock; it does not alter panel opacity.
 anim=panel.animate([{opacity:1},{opacity:1}],{duration,easing:'linear'});
 anim.onfinish=()=>{cleanup();finish()};anim.oncancel=cleanup;
 }
 function show(item,auto=false,source=null){clearTimeout(timer);anim?.cancel();stopExit();picture.style.visibility='';closing=false;opened=item;automatic=auto;returnFocus=source;panel.hidden=false;card.classList.add('gx-state-presenting');copy.inert=icon.inert=bottom.inert=true;
 panel.dataset.tone=item.tone;panel.dataset.kind=item.kind;title.textContent=item.title;meta.textContent=item.meta||'';detail.textContent=item.detail||'';detail.hidden=!item.detail;list.hidden=item.kind!=='more';list.replaceChildren();picture.replaceChildren(art(item));picture.hidden=item.kind==='more';
 if(item.kind==='cancel'||item.kind==='resolved'){picture.setAttribute('role','button');picture.tabIndex=0;picture.setAttribute('aria-label','Reproducir animación del estado');const play=()=>win.GOXION_PULSO_HERO?.play(picture.querySelector('.gx-state-art'),item.kind);picture.onclick=play;picture.onkeydown=e=>{if(e.key==='Enter'||e.key===' '){e.preventDefault();play()}};win.requestAnimationFrame(()=>{if(opened===item)play()})}else{picture.removeAttribute('role');picture.removeAttribute('tabindex');picture.removeAttribute('aria-label');picture.onclick=picture.onkeydown=null}
 if(item.kind==='more')for(const i of items.slice(2)){const b=el('button','gx-state-overflow-item',i.title+' · '+i.name);b.type='button';b.onclick=()=>show(i,false,source);list.append(b)}
 const isSurvey=item.kind==='push-feedback';surveyYes.hidden=surveyNo.hidden=surveyBack.hidden=!isSurvey;back.hidden=isSurvey;follow.hidden=!['cancel','prorroga','prorroga-acuerdo'].includes(item.kind);follow.textContent=item.kind==='prorroga'?'Consultar prórroga':item.kind==='prorroga-acuerdo'?'Ver mi cuenta':'Ver seguimiento';back.textContent=item.kind==='resolved'?'Entendido':'Volver a mi estado';
 if(!reduced())anim=panel.animate?.([{opacity:0,transform:'translateX(9px)'},{opacity:1,transform:'translateX(0)'}],{duration:260,easing:'cubic-bezier(.2,.75,.25,1)'});
 if(auto){timer=win.setTimeout(()=>hide(),seconds*1000);if(item.sig){if(item.kind==='prorroga')seenProrroga=item.sig;else seen=item.sig;save()}}else (isSurvey?surveyYes:back).focus({preventScroll:true});
 }
 surveyBack.onclick=()=>hide();
 let surveyBusy=false;
 async function respondSurvey(yes){if(surveyBusy)return;surveyBusy=true;surveyYes.disabled=surveyNo.disabled=true;
  try{if(await win.GOXION_PUSH_K3?.answerFeedback(yes)){hide(true);if(!yes)win.GOXION_PUSH_K3?.openSettings()}}
  finally{surveyBusy=false;surveyYes.disabled=surveyNo.disabled=false}
 }
 surveyYes.onclick=()=>void respondSurvey(true);surveyNo.onclick=()=>void respondSurvey(false);
 back.onclick=()=>hide();follow.onclick=()=>{if(opened?.kind==='prorroga-acuerdo'){hide(true);primary.click();return}if(opened?.kind==='prorroga'){hide(true);void win.GOXION_PRORROGA?.open?.();return}const id=opened?.serviceId;if(id){hide(true);openCancellation?.(id)}};panel.onkeydown=e=>{if(e.key==='Escape'){e.preventDefault();hide()}};
 function drain(){if(!account||opened||closing||!visible())return;if(queued){const item=queued;queued=null;show(item,true);return}const offer=items.find(i=>i.kind==='prorroga'&&i.sig!==seenProrroga);if(offer){show(offer,true)}}
 function update(view,primaryCode){latestView=view;latestPrimary=primaryCode;const id=String(view?.cliente?.id||'');if(!id){reset();return}read(id);latestView=view;latestPrimary=primaryCode;const raw=view.alertas,a=globalItem(raw,logo);items=collect(view,primaryCode,logo);const survey=win.GOXION_PUSH_K3?.feedbackItem(id);if(survey)items.push(survey);
 if(a){if(a.sig!==seen&&a.sig!==queued?.sig)queued=a;last=a;save()}
 else if(raw?.activa===false&&last&&norm(raw.plataforma||'Todos los servicios')===norm(last.name)){const r={id:'resolved',kind:'resolved',sig:'resolved:'+last.sig,title:all(last.name)?'Incidencia finalizada':last.name+' · Incidencia finalizada',meta:'Aviso cerrado por GOXION',detail:'Si todavía tienes dificultades, puedes acudir a Soporte.',tone:'success'};if(seen!==r.sig){queued=r;seen='closed:'+last.sig}last=null;save()}
 else if(raw?.activa===false){last=null;if(queued?.kind==='global')queued=null;save()}else if(!raw&&queued?.kind==='global')queued=null;
 render();if(opened?.kind==='global'&&(!a||a.sig!==opened.sig))hide(true);if(opened?.kind==='cancel'&&!items.some(x=>x.id===opened.id))hide(true);if(opened?.kind==='push-feedback'&&!survey)hide(true);if(['prorroga','prorroga-acuerdo'].includes(opened?.kind)&&!items.some(x=>x.kind===opened.kind&&x.sig===opened.sig))hide(true);drain();
 }
 function reset(){clearTimeout(timer);queued=null;latestView=null;latestPrimary='';account='';hide(true);items=[];last=null;seen='';seenProrroga='';lastKey='';render()}
 new win.MutationObserver(()=>{if(!visible()&&opened&&automatic)hide(true);else drain()}).observe(doc.body,{attributes:true,attributeFilter:['class']});
 win.addEventListener('goxion:prorroga-estado',()=>{if(latestView)update(latestView,latestPrimary)});
 win.addEventListener('goxion:push-k3-feedback',()=>{if(latestView)update(latestView,latestPrimary)});
 win.addEventListener('goxion:push-k4-open-feedback',()=>{const survey=items.find(i=>i.kind==='push-feedback');if(survey&&visible()){card.scrollIntoView?.({behavior:reduced()?'auto':'smooth',block:'center'});show(survey)}});
 doc.addEventListener('visibilitychange',()=>{if(doc.hidden&&opened&&automatic)hide(true);else drain()});
 return {update,reset};
}
window.GOXION_HERO_STATES=Object.freeze({collect,create});
})();
