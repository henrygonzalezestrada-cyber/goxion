import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';
const read=path=>readFileSync(new URL('../'+path,import.meta.url),'utf8');
const fixture='https://fixture.supabase.co';
function setup({path='/goxion/ayuda.html',flag=true,qa=false,mismatch=false,error=false,status=200,data={ok:true,alertas:{activa:true,plataforma:'Vix Premium',falla:'intermitencias',mensaje:'no copiar'}}}={}){
 const calls=[];
 const window={GOXION_QA_ISOLATED:qa,GOXION_DATA:{supportIssues:{ViX:[],Netflix:[]}},GOXION_CORE:{
  SUPABASE_ORIGIN:fixture,endpoint:slug=>fixture+'/functions/v1/'+(mismatch?'goxy-support-pilot':slug)
 }};
 const ctx=vm.createContext({window,location:{pathname:path},document:{documentElement:{hasAttribute:n=>flag&&n==='data-gx-goxy-incidents'}},
  fetch:async(url,options)=>{calls.push({url,...options});if(error)throw Error('Network');return {ok:status===200,json:async()=>data};}
 });
 for(const name of ['goxy-support-knowledge','goxy-incidents'])vm.runInContext(read('preview/goxion-ai/'+name+'.js'),ctx);
 return {inc:window.GOXY_INCIDENTS,calls};
}
test('official uses the current public notice without credentials, user text or private fields',async()=>{
 const {inc,calls}=setup();
 const state=await inc.readOfficial();
 assert.deepEqual(JSON.parse(JSON.stringify(state)),{ok:true,active:true,platform:'Vix Premium',intermittent:true});
 assert.equal(calls.length,1);
 const [req]=calls;
 assert.equal(req.url,fixture+'/functions/v1/mi-espacio');
 assert.deepEqual(JSON.parse(req.body),{modo:'publico'});
 assert.deepEqual(Object.keys(req.headers),['Content-Type']);
 assert.equal(req.credentials,'omit');
 assert.equal(req.cache,'no-store');
 assert.match(inc.reply(state,inc.request('ViX me pide iniciar sesión'),'ViX me pide iniciar sesión').answer,/podría ser distinto/);
});
test('notice removed vs unavailable contract, and no false reports on general source failure',async()=>{
 for(const alertas of [null,{activa:false}]){
  const {inc}=setup({data:{ok:true,alertas}});
  assert.equal((await inc.readOfficial()).active,false);
 }
 for(const options of [{data:{ok:true}},{status:503},{error:true},{data:{ok:true,cliente:{},alertas:null}},{data:{ok:true,alertas:{activa:true}}}]){
  const {inc}=setup(options),state=await inc.readOfficial();
  assert.equal(state.ok,false);
  assert.match(inc.reply(state,inc.request('¿Hay alguna incidencia general?'),'').answer,/no puedo verificar/);
  assert.equal(inc.reply(state,inc.request('ViX no funciona'),'ViX no funciona'),null);
 }
});
test('no request outside exact opted-in route, on QA, mismatch or abort',async()=>{
 for(const options of [{flag:false},{qa:true},{mismatch:true},{path:'/goxion/ayuda-espejo-feed-v2.html'},{path:'/goxion/ayuda-aceptacion-v2.html'},{path:'/otra/ayuda.html'}]){
  const {inc,calls}=setup(options);
  assert.equal((await inc.readOfficial()).ok,false);
  assert.equal(calls.length,0);
 }
 const {inc,calls}=setup();const ac=new AbortController();ac.abort();
 assert.equal((await inc.readOfficial(ac.signal)).ok,false);
 assert.equal(calls.length,0);
});
test('only oficial opts in, with fresh controller and adapter and unchanged pilot vision loader',()=>{
 assert.match(read('ayuda.html'),/data-gx-goxy-incidents/);
 for(const other of ['ayuda-espejo-feed-v2.html','ayuda-aceptacion-v2.html'])
  assert.doesNotMatch(read(other),/data-gx-goxy-incidents/);
 for(const name of ['goxy-incidents','mascota'])
  assert.match(read('ayuda.html'),new RegExp(name+'\\.js\\?v=official-incidents-'));
 assert.match(read('ayuda.html'),/goxy-vision-client\.js\?v=support-h2-pilot-20261126/);
});
