import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import {readFileSync} from 'node:fs';
const read=p=>readFileSync(p,'utf8');
function storage(initial={}){const map=new Map(Object.entries(initial));return {getItem:k=>map.get(k)??null,setItem:(k,v)=>map.set(k,String(v)),removeItem:k=>map.delete(k)}}
const wait=()=>new Promise(r=>setImmediate(r));
function base(path='/ayuda.html'){
 const events={},docEvents={},localStorage=storage({'token':'signed-fixture'}),sessionStorage=storage();
 const document={body:{classList:{contains:()=>false}},readyState:'loading',hidden:false,documentElement:{getAttribute:()=>path.includes('espejo')?'pilot':'enabled'},getElementById:()=>null,querySelector:()=>null,addEventListener:(e,f)=>docEvents[e]=f};
 const window={GOXION_V2_CLIENT_ID:'client-A',GOXION_CORE:{STORAGE:{CLIENT_TOKEN:'token'},endpoint:n=>'https://fixture.invalid/'+n},addEventListener:(e,f)=>(events[e]??=[]).push(f),dispatchEvent:e=>{for(const f of events[e.type]||[])f(e)},getCurrentClientKey:()=> 'fixture',globalClientesData:{fixture:{}},GOXION_LEGAL_V2:{getQueueStatus:()=>({estado:'aceptado'}),getAccessState:()=>({})}};
 const ctx={window,document,localStorage,sessionStorage,location:new URL('https://fixture.invalid'+path),URL,URLSearchParams,Event,Date,console,clearTimeout:()=>{},setTimeout:()=>1,cancelAnimationFrame:()=>{},matchMedia:()=>({matches:false}),navigator:{userAgent:'fixture',platform:'Linux'},isSecureContext:true};
 return {ctx,window,document,localStorage,emit:e=>window.dispatchEvent(new Event(e)),events};
}
test('official rejects v2 pilot-only legacy response, accepts expressly official gate, preserves same-account opt-in during pause and fetch failure',async()=>{
 const f=base(),calls=[],saved='goxion_push_official_device';let gate={ok:true,eligible:true},unsubscribed=0,error=false;
 f.ctx.navigator.serviceWorker={getRegistration:async()=>({pushManager:{getSubscription:async()=>({unsubscribe:async()=>{unsubscribed++;return true}})}})};
 f.ctx.fetch=async(_url,options)=>{const req=JSON.parse(options.body);calls.push(req);assert.equal(req.canal,'official');if(error)throw Error('offline');return {ok:true,json:async()=>gate}};
 f.localStorage.setItem(saved,JSON.stringify({id:'device-A',account:'client-A'}));
 vm.runInNewContext(read('assets/js/ayuda/24-push-piloto.js'),f.ctx);
 f.emit('goxion:client-ready');await wait();
 assert.equal(f.window.GOXION_PUSH_K3.canInvite(),false);
 assert.equal(JSON.parse(f.localStorage.getItem(saved)).id,'device-A');
 assert.equal(calls.length,1);assert.equal(unsubscribed,0);
 gate={ok:true,eligible:true,channel:'official'};f.emit('goxion:client-ready');await wait();
 assert.equal(f.window.GOXION_PUSH_K3.canInvite(),true);
 gate={ok:true,eligible:false,channel:'official'};f.emit('goxion:client-ready');await wait();
 assert.equal(f.window.GOXION_PUSH_K3.canInvite(),false);
 assert.equal(JSON.parse(f.localStorage.getItem(saved)).id,'device-A');
 error=true;f.emit('goxion:client-ready');await wait();
 assert.equal(f.window.GOXION_PUSH_K3.canInvite(),false);assert.equal(unsubscribed,0);
 assert(!calls.some(x=>x.accion==='desactivar'));
});
test('Novedades K5 waits for explicit readiness, preserves v1 receipt while closed, restores K5 after pause and checks account receipt',async()=>{
 const f=base(),requests=[];let ready=false,seen=false;
 const v1='nov2026-mi-espacio-lanzamiento-v1',k5='nov2026-mi-espacio-lanzamiento-k5';
 f.localStorage.setItem('gx-release-seen:'+v1+':fixture','1');
 f.window.GOXION_PUSH_K3={canInvite:()=>ready};
 f.ctx.fetch=async(_url,options)=>{const req=JSON.parse(options.body);requests.push(req);return {ok:true,json:async()=>({ok:true,version:k5,vista:seen})}};
 vm.runInNewContext(read('preview/mi-espacio-v2/release-announcement-k3.js'),f.ctx);
 const api=f.window.GOXION_RELEASE_202610;
 assert.equal(api.version,v1);assert.equal(api.handoffStatus(),'skip');assert.equal(requests.length,0);
 ready=true;f.emit('goxion:push-k3-feedback');assert.equal(api.version,k5);assert.equal(api.handoffStatus(),'waiting');await wait();
 assert.equal(api.handoffStatus(),'ready');assert.deepEqual(requests.map(x=>x.modo),['novedades_estado']);
 ready=false;f.emit('goxion:push-k3-feedback');assert.equal(api.version,v1);assert.equal(api.handoffStatus(),'skip');
 seen=true;ready=true;f.emit('goxion:push-k3-feedback');await wait();
 assert.equal(api.version,k5);assert.equal(api.handoffStatus(),'skip');assert.equal(requests.filter(x=>x.modo==='novedades_vista').length,0);
});
test('official and pilot load the same push and Novedades owners; no official channel can rely on legacy response',()=>{
 const a=read('ayuda.html'),b=read('ayuda-espejo-feed-v2.html');
 for(const name of ['24-push-piloto.js','release-announcement-k3.js','official-feed-runtime-k3.js','04-client-notifications-realtime-k3.js']){
  const line=x=>x.split('\n').filter(l=>l.includes(name));
  assert.equal(line(a).length,1);assert.deepEqual(line(a),line(b));
 }
 assert.match(read('supabase/functions/push-cliente/index.ts'),/action==="elegibilidad"\)return reply\(\{ok:true,eligible,channel,/);
});
