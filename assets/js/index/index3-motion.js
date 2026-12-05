/* R11: official GOXION 05-index-header-morph.js (R13/R17), adapted:
   exponential interpolation + idle scroll settling, with one visual value
   and the R10 native sticky close control. Geometry is cached; only leaf
   transforms and opacity are painted during scroll. */
(() => {
 'use strict';
 const reduced=matchMedia('(prefers-reduced-motion: reduce)');
 const root=document.documentElement;
 const clamp=(n,a=0,b=1)=>Math.min(b,Math.max(a,n));
 const smooth=n=>{const p=clamp(n);return p*p*(3-2*p)};
 const set=(node,k,v)=>{if(node&&node.style[k]!==v)node.style[k]=v};
 const fade=(n,v)=>set(n,'opacity',String(+v.toFixed(3)));
 const transform=(n,x,y,s=1)=>set(n,'transform','translate3d('+x.toFixed(2)+'px,'+y.toFixed(2)+'px,0) scale('+s.toFixed(4)+')');
 const TAU=48,SETTLE_TAU=26,IDLE_MS=120,SNAP_IDLE_MS=250;
 const EASE='cubic-bezier(.2,.78,.24,1)';
 let screen,header,stage,geom,nodes={},last=-1,lastCover=-1,raf=0,measureRaf=0,width=0,observer,idle=0,until=0;
 let value=0,goal=0,lastTick=0,lastScroll=0,lastY=0,gesture=false,touching=false;
 let snapTimer=0,snapRaf=0,snapping=false;
 const smoothing=(current,target,dt,tau)=>current+(target-current)*(1-Math.exp(-dt/tau));
 const currentY=()=>Math.max(0,window.scrollY);
 const modalOpen=()=>root.dataset.gx3Sheet==='true'||!!document.querySelector('#payment-modal.show,#bank-modal.show');
 const detailStates=new WeakMap();
 function pause(ms=160){
  until=Math.max(until,performance.now()+ms);
  if(root.dataset.gx3Moving!=='true')root.dataset.gx3Moving='true';
  if(!idle)idle=setTimeout(resume,ms);
 }
 function resume(){
  idle=0;const remain=until-performance.now();
  if(remain>0){idle=setTimeout(resume,remain);return}
  root.dataset.gx3Moving='false';until=0;
 }
 function copyVisualStyle(src,dst){
  const style=getComputedStyle(src);
  for(const k of ['fontFamily','fontSize','fontWeight','fontVariantNumeric','lineHeight','letterSpacing','color','textAlign','whiteSpace','overflowWrap','textWrap','display','alignItems','alignSelf','gap','flexWrap','padding','boxSizing'])dst.style[k]=style[k];
 }
 function measure(){
  measureRaf=0;
  if(!header?.isConnected||!stage?.isConnected||!nodes.amount||!nodes.proxy)return;
  // Measure the untransformed, semantic source; never cancel an active
  // transform. The header is native sticky and its morph layer overflows
  // visibly over the hero, independent of browser-chrome height.
  const a=nodes.amount,proxy=nodes.proxy,copy=nodes.copy;
  const r=a.getBoundingClientRect(),c=copy.getBoundingClientRect(),h=header.getBoundingClientRect(),base=screen.getBoundingClientRect();
  const hasPrice=stage.dataset.hasPrice==='true';
  copyVisualStyle(a,proxy);
  // The semantic title can be 171.25px wide while offsetWidth is 171px.
  // A rounded-down replica wraps a perfectly fitting title, then overflows
  // the sticky bar. Retain measured geometry and its actual line policy.
  const lineHeight=parseFloat(getComputedStyle(a).lineHeight);
  const singleLineStatus=!hasPrice&&Number.isFinite(lineHeight)&&r.height<=lineHeight+.5;
  proxy.style.width=Math.ceil(r.width)+'px';proxy.style.height=r.height+'px';proxy.style.margin='0';proxy.style.maxWidth='none';
  if(singleLineStatus)proxy.style.whiteSpace='nowrap';
  [...a.children].forEach((child,i)=>{if(proxy.children[i])copyVisualStyle(child,proxy.children[i])});
  const x=r.left-c.left,y=r.top-base.top-(c.top-h.top);
  const w=copy.clientWidth,hh=copy.clientHeight;
  const digits=nodes.digits?.offsetWidth||r.width;
  let scale=Math.min(hasPrice?.65:.76,(w-3)/Math.max(digits,1),(hh-6)/Math.max(r.height,1));
  let targetY=(hh-r.height*scale)/2,labelX=0,labelY=0;
  if(nodes.compact){
   let available=w-digits*scale-9;
   if(available<78){
    scale=Math.min(scale,(hh-15)/Math.max(r.height,1));
    targetY=0;labelX=0;nodes.compact.style.maxWidth=w+'px';
    labelY=hh-14;
   }else{
    labelX=digits*scale+9;nodes.compact.style.maxWidth=available+'px';
    labelY=(hh-nodes.compact.offsetHeight)/2;
   }
  }
  geom={range:Math.max(132,Math.min(190,stage.offsetHeight+12)),x,y,scale,targetY,labelX,labelY};
  if(nodes.compact)transform(nodes.compact,labelX,labelY);
  last=-1;lastCover=-1;goal=clamp(currentY()/geom.range);if(!gesture&&!snapping)value=goal;paint();
 }
 function queueMeasure(){if(!measureRaf)measureRaf=requestAnimationFrame(measure)}
 function paint(){
  if(!geom||!header?.isConnected||!stage?.isConnected)return;
  const p=value, cover=smooth(goal/.14);
  if(cover!==lastCover){fade(nodes.cover,cover);lastCover=cover}
  if(p===last)return;last=p;
  const done=reduced.matches?(p>=.5?1:0):p;
  // The official morph shrinks the price early and then finishes its
  // lateral displacement. That keeps it clear of the approaching card.
  const move=smooth(done/.92),shrink=smooth(done/.66);
  fade(nodes.owner,1-smooth(done/.28));
  fade(nodes.title,1-smooth(done/.31));
  fade(nodes.due,1-smooth(done/.38));
  fade(nodes.currency,1-smooth(done/.30));
  fade(nodes.compact,smooth((done-.66)/.23));
  if(nodes.compactStatus){
   // The long semantic title keeps its measured geometry while the short
   // visual label appears only at the end of the same compositor morph.
   const blend=smooth((done-.58)/.40);
   fade(nodes.proxy,1-blend);fade(nodes.compactStatus,blend);
   transform(nodes.compactStatus,6*(1-blend),0,.96+.04*blend);
  }
  transform(nodes.proxy,geom.x*(1-move),geom.y+(geom.targetY-geom.y)*move,1+(geom.scale-1)*shrink);
 }
 function schedule(){if(!raf)raf=requestAnimationFrame(tick)}
 function tick(ts){
  raf=0;if(!geom)return;
  const dt=lastTick?clamp(ts-lastTick,0,80):16.7;lastTick=ts;
  const tau=snapping||ts-lastScroll>IDLE_MS?SETTLE_TAU:TAU;
  value=smoothing(value,goal,dt,tau);
  if(Math.abs(value-goal)<.003)value=goal;
  paint();
  if(value!==goal){pause(100);schedule()}else lastTick=0;
 }
 function cancelSnap(){
  clearTimeout(snapTimer);snapTimer=0;
  if(snapRaf)cancelAnimationFrame(snapRaf);
  snapRaf=0;snapping=false;
 }
 function settle(){
  snapTimer=0;
  if(!gesture||touching||snapping||!geom||modalOpen()||reduced.matches)return;
  const max=Math.max(0,root.scrollHeight-window.innerHeight);
  const anchor=Math.min(geom.range,max),y=currentY();
  if(anchor<8||y>=anchor||y<1){gesture=false;return}
  const target=y<anchor/2?0:anchor;
  if(Math.abs(y-target)<1){gesture=false;return}
  snapping=true;let lastTime=0,prevY=y,started=performance.now();
  const step=ts=>{
   snapRaf=0;
   if(touching||modalOpen()||Math.abs(currentY()-prevY)>24){snapping=false;gesture=false;return}
   const y=currentY(),dt=lastTime?clamp(ts-lastTime,0,50):16.7;lastTime=ts;
   const end=Math.min(target,Math.max(0,root.scrollHeight-window.innerHeight));
   if(Math.abs(end-y)<1||ts-started>850){
    window.scrollTo(0,end);goal=clamp(currentY()/geom.range);schedule();
    snapping=false;gesture=false;return
   }
   // Same 0.18/frame settling as official, normalized for refresh rate.
   const next=smoothing(y,end,dt,84);
   window.scrollTo(0,y+Math.sign(end-y)*Math.max(1,Math.abs(next-y)));prevY=currentY();
   goal=clamp(prevY/geom.range);schedule();snapRaf=requestAnimationFrame(step);
  };
  snapRaf=requestAnimationFrame(step);
 }
 function armSnap(){
  clearTimeout(snapTimer);
  if(gesture&&!touching&&!snapping&&geom&&currentY()>0&&currentY()<geom.range)
   snapTimer=setTimeout(settle,SNAP_IDLE_MS);
  else if(!touching&&!snapping)gesture=false;
 }
 function onScroll(){
  if(!geom)return;
  const y=currentY();
  if(Math.abs(y-lastY)<.1)return;lastY=y;lastScroll=performance.now();
  goal=clamp(y/geom.range);
  // A fast flick can bypass the whole morph; finish immediately once
  // outside the header so the value can never cover the account rows.
  if(reduced.matches||y>geom.range+32){value=goal;paint()}
  else schedule();
  pause();
  if(!snapping)armSnap();
 }
 function beginGesture(){cancelSnap();gesture=true}
 function endGesture(){touching=false;armSnap()}
 function prepareDetails(d){
  if(detailStates.has(d))return detailStates.get(d);
  const summary=d.firstElementChild;
  if(!summary||summary.tagName!=='SUMMARY')return null;
  const panel=document.createElement('div'),inner=document.createElement('div');
  panel.className='gx3-accordion-panel';inner.className='gx3-accordion-inner';
  while(summary.nextSibling)inner.append(summary.nextSibling);
  panel.append(inner);d.append(panel);
  summary.setAttribute('aria-expanded',String(d.open));
  const state={d,summary,panel,inner,animation:null,contentMotion:null};
  inner.inert=!d.open;
  detailStates.set(d,state);
  return state;
 }
 function finish(state,open,animation){
  if(animation&&state.animation!==animation)return;
  const {d,panel,inner,summary}=state;
  state.animation=null;state.contentMotion?.cancel();state.contentMotion=null;d.open=open;d.dataset.gx3Closing='false';inner.inert=!open;
  summary.setAttribute('aria-expanded',String(open));panel.style.height='';panel.style.overflow='';animation?.cancel();
 }
 function toggleDetail(d){
  const s=prepareDetails(d);if(!s)return;
  const {panel,inner,summary}=s;
  const wasClosing=d.dataset.gx3Closing==='true';
  const next=!d.open||wasClosing;
  window.GX3_PULSO?.playIn(summary);
  if(reduced.matches||!panel.animate){
   s.animation?.cancel();s.animation=null;finish(s,next);return;
  }
  // Read the currently presented height; rapid reversal continues from that
  // exact frame. Only this panel changes height; no per-frame geometry reads.
  const from=d.open?panel.getBoundingClientRect().height:0;
  const style=d.open?getComputedStyle(inner):null;
  const fromOpacity=d.open?Number(style.opacity):0;
  const fromTransform=d.open?style.transform:'translate3d(0,-5px,0)';
  s.animation?.cancel();s.animation=null;s.contentMotion?.cancel();s.contentMotion=null;
  panel.style.overflow='hidden';panel.style.height=from+'px';
  if(next){d.open=true;d.dataset.gx3Closing='false';inner.inert=false;summary.setAttribute('aria-expanded','true')}
  else{d.dataset.gx3Closing='true';inner.inert=true;summary.setAttribute('aria-expanded','false')}
  const to=next?inner.getBoundingClientRect().height:0;
  const duration=Math.round(Math.max(120,(next?260:225)*Math.min(1,Math.abs(to-from)/Math.max(1,inner.offsetHeight))));
  if(Math.abs(to-from)<1){finish(s,next);return;}
  pause(duration+80);
  const animation=panel.animate([{height:from+'px'},{height:to+'px'}],{duration,fill:'forwards',easing:next?EASE:'cubic-bezier(.4,0,.25,1)'});
  s.animation=animation;
  // Geometry is driven once by the panel; its contents use compositor-only
  // opacity/transform, so reversals continue from their presented frame.
  s.contentMotion=inner.animate([{opacity:fromOpacity,transform:fromTransform},{opacity:next?1:0,transform:next?'translate3d(0,0,0)':'translate3d(0,-5px,0)'}],
   {duration:next?duration:Math.min(160,duration),easing:EASE,fill:'forwards'});
  animation.onfinish=()=>finish(s,next,animation);
 }
 document.addEventListener('click',e=>{
  const summary=e.target.closest?.('#gx3-screen details > summary');
  if(!summary||e.defaultPrevented||e.target.closest('a,button,input,select'))return;
  e.preventDefault();toggleDetail(summary.parentElement);
  if(geom&&currentY()>0&&currentY()<geom.range){gesture=true;armSnap()}
 },true);
 document.addEventListener('toggle',e=>{
  const d=e.target;if(!d.matches?.('#gx3-screen details'))return;
  const s=prepareDetails(d);if(!s||s.animation)return;
  s.inner.inert=!d.open;s.summary.setAttribute('aria-expanded',String(d.open));
 },true);
 function bind(next){
  screen=next;if(!screen)return;
  screen.querySelectorAll('details').forEach(prepareDetails);
  const newHeader=screen.querySelector('.gx3-header'),newStage=screen.querySelector('.gx3-stage');
  if(header===newHeader&&stage===newStage)return;
  const previous=nodes.amount?.textContent?.trim();
  const priorTone=nodes.tone;
  cancelSnap();gesture=false;header=newHeader;stage=newStage;geom=null;last=-1;observer?.disconnect();
  if(!header||!stage)return;
  const amount=stage.querySelector('.gx3-anchor-value'),host=header.querySelector('.gx3-morph-host');
  if(!amount||!host)return;
  const proxy=amount.cloneNode(true);
  proxy.className='gx3-morph-value';proxy.removeAttribute('id');proxy.removeAttribute('style');proxy.setAttribute('aria-hidden','true');
  host.replaceChildren(proxy);
  let compactStatus=null;
  if(stage.dataset.positive==='true'){
   compactStatus=document.createElement('span');compactStatus.className='gx3-positive-compact';
   compactStatus.setAttribute('aria-hidden','true');compactStatus.textContent='Al día';host.append(compactStatus);
  }
  // A single visual value; keep layout/accessible source intact.
  amount.style.opacity='0';
  nodes={owner:header.querySelector('.gx3-owner'),compact:header.querySelector('.gx3-compact-label'),
   compactStatus,copy:header.querySelector('.gx3-header-copy'),cover:header.querySelector('.gx3-head-cover'),amount,proxy,
   title:header.querySelector('.gx3-pay-label')||stage.querySelector('h1:not(.gx3-anchor-value)'),due:stage.querySelector('.gx3-due'),tone:screen.dataset.tone,
   digits:amount.querySelector('strong'),currency:proxy.querySelector('small')};
  lastY=currentY();measure();observer=typeof ResizeObserver==='function'?new ResizeObserver(queueMeasure):null;
  observer?.observe(stage);observer?.observe(header);
  // Final cents are available instantly to AT and to the payment controller.
  // An independent visual leaf transitions only when the scope changes.
  if(compactStatus&&previous!==amount.textContent.trim()&&!reduced.matches){
   proxy.querySelector('.gx3-positive-phrase')?.animate?.([{opacity:.35,transform:'translate3d(0,6px,0) scale(.985)'},{opacity:1,transform:'none'}],{duration:320,easing:EASE});
   window.GX3_PULSO?.playIn(stage.querySelector('.gx3-due'));
  }
  if(!compactStatus&&previous&&previous!==amount.textContent.trim()&&!reduced.matches){
   const leaf=proxy.querySelector('strong')||proxy;
   if(leaf!==proxy)leaf.animate?.([{opacity:.46,transform:'translate3d(0,5px,0) scale(.985)'},{opacity:1,transform:'none'}],{duration:225,easing:EASE});
   else proxy.animate?.([{opacity:.5},{opacity:1}],{duration:220,easing:EASE});
   window.GX3_PULSO?.playIn(stage.querySelector('.gx3-due'));
  }
  if(priorTone&&priorTone!==nodes.tone){
   const status=screen.querySelector('.gx3-step-tracker [data-step="current"],.gx3-step-tracker [data-step="done"]');
   window.GX3_PULSO?.playIn(status);
   if(geom&&currentY()>0&&currentY()<geom.range&&!modalOpen()){gesture=true;armSnap()}
  }
 }
 function swapSheet(){cancelSnap();gesture=false}
 function enterSheet(kind,swapped){
  swapSheet();
  if(reduced.matches)return;
  const sheet=document.querySelector(kind==='proof'?'#payment-modal':'#bank-modal');
  const tabs=sheet?.querySelector('.gx3-sheet-tabs'),indicator=tabs?.querySelector('.gx3-tab-indicator');
  const amount=sheet?.querySelector('.gx3-sheet-amount');
  if(swapped&&indicator?.animate){
   const left='translate3d(0,0,0)',right='translate3d(calc(100% + 4px),0,0)';
   indicator.animate([{transform:kind==='proof'?left:right},{transform:kind==='proof'?right:left}],{duration:275,easing:EASE});
  }
  amount?.animate?.([{opacity:.35,transform:'translate3d(0,5px,0) scale(.98)'},{opacity:1,transform:'none'}],{duration:250,easing:EASE});
 }
 const zooms=new WeakMap();
 function zoomImage(image,before){
  if(!image||!before?.width||!before.height||reduced.matches)return;
  zooms.get(image)?.cancel();
  const after=image.getBoundingClientRect();if(!after.width||!after.height)return;
  // Express the old rectangle in the new rectangle's coordinate space.
  const scale=Math.min(before.width/after.width,before.height/after.height);
  const x=before.left+before.width/2-after.left-after.width/2,y=before.top+before.height/2-after.top-after.height/2;
  const a=image.animate?.([{transform:'translate3d('+x+'px,'+y+'px,0) scale('+scale+')'},{transform:'none'}],{duration:260,easing:EASE});
  if(a)zooms.set(image,a);
 }
 window.GX3_MOTION={bind,swapSheet,enterSheet,zoomImage,progress:()=>value,range:()=>geom?.range||0};
 window.addEventListener('scroll',onScroll,{passive:true});
 window.addEventListener('touchstart',()=>{beginGesture();touching=true},{passive:true});
 window.addEventListener('touchend',endGesture,{passive:true});
 window.addEventListener('touchcancel',endGesture,{passive:true});
 window.addEventListener('wheel',beginGesture,{passive:true});
 window.addEventListener('pointerdown',e=>{if(e.pointerType!=='touch'){cancelSnap();gesture=false}},{passive:true});
 window.addEventListener('keydown',e=>{
  if(['ArrowUp','ArrowDown','PageUp','PageDown','Home','End',' '].includes(e.key)&&!e.target.closest?.('input,select,textarea,button,a,summary'))beginGesture()
 });
 width=root.clientWidth;
 window.addEventListener('resize',()=>{
  // Safari chrome height is not a gesture. Never arm settling on resize;
  // a genuine scroll's already armed timer is safe to retain.
  const w=root.clientWidth;if(w!==width){width=w;cancelSnap();gesture=false;queueMeasure()}
 },{passive:true});
 reduced.addEventListener('change',()=>{cancelSnap();gesture=false;value=goal;last=-1;paint()});
 document.addEventListener('visibilitychange',()=>{if(document.hidden){cancelSnap();gesture=false;if(raf)cancelAnimationFrame(raf);raf=0;lastTick=0;value=goal;paint()}else{goal=geom?clamp(currentY()/geom.range):0;value=goal;last=-1;paint()}});
 document.fonts?.ready.then(queueMeasure);
 const existing=document.querySelector('#gx3-screen');if(existing)bind(existing);
})();
