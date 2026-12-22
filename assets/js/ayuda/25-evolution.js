(()=>{
const root=document.getElementById('view-inicio'), box=document.getElementById('gx-orbit'), catalog=document.getElementById('catalog-container');
if(!root||!box||!catalog)return;
const motion=matchMedia('(prefers-reduced-motion: reduce)');
// La comparación pública solo usa el catálogo y las referencias vigentes de Mi Espacio.
let referenceRequest;
const data=window.GOXION_V2_DATA;
function description(plan,id){
 const own=String(plan.beneficios||'').replace(/<[^>]*>/g,' ').replace(/\s+/g,' ').trim();
 const base=typeof INFO_SERVICIOS!=='undefined'?INFO_SERVICIOS[id]:'';
 const info=own||base||'';
 const facts=[];
 if(/perfil/i.test(info))facts.push(/\bPIN\b/i.test(info)?'Perfil con PIN':'Perfil individual');
 if(/\b4K\b/i.test(info)&&!/sin 4k|no incluye 4k/i.test(info))facts.push('hasta 4K');
 if(/dolby atmos/i.test(info))facts.push('Dolby Atmos');
 if(/sin anuncios/i.test(info))facts.push('sin anuncios');
 if(/descargas/i.test(info)&&!/sin descargas/i.test(info))facts.push('descargas');
 if(facts.length>=2&&!/\b(?:excepto|excluye|sin acceso|no incluye|no admite|sin descargas|sin PIN)\b/i.test(info)&&!/\b(?:standard|estándar|básico|con anuncios)\b/i.test(plan.nombre)){
  const sentence=new Intl.ListFormat('es-MX',{type:'conjunction'}).format(facts);
  return sentence[0].toUpperCase()+sentence.slice(1)+'.';
 }
 return (own||info.split(/(?<=\.)\s+/)[0]||plan.nombre);
}
function setup(box,offers){
 const q=s=>box.querySelector(s),rail=q('.go-rail'),name=q('.go-name'),price=q('.go-price'),expand=q('.go-expand'),detail=q('.go-detail'),plans=q('.go-plans');
 let priceFx,nameFx;
 let groups=[],tiles=[],selected=-1,lastKey='',pending=false;
const money=v=>'$'+Number(v).toLocaleString('es-MX',{maximumFractionDigits:2});
const isCombo=p=>/\bcombo\b|\s\+\s|(?:netflix|disney\+?|max|hbo|prime|spotify|youtube|vix)\s*\+\s*(?:netflix|disney|hbo|max|prime|spotify|youtube|vix)/i.test(p.nombre||'');

const dots=q('.go-dots'),badge=q('.go-badge');
function compare(g){
 const plan=g?.featured,slot=plans.querySelector('.go-compare');
 if(!slot||!plan||!data||!Number.isFinite(+plan.precio)||+plan.precio<=0||slot.childElementCount)return;
 if(/standard|est.ndar|b.sico|con anuncios|combo|cuenta completa|anual|trimestr/i.test(plan.nombre))return;
 referenceRequest??=data.getPriceReferences().catch(()=>[]);
 referenceRequest.then(refs=>{
  if(!slot.isConnected||groups[selected]!==g||slot.childElementCount)return;
  const result=data.savings({servicios:[{nombre:plan.nombre,monto:plan.precio}]},refs);
  if(!result||!Number.isFinite(result.retail)||result.difference<=0)return;
  const ref=result.entries[0].reference;
  const chart=document.createElement('div');chart.className='go-cost';
  const line=(label,amount,percent)=>{
   const row=document.createElement('div'),caption=document.createElement('span'),value=document.createElement('b');
   caption.textContent=label;value.textContent=money(amount);
   row.style.setProperty('--cost',percent+'%');row.append(caption,value);chart.append(row);
  };
  line('Perfil GOXION',result.goxion,100*result.goxion/result.retail);
  line('Suscripción completa · '+ref.plan,result.retail,100);
  const foot=document.createElement('p');foot.textContent=money(result.difference)+' menos al mes';
  const date=document.createElement('small');date.textContent='Referencia en MXN del '+new Date(ref.revisado_el+'T00:00:00Z').toLocaleDateString('es-MX',{day:'numeric',month:'short',year:'numeric',timeZone:'UTC'});
  chart.append(foot,date);slot.append(chart);
 });
}
function fold(open){
 finishSlide();
 const changing=box.classList.contains('go-expanded')!==open;
 if(changing&&!motion.matches&&price.animate){
  priceFx?.cancel();nameFx?.cancel();
  priceFx=price.animate([{opacity:.72,transform:'translateY(5px)'},{opacity:1,transform:open?'translateY(2px)':'none'}],{duration:385,easing:'ease-out'});
  nameFx=name.animate([{opacity:.76},{opacity:1}],{duration:320});
 }
 box.classList.toggle('go-expanded',open);
 if(!offers&&groups[selected]){
  const chosen=groups[selected];
  name.textContent=open&&chosen.featured?chosen.featured.nombre:chosen.label;
  if(open)compare(chosen);
 }
 detail.hidden=false;detail.inert=!open;
 expand.setAttribute('aria-expanded',String(open));
 tiles[selected]?.setAttribute('aria-expanded',String(open));
 expand.textContent=open?'Cerrar':offers?'Ver oferta':'Ver más';
}
function update(i){
 if(i===selected||!groups[i])return;
 selected=i;const g=groups[i];lastKey=g.key;
 box.classList.toggle('go-pair',g.images.length>1);
 if(badge)badge.textContent=g.kind||'Combo';
 [...dots.children].forEach((dot,k)=>dot.setAttribute('aria-current',String(i===k)));
 tiles.forEach((t,k)=>{
  t.setAttribute('aria-current',String(i===k));
  t.setAttribute('aria-expanded',String(i===k&&box.classList.contains('go-expanded')));
 });
 if(name.textContent&&!motion.matches&&name.parentElement.animate)name.parentElement.animate([{opacity:.55,transform:'translateY(5px)'},{opacity:1,transform:'none'}],{duration:260,easing:'ease-out'});
 name.textContent=g.label;
 q('.go-open').textContent=g.promo?'Ver en el catálogo':offers?'Ver combo':'Ver planes en el catálogo';
 if(g.promo){
  price.textContent=[g.amount,g.title||g.state].filter(Boolean).join(' · ');
  plans.replaceChildren();
  const read=(node,sel)=>node.querySelector(sel)?.textContent.trim()||'';
  const format=value=>value.replace(/(\$\d+\.\d)\b/g,match=>match+'0');
  const row=(label,value)=>{
   if(!value)return;
   const line=document.createElement('div'),key=document.createElement('span'),val=document.createElement('b');
   line.className='go-plan';key.textContent=label;val.textContent=format(value);line.append(key,val);plans.append(line);
  };
  const included=[...g.promo.querySelectorAll('.gx-promo-detail-item strong')].map(el=>el.textContent.trim());
  const contents=included.join(' + ');
  if(contents&&contents!==g.label)row('Incluye',contents);
  const facts=[...g.promo.querySelectorAll('.gx-promo-detail-facts > div')];
  const fact=key=>facts.find(el=>read(el,'span')===key)?.querySelector('strong')?.textContent.trim()||'';
  const duration=fact('Duración');
  row('Duración',/mes/i.test(g.title)?duration.replace(/^1 periodo$/,'1 mes').replace(/^(\d+) periodos$/,'$1 meses'):duration);
  row('Precio regular',read(g.promo,'.gx-promo-old-price'));
  row('Con la oferta',fact('Precio promo'));
  row('Ahorras',g.saving.replace(/^Ahorras\s*/i,''));
  row('Disponibilidad',g.state||fact('Disponibilidad'));
  expand.hidden=false;return
 }
 const available=g.plans.filter(p=>Number(p.disponibles)>0);
 const amounts=available.filter(p=>p.precio!=null&&Number.isFinite(+p.precio)).map(p=>+p.precio);
 price.textContent=!available.length?'Sin cupo por ahora':amounts.length?(available.length>1?'Desde ':'')+money(Math.min(...amounts)):'Consultar precio';
 plans.replaceChildren();
 const summary=document.createElement('div');
 if(!offers&&available.length){
  const candidate=available.find(p=>p.precio!=null&&+p.precio===Math.min(...amounts))||available[0];
  g.featured=candidate;
  const desc=document.createElement('p'),comparison=document.createElement('div');
  summary.className='go-benefits';comparison.className='go-compare';
  desc.textContent=description(candidate,g.id);
  if(box.classList.contains('go-expanded'))name.textContent=candidate.nombre;
  summary.append(desc,comparison);
 }else{
  summary.className='go-plan';summary.textContent=available.length?'Disponible · '+available[0].nombre:'Sin cupo por ahora';
 }
 plans.append(summary);
 if(!offers&&box.classList.contains('go-expanded'))compare(g);
 expand.hidden=false;
}
// E1q · No cambiar la altura de la oferta mientras se desplaza el carrusel.
let settleTimer=0, touching=false, destination=-1;
function takeControl(){destination=-1;clearTimeout(settleTimer)}
function nearest(){
 if(!tiles.length||!rail.clientWidth)return -1;
 const x=rail.scrollLeft;
 return tiles.reduce((best,t,i)=>Math.abs(x-t.offsetLeft)<Math.abs(x-tiles[best].offsetLeft)?i:best,0);
}
function finishSlide(){
 clearTimeout(settleTimer);
 if(touching)return;
 const i=destination>=0?destination:nearest();
 destination=-1;
 if(i<0)return;
 const target=tiles[i].offsetLeft;
 // WebKit puede finalizar entre dos imágenes al cambiar el tamaño del recorte.
 if(Math.abs(rail.scrollLeft-target)>.75)rail.scrollTo({left:target,behavior:'instant'});
 update(i);
}
function waitSlide(){
 clearTimeout(settleTimer);
 if(!touching)settleTimer=setTimeout(finishSlide,145);
}
function move(i,instant=false){
 if(!tiles[i])return;
 if(!rail.clientWidth){pending=true;return}
 pending=false;
 clearTimeout(settleTimer);
 destination=i;
 const left=tiles[i].offsetLeft;
 if(instant||motion.matches||Math.abs(rail.scrollLeft-left)<.75){
  destination=-1;rail.scrollTo({left,behavior:'instant'});update(i);
 }else{
  rail.scrollTo({left,behavior:'smooth'});waitSlide();
 }
}
function img(src){
 const el=document.createElement('img');el.alt='';el.draggable=false;el.onerror=()=>{el.onerror=null;el.src='./Logo individual.png'};el.src=src;return el
}
function render(){
 const all=Object.values(window.catalogGroups||{}).filter(g=>g&&Array.isArray(g.plans)&&document.getElementById('brand-card-'+g.id));
 groups=all.flatMap(g=>{
  let list=g.plans.filter(p=>isCombo(p)===offers);
  if(!list.length)return [];
  if(!offers)return [{key:g.id,id:g.id,label:g.name,images:[g.img],plans:list}];
  return list.map(p=>{
   const match=all.find(b=>b.id!==g.id&&b.img!==g.img&&String(p.nombre).toLowerCase().includes(b.id.toLowerCase()));
   return {key:g.id+p.nombre,id:g.id,label:p.nombre,images:match?[g.img,match.img]:[g.img],plans:[p]}
  })
 });
 if(offers){
  const promos=[...document.querySelectorAll('#gx-promo-showcase:not([hidden]) #gx-promo-deck article.gx-promo-deck-card')];
  promos.forEach(card=>{
   const read=sel=>card.querySelector(sel)?.textContent.trim()||'';
   const images=[...card.querySelectorAll('.gx-promo-card-logos img')].map(el=>el.src);
   const label=read('.gx-promo-platform-name'),amount=read('.gx-promo-primary-value'),saving=read('.gx-promo-saving'),duration=read('.gx-promo-detail-facts strong');
   const action=card.querySelector('[data-gx-promo-action]'),state=action?.dataset.contractEnabled==='0'?action.dataset.contractLabel:'';
   if(!images.length||!label)return;
   const title=read('.gx-promo-offer-title'),kind=read('.gx-promo-card-kind');
   const brand=all.find(b=>b.img&&new URL(b.img,document.baseURI).href===images[0]);
   groups.push({key:'promo-'+label+title,id:brand?.id,label,images,promo:card,amount,state,saving,duration,title,kind,plans:[]})
  })
 }
 const order=['netflix','disney','prime','max','youtube','crunchyroll','vix'];
 const rank=g=>order.includes(g.id)?order.indexOf(g.id):100;
 if(!offers){
  groups.sort((a,b)=>rank(a)-rank(b));
  const total=groups.length;
  groups=groups.filter(g=>g.plans.some(p=>Number(p.disponibles)>0)).slice(0,4);
  q('.go-all').hidden=total===groups.length;
 }
 takeControl();rail.replaceChildren();selected=-1;tiles=[];fold(false);
 if(offers)groups.sort((a,b)=>Number(b.images.length>1)-Number(a.images.length>1));
 box.hidden=!groups.length;
 dots.hidden=groups.length<2;dots.replaceChildren();
 if(box.hidden)return;
 tiles=groups.map((g,i)=>{
  const t=document.createElement('button'),art=document.createElement('span');t.type='button';t.className='go-tile';t.setAttribute('aria-label',g.label);
  art.className='go-art'+(g.images.length>1?' pair':'');
  g.images.forEach(url=>{const pane=document.createElement('span');pane.className='go-pane';const cover=img(url);
   {
    const edges=()=>pane.style.setProperty('--go-edge','url('+JSON.stringify(cover.currentSrc||cover.src)+')');
    cover.addEventListener('load',edges,{once:true});if(cover.complete&&cover.naturalWidth)edges();
   }
   const base=document.createElement("span");base.className="go-base";pane.append(cover,base);art.append(pane)});
  t.append(art);t.setAttribute('aria-controls',detail.id);t.setAttribute('aria-expanded','false');
  const dot=document.createElement('button');dot.type='button';dot.setAttribute('aria-label','Mostrar '+g.label+(g.title?' · '+g.title:''));
  dot.addEventListener('click',()=>move(i));dots.append(dot);
  t.addEventListener('click',()=>{if(i===selected)fold(!box.classList.contains('go-expanded'));else move(i)});
  t.addEventListener('keydown',e=>{if(!['ArrowLeft','ArrowRight','Home','End'].includes(e.key))return;e.preventDefault();const n=e.key==='Home'?0:e.key==='End'?tiles.length-1:Math.max(0,Math.min(tiles.length-1,i+(e.key==='ArrowRight'?1:-1)));tiles[n].focus({preventScroll:true});move(n)});
  rail.append(t);return t
 });
 let i=groups.findIndex(g=>g.key===lastKey);if(i<0)i=offers?0:Math.max(0,groups.findIndex(g=>g.id==='netflix'));
 move(i,true);update(i)
}
rail.addEventListener('scroll',waitSlide,{passive:true});
rail.addEventListener('scrollend',finishSlide);
rail.addEventListener('wheel',e=>{if(e.deltaX||e.shiftKey)takeControl()},{passive:true});
rail.addEventListener('touchstart',()=>{touching=true;takeControl()},{passive:true});
for(const type of ['touchend','touchcancel'])rail.addEventListener(type,e=>{
 touching=e.touches.length>0;waitSlide();
},{passive:true});
rail.addEventListener('transitionend',e=>{
 if(e.target===rail&&e.propertyName==='height'&&!touching)waitSlide();
});
expand.addEventListener('click',()=>fold(!box.classList.contains('go-expanded')));
function route(g){
 const search=document.getElementById('gx-catalog-search');if(search)search.value='';
 switchTab('catalogo');
 const filters=document.getElementById('gx-catalog-filters');
 filters?.querySelector(g&&offers&&!g.promo?'[data-e1-combos]':'.gx-catalog-filter-chip')?.click();
 if(!g)return;
 if(g.promo){
  if(!g.promo.isConnected)return;
  const dot=document.querySelector('#gx-promo-dots [data-gx-promo-dot="'+g.promo.dataset.gxPromoIndex+'"]');dot?.click();
  requestAnimationFrame(()=>{g.promo.focus({preventScroll:true});g.promo.scrollIntoView({block:'center',behavior:motion.matches?'instant':'smooth'})});return
 }
 const card=document.getElementById('brand-card-'+g.id),head=card?.querySelector('.brand-header');if(!head)return;
 if(!card.classList.contains('expanded'))head.click();
 const n=window.catalogGroups[g.id]?.plans.indexOf(g.featured||g.plans.find(p=>+p.disponibles>0)||g.plans[0]);
 const pill=card.querySelectorAll('.plan-pill')[n];if(pill&&!pill.disabled)pill.click();
 requestAnimationFrame(()=>{head.focus({preventScroll:true});head.scrollIntoView({block:'center',behavior:motion.matches?'instant':'smooth'})})
}
q('.go-all')?.addEventListener('click',()=>route(null));
q('.go-open').addEventListener('click',()=>{finishSlide();route(groups[selected])});
const promoDeck=document.getElementById('gx-promo-deck');
if(offers&&promoDeck){
 const refresh=new MutationObserver(()=>{if(root.classList.contains('active'))render();else pending=true});
 refresh.observe(promoDeck,{childList:true});
 const showcase=document.getElementById('gx-promo-showcase');
 if(showcase)refresh.observe(showcase,{attributes:true,attributeFilter:['hidden']});
}
new MutationObserver(()=>{if(root.classList.contains('active'))render();else pending=true}).observe(catalog,{childList:true});
new MutationObserver(()=>{if(root.classList.contains('active')&&pending)render()}).observe(root,{attributes:true,attributeFilter:['class']});
if(typeof ResizeObserver==='function'){let width=0;new ResizeObserver(()=>{if(rail.clientWidth&&width!==rail.clientWidth){width=rail.clientWidth;move(destination>=0?destination:selected,true)}}).observe(rail)}
render();
}
setup(box,false);
setup(document.getElementById('gx-offers'),true);
// Entrada única por ilustración. La lectura nunca depende del movimiento.
if(typeof IntersectionObserver==='function'&&!motion.matches){
 const appear=new IntersectionObserver(entries=>{
 let order=0;
 for(const e of entries){
  if(!e.isIntersecting || e.intersectionRatio<.45)continue;
  const el=e.target;appear.unobserve(el);
  if(motion.matches||!el.animate)continue;
  const art=el.classList.contains('gf-art'), tilt=el.closest('li:nth-child(even)')?12:-12;
  const delay=el.closest('.gf-pair')?(el.closest('div').previousElementSibling?145:0):Math.min(order++,3)*85;
  el.animate([{transform:art?'perspective(420px) translateY(13px) rotateY('+tilt+'deg) rotateZ('+tilt/2+'deg) scale(.87)':'translateY(10px) scale(.93)',opacity:.42},{transform:'none',opacity:1}],{duration:art?680:510,delay,fill:'backwards',easing:'cubic-bezier(.18,.82,.24,1)'});
 }
 },{threshold:.45});
 root.querySelectorAll('.gf-why .gf-art,.gf-pair dd,.gf-free b').forEach(el=>appear.observe(el));
}
// E1o · El reloj de Mi Espacio es independiente de los efectos del resto del feed.
{
 const card=root.querySelector('#guest-action-card'), deck=card.querySelector('.gf-slides');
 const items=Array.from(deck.children), controls=card.querySelector('.gf-controls');
 let at=0,timer=0,start=null,keyboard=false;
 const dots=items.map((item,i)=>{
  const dot=document.createElement('button');dot.type='button';dot.className='gf-dot';
  dot.setAttribute('aria-label','Mostrar '+item.querySelector('h4').textContent);
  dot.addEventListener('click',()=>show(i));controls.append(dot);return dot;
 });
 function canPlay(){
  return !document.hidden && root.classList.contains('active') && !motion.matches && !keyboard && !start;
 }
 function schedule(){
  clearTimeout(timer);timer=0;
  if(!canPlay())return;
  timer=setTimeout(()=>{
   timer=0;
   if(!canPlay())return;
   const r=deck.getBoundingClientRect();
   if(r.width && r.height && Math.min(innerHeight,r.bottom)-Math.max(0,r.top)>=r.height*.2)show(at+1);
   else restart();
  },5000);
 }
 function restart(){schedule()}
 function show(index,init=false){
  const next=(index+items.length)%items.length,dir=index<at?-1:1;
  if(!init&&next===at){restart();return}
  items.forEach((li,i)=>{
   li.getAnimations?.({subtree:true}).forEach(a=>a.cancel());
   li.setAttribute('aria-hidden',String(i!==next));
   dots[i].setAttribute('aria-current',String(i===next));
  });
  if(!init&&!motion.matches&&deck.animate){
   items[at].animate([{opacity:1,visibility:'visible'},{opacity:0,visibility:'visible'}],{duration:145,easing:'ease-out'});
   const [art,copy]=items[next].children;
   art.animate([{opacity:0,transform:'perspective(380px) translateX('+dir*16+'px) rotateY('+dir*30+'deg) scale(.87)'},{opacity:1,transform:'none'}],{duration:560,easing:'cubic-bezier(.18,.8,.21,1)'});
   copy.animate([{opacity:0,transform:'translateY(6px)'},{opacity:1,transform:'none'}],{delay:110,fill:'backwards',duration:365,easing:'ease-out'});
  }
  at=next;restart();
 }
 deck.addEventListener('pointerdown',e=>{
  if(!e.isPrimary||e.button!==0)return;
  start=[e.clientX,e.clientY,e.pointerId];clearTimeout(timer);
  try{deck.setPointerCapture(e.pointerId)}catch{start=null;restart()}
 });
 function end(e){
  if(!start||start[2]!==e.pointerId)return;
  const dx=e.clientX-start[0],dy=e.clientY-start[1];start=null;
  if(e.type==='pointerup'&&Math.abs(dx)>30&&Math.abs(dx)>Math.abs(dy)*1.3)show(at+(dx<0?1:-1));
  else restart();
 }
 for(const type of ['pointerup','pointercancel','lostpointercapture'])deck.addEventListener(type,end);
 card.addEventListener('keydown',e=>{
  if(e.key==='ArrowLeft'||e.key==='ArrowRight'){
   e.preventDefault();keyboard=true;deck.setAttribute('aria-live','polite');
   show(at+(e.key==='ArrowRight'?1:-1));dots[at].focus({preventScroll:true});
  }
 });
 controls.addEventListener('focusin',e=>{if(e.target.matches(':focus-visible')){keyboard=true;schedule()}});
 controls.addEventListener('focusout',()=>{keyboard=false;deck.setAttribute('aria-live','off');restart()});
 card.addEventListener('pointerdown',()=>{keyboard=false;deck.setAttribute('aria-live','off');restart()},true);
 function resume(){start=null;restart()}
 document.addEventListener('visibilitychange',resume);
 window.addEventListener('pageshow',resume);
 motion.addEventListener('change',resume);
 let wasActive=root.classList.contains('active');
 new MutationObserver(()=>{const now=root.classList.contains('active');if(wasActive!==now){wasActive=now;resume()}}).observe(root,{attributeFilter:['class']});
 if('IntersectionObserver' in window){
  const watch=new IntersectionObserver(entries=>{
   for(const e of entries){
    if(e.target===deck){if(e.isIntersecting&&!start)restart()}
    else e.target.classList.toggle('gf-lit',e.isIntersecting);
   }
  });
  [deck,root.querySelector('#gf-rewards'),root.querySelector('.gf-invite')].forEach(el=>watch.observe(el));
 }
 deck.classList.add('gf-ready');controls.hidden=false;show(0,true);
}
// Enlazar la entrada pública con el cierre real del splash, una vez.
{
 const hero=root.querySelector('.e1c-hero'),veil=document.getElementById('gx-v2-handoff');
 function welcome(){
  if(!root.classList.contains('active')||motion.matches||hero.getBoundingClientRect().bottom<0)return;
  hero.classList.add('e1o-arrive');
  setTimeout(()=>hero.classList.remove('e1o-arrive'),800);
 }
 if(veil&&!veil.hidden){
  const ready=new MutationObserver(()=>{if(veil.hidden){ready.disconnect();welcome()}});
  ready.observe(veil,{attributeFilter:['hidden']});
 }else welcome();
 const trigger=hero.querySelector('.gx-welcome-trigger'), shell=document.getElementById('gx-welcome-morph-shell');
 function glint(e){
  if(motion.matches)return;
  const r=trigger.getBoundingClientRect();
  for(const surface of [trigger,shell,document.querySelector("#gx-welcome-modal .gx-welcome-sheet")]){
   if(!surface)continue;
   surface.style.setProperty('--gx-touch',Math.round(100*(e.clientX-r.left)/r.width)+'%');
   surface.style.setProperty('--gy-touch',Math.round(100*(e.clientY-r.top)/r.height)+'%');
  }
 }
 trigger.addEventListener('pointerdown',glint);
 trigger.addEventListener('pointermove',e=>{if(e.pointerType==='mouse')glint(e)});
 trigger.addEventListener('pointerleave',()=>{
  trigger.style.removeProperty('--gx-touch');trigger.style.removeProperty('--gy-touch');
 });

}
// Trazos originales del paquete PulsoIcon 6.2.0 (CityPulso, ISC), ya integrado en GOXION.
 // Una sola respuesta expresiva al entrar cada paso al viewport; las otras superficies conservan su runtime.
 if(typeof IntersectionObserver==='function'){
 const io=new IntersectionObserver(entries=>{for(const entry of entries){if(!entry.isIntersecting||!root.classList.contains('active'))continue;const icon=entry.target;io.unobserve(icon);if(motion.matches||!icon.animate)continue;
   const name=icon.dataset.e1dPulso;
   if(name==='check-check'){[...icon.children].forEach((path,i)=>{path.setAttribute('pathLength','1');path.style.strokeDasharray='1 1';path.animate([{strokeDashoffset:1,opacity:0},{strokeDashoffset:0,opacity:1}],{duration:550,delay:i*150,easing:'ease-in-out'});});}
   else if(name==='circle-plus'){[...icon.children].slice(1).forEach((path,i)=>{path.style.transformBox='view-box';path.style.transformOrigin='12px 12px';path.animate([{transform:'rotate(0deg)'},{transform:'rotate(90deg)'},{transform:'rotate(0deg)'}],{duration:480,delay:i*55,easing:'ease-in-out'});});}
   else if(name==='receipt-text'){[...icon.children].slice(0,3).forEach((path,i)=>{path.style.transformBox='view-box';path.style.transformOrigin='8px 12px';path.animate([{transform:'scaleX(0)'},{transform:'scaleX(1)'}],{duration:400,delay:i*70,easing:'ease-in-out'});});}
 }},{threshold:.65});root.querySelectorAll('.hiw-title .e1d-pulso').forEach(el=>io.observe(el));
 }
})();
(()=>{
const by=id=>document.getElementById(id),all=s=>document.querySelectorAll(s),motion=matchMedia('(prefers-reduced-motion: reduce)');
function init(){
 const legal=window.GOXION_LEGAL_V2;
 const term=by('modal-terminos'),nav=term.querySelector('.gx-legal-reader-tabs');
 for(const id of ['terminos','garantia','lealtad','referidos']){
  const modal=by('modal-'+id),head=modal.querySelector('.gx-dialog-legacy-head'),close=head.querySelector('.close-btn'),scroll=modal.querySelector('.gx-dialog-legacy-scroll');
  modal.setAttribute('role','dialog');modal.setAttribute('aria-modal','true');modal.setAttribute('aria-label',head.querySelector('.modal-title').textContent);
  close.innerHTML='<svg aria-hidden="true" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M6 6l12 12M18 6L6 18"/></svg>';
  if(nav&&['terminos','garantia'].includes(id)){
   const sel=document.createElement('select');sel.className='e2-picker';sel.setAttribute('aria-label','Elegir documento');
   for(const b of nav.querySelectorAll('button'))sel.add(new Option(b.textContent,b.dataset.legalDoc));
   sel.add(new Option('Garantía y trato justo','garantia'));
   const sync=()=>sel.value=id==='garantia'?id:nav.querySelector('[aria-current="page"]')?.dataset.legalDoc||'terminos';
   sync();head.after(sel);
   if(id==='terminos')new MutationObserver(sync).observe(nav,{attributes:true,subtree:true,attributeFilter:['aria-current']});
   sel.onchange=()=>{
    const key=sel.value;sync();
    if(key==='garantia'){closeModal('modal-terminos');openModal('modal-garantia')}
    else{if(id==='garantia')closeModal('modal-garantia');legal.openDocument(key)}
   }
  }
  modal.classList.add('e2-reader');
  let trigger;
  new MutationObserver(()=>{
   if(modal.classList.contains('show')){
    trigger=document.activeElement;scroll.scrollTop=0;close.focus({preventScroll:true})
   }else if(trigger?.isConnected&&!document.querySelector('.e2-reader.show'))trigger.focus({preventScroll:true})
  }).observe(modal,{attributes:true,attributeFilter:['class']});
  modal.addEventListener('keydown',e=>{
   if(e.key==='Escape'){e.preventDefault();close.click()}
   if(e.key!=='Tab')return;
   const list=[...modal.querySelectorAll('button,select,a[href]')].filter(b=>b.getClientRects().length&&!b.disabled);
   if(e.shiftKey&&e.target===list[0]){e.preventDefault();list.at(-1)?.focus()}
   else if(!e.shiftKey&&e.target===list.at(-1)){e.preventDefault();close.focus()}
  });
 }
 const phone=String(window.GOXION_CORE?.BUSINESS?.WHATSAPP||'').replace(/\D/g,'');
 for(const link of all('.e2-wa')){
  if(phone)link.href='https://wa.me/'+phone+'?text='+encodeURIComponent('Hola, tengo una duda antes de contratar con GOXION.');
  else link.hidden=true;
 }
 const clock=new Intl.DateTimeFormat('en-US',{timeZone:'America/Mexico_City',weekday:'short',hour:'2-digit',hourCycle:'h23'});
 function hours(){
  const parts=Object.fromEntries(clock.formatToParts(new Date()).map(t=>[t.type,t.value]));
  const on=parts.weekday!=='Sun'&&+parts.hour>=9&&+parts.hour<23;
  for(const el of all('.e2-hours b')){if(el.dataset.on===String(on))continue;el.dataset.on=String(on);el.textContent=on?'En horario de atención':'Fuera del horario de atención';el.classList.toggle('live',on)}
 }
 hours();
 for(const btn of all('.e2-question'))btn.onclick=()=>{
  const expand=btn.getAttribute('aria-expanded')!=='true';
  btn.setAttribute('aria-expanded',String(expand));btn.nextElementSibling.inert=!expand;
  if(btn.getAttribute('aria-controls')==='e2-contact')btn.setAttribute('aria-label',expand?'Cerrar opciones de contacto':'Mostrar opciones de contacto');
  hours();
  if(expand&&btn.nextElementSibling.id==='e2-contact')setTimeout(()=>{if(!btn.nextElementSibling.inert)btn.nextElementSibling.scrollIntoView({block:'nearest',behavior:motion.matches?'instant':'smooth'})},motion.matches?0:380)
 };
 const demo=by('e2-demo'),examples=[[...demo.children].map(el=>el.textContent),['No puedo entrar a mi perfil.','Te ayudo a revisar tu acceso. ¿En qué dispositivo aparece el problema?'],['¿Tengo alguna promoción?','Puedes revisar tus cupones y su vigencia en Mi Espacio.']];
 const exchanges=examples.map(([ask,answer])=>{
  const row=document.createElement('div');row.className='exchange';
  row.innerHTML='<p></p><div class="e2-reply"><i aria-hidden="true"><b></b><b></b><b></b></i><p></p></div>';
  row.firstChild.textContent=ask;row.lastChild.lastChild.textContent=answer;
  return row;
 });
 demo.replaceChildren(...exchanges);
 const face=by('e2-example').querySelector('.e2-robot>span');
 let index=0,timer,answerTimer,visible=false,playing=false;
 function showExample(){
  const row=exchanges[index];
  exchanges.forEach(item=>item.classList.toggle('current',item===row));
  demo.classList.toggle('typing',playing);
  if(!playing)return;
  face.dataset.mood='thinking';
  const enter=[{opacity:0,transform:'translateY(6px)'},{opacity:1,transform:'none'}];
  row.firstChild.animate?.(enter,{duration:300,easing:'ease-out'});
  answerTimer=setTimeout(()=>{
   demo.classList.remove('typing');face.dataset.mood='happy';
   row.lastChild.lastChild.animate?.(enter,{duration:340,easing:'ease-out'});
  },1500);
  timer=setTimeout(()=>{index=(index+1)%exchanges.length;showExample()},8500);
 }
 function schedule(){
  const play=visible&&!document.hidden&&!motion.matches;
  if(play===playing)return;
  clearTimeout(timer);clearTimeout(answerTimer);playing=play;showExample()
 }
 showExample();
 by('e2-preview').onclick=()=>{switchTab('soporte');setTimeout(()=>{
  const el=by('e2-example');if(el.getClientRects().length){el.focus({preventScroll:true});el.scrollIntoView({block:'start',behavior:motion.matches?'instant':'smooth'})}
 },420)};
 for(const link of all('.e2-jump'))link.onclick=()=>{
  const fromHome=!!link.closest('#e2-invite');
  if(fromHome)switchTab('soporte');
  setTimeout(()=>{
   const title=by('e2-faq-title');
   if(!title.getClientRects().length)return;
   title.focus({preventScroll:true});title.scrollIntoView({block:'start',behavior:motion.matches?'instant':'smooth'})
  },fromHome?420:0);
 };
 const seen=new Set();
 function refresh(){
  for(const slot of all('.e2-robot>span')){
   const active=seen.has(slot)&&!document.hidden;
   if(active)window.GOXY_ROBOT?.mount(slot);
   slot.dataset.goxyPaused=String(!active||motion.matches)
  }
  by('e2-example').classList.toggle('lit',visible&&!document.hidden);
  schedule();hours()
 }
 const obs=new IntersectionObserver(entries=>{
  for(const e of entries){
   if(e.target===demo)visible=e.isIntersecting&&e.intersectionRatio>=.5;
   else if(e.isIntersecting)seen.add(e.target);else seen.delete(e.target)
  }
  refresh()
 },{threshold:[0,.5]});
 all('.e2-robot>span').forEach(el=>obs.observe(el));obs.observe(demo);
 document.addEventListener('visibilitychange',refresh);motion.addEventListener('change',refresh);
 setInterval(()=>{if(!document.hidden&&[...all('.e2-hours')].some(el=>el.getClientRects().length))hours()},60000)
}
if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',init,{once:true});else init()
})();