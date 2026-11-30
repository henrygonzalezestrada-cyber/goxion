import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {stripTypeScriptTypes} from 'node:module';
import {createHmac,webcrypto} from 'node:crypto';
import vm from 'node:vm';
import * as policy from '../supabase/functions/push-cliente/policy.mjs';
import * as mission from '../supabase/functions/push-cliente/mission.mjs';
const cid='11111111-1111-4111-8111-111111111111',deviceId='22222222-2222-4222-8222-222222222222',other='33333333-3333-4333-8333-333333333333',key='fixture-only-secret';
function sign(id=cid){const p=Buffer.from(JSON.stringify({role:'goxion_client',cliente_id:id,exp:Math.floor(Date.now()/1000)+600})).toString('base64url');return p+'.'+createHmac('sha256',key).update(p).digest('base64url')}
test('receipt bound to account, device, exact round and expiry; cannot act as client session',async()=>{
 const round={version:10,cycle:5},receipt=await mission.signTest(key,cid,deviceId,round,1000000);
 assert.equal(await mission.verifyTest(key,receipt,cid,deviceId,round,1000000),true);
 assert.equal(await mission.verifyTest(key,receipt,other,deviceId,round,1000000),false);
 assert.equal(await mission.verifyTest(key,receipt,cid,other,round,1000000),false);
 assert.equal(await mission.verifyTest(key,receipt,cid,deviceId,{version:11,cycle:5},1000000),false);
 assert.equal(await mission.verifyTest(key,receipt,cid,deviceId,round,1000000+8*86400000),false);
 assert.equal(await mission.verifyTest(key,receipt+'x',cid,deviceId,round,1000000),false);
 assert.equal(await policy.signed(receipt,key),null);
});
function fixture(){
 const writes=[],rpcCalls=[],opts={eligible:true,officialEligible:false,officialRound:false,dispatchEnabled:true,active:false,provider:201,round:true,version:10,testAllowed:true,renewed:true},seen=new Set();
 const now=()=>new Date(Date.now()+3600000).toISOString(),response=data=>({data,error:null});
 const device=()=>({id:deviceId,cliente_id:cid,expires_at:now(),categories:policy.DEFAULT_CATEGORIES,endpoint:'https://fcm.googleapis.com/test',p256dh:'test',auth_key:'test'});
 const sb={rpc:async(name,args={})=>{rpcCalls.push({name,args});return response(
 name==='goxion_push_channel_eligible'?(args.p_channel==='pilot'?opts.eligible:opts.officialEligible):
 name==='goxion_push_dispatch_enabled'?opts.dispatchEnabled:
 name==='goxion_push_key_config'?[{public_key:'fixture',private_key:'fixture'}]:
 name==='goxion_push_register_channel'?(opts.active=true,deviceId):
 name==='goxion_push_renew_official'?opts.renewed:
 name==='goxion_push_campaign_state'?(opts.officialRound&&args.p_cliente_id===cid?{active:true,version:opts.version,cycle:5,campaignId:'notificaciones-nov2026'}:null):
 name==='goxion_push_campaign_mark'?(()=>{const k='official:'+args.p_version+':'+args.p_index;if(seen.has(k))return false;seen.add(k);writes.push(args);return true})():
 name==='goxion_push_take_test'?(opts.active&&opts.testAllowed&&args.p_cliente_id===cid&&args.p_device===deviceId?[device()]:[]):
 name==='goxion_push_consume_ticket'?args.p_ticket==='valid-ticket':
 name==='goxion_push_claim'?[]:null)},from(table){
  let filters={},up=null,row=null;
  const results=()=>{if(table==='goxion_push_devices')return opts.active&&filters.cliente_id===cid&&(!filters.id||filters.id===deviceId)?[device()]:[];return []};
  const q={eq:(k,v)=>{filters[k]=v;return q},gt:()=>q,or:()=>q,limit:()=>q,update:v=>{up=v;return q},select:()=>{if(table==='cliente_misiones_progreso'&&row){const k=row.cliente_id+':'+row.misiones_version+':'+row.mision_index;if(seen.has(k))return Promise.resolve(response([]));seen.add(k);writes.push(row);return Promise.resolve(response([row]))}return q},upsert:r=>{row=r;return q},delete:()=>{opts.active=false;return q},then:r=>r(response(results())),maybeSingle:async()=>table==='gamificacion'?response(opts.round&&filters.cliente_id===cid?{misiones_activas:true,descuento:20,tareas:mission.PILOT_TASKS,misiones_version:opts.version,cupon_ciclo:5,cupon_reclamado_ciclo:4}:null):response(results()[0]||null)};
  return q
 }};
 let handler;
 const code=readFileSync('supabase/functions/push-cliente/index.ts','utf8').replace(/^import[^\n]*\n/gm,'');
 vm.runInNewContext(stripTypeScriptTypes(code),{...policy,...mission,crypto:webcrypto,TextEncoder,TextDecoder,Request,Response,AbortSignal,Date,console,createClient:()=>sb,webpush:{generateRequestDetails:()=>({endpoint:'https://fcm.googleapis.com/test',headers:{},body:''})},fetch:async()=>new Response(null,{status:opts.provider}),Deno:{serve:f=>handler=f,env:{get:k=>k==='SUPABASE_URL'?'https://hmpevcwodcgbkviarfic.supabase.co':key}}});
 const call=async(accion,datos={},token=sign(),canal,dispatchTicket)=>{const r=await handler(new Request('https://fixture.invalid',{method:'POST',headers:{'x-client-token':token,...(dispatchTicket?{'x-gx-dispatch':dispatchTicket}:{})},body:JSON.stringify({accion,datos,...(canal?{canal}:{})})}));return{status:r.status,body:await r.json()}};
 return {opts,writes,call,rpcCalls}
}
test('active registered device credits only activation; successful test receipt gates honest yes/no feedback',async()=>{
 const f=fixture();
 assert.equal((await f.call('elegibilidad',{},'')).status,401);
 assert.equal((await f.call('elegibilidad')).body.missionChanged,false);
 assert.equal(f.writes.length,0);
 f.opts.active=true;
 assert.equal((await f.call('elegibilidad')).body.missionChanged,true);
 assert.equal(f.writes[0].origen,'push_activacion');assert.equal(f.writes.length,1);
 assert.equal((await f.call('elegibilidad')).body.missionChanged,false);
 assert.equal((await f.call('feedback',{deviceId,answer:'yes',receipt:'fake'})).status,409);
 f.opts.provider=503;assert.equal((await f.call('probar',{deviceId})).status,502);
 f.opts.provider=201;const r=await f.call('probar',{deviceId});assert.equal(r.status,200);assert(r.body.receipt);
 for(const datos of [{deviceId:other,answer:'yes',receipt:r.body.receipt},{deviceId,answer:'invalid',receipt:r.body.receipt}])assert.equal((await f.call('feedback',datos)).status,409);
 assert.equal((await f.call('feedback',{deviceId,answer:'yes',receipt:r.body.receipt},sign(other))).status,409);
 f.opts.version=11;assert.equal((await f.call('feedback',{deviceId,answer:'yes',receipt:r.body.receipt})).status,409);f.opts.version=10;
 f.opts.eligible=false;assert.equal((await f.call('feedback',{deviceId,answer:'no',receipt:r.body.receipt})).status,403);f.opts.eligible=true;
 f.opts.active=false;assert.equal((await f.call('feedback',{deviceId,answer:'no',receipt:r.body.receipt})).status,409);f.opts.active=true;
 assert.equal((await f.call('feedback',{deviceId,answer:'no',receipt:r.body.receipt})).status,200);
 assert.equal(f.writes.length,2);assert.equal(f.writes[1].origen,'push_feedback_no');
 assert.equal((await f.call('feedback',{deviceId,answer:'yes',receipt:r.body.receipt})).status,200);assert.equal(f.writes.length,2);
});
test('non-pilot eligible clients retain push but cannot accrue reserved missions',async()=>{
 const f=fixture();f.opts.round=false;f.opts.active=true;
 assert.equal((await f.call('elegibilidad')).body.missionChanged,undefined);
 assert.equal((await f.call('probar',{deviceId})).body.receipt,undefined);
 assert.equal(f.writes.length,0);
});

test('official gate fails closed, does not credit pilot reward, and honors emergency pause',async()=>{
 const f=fixture();
 assert.equal((await f.call('elegibilidad',{},sign(),'official')).body.eligible,false);
 assert.equal((await f.call('config',{},sign(),'official')).status,403);
 assert.equal((await f.call('config',{},sign(),'unexpected')).status,400);
 f.opts.officialEligible=true;f.opts.active=true;
 const r=await f.call('elegibilidad',{},sign(),'official');
 assert.equal(r.body.eligible,true);assert.equal(r.body.missionChanged,undefined);assert.equal(f.writes.length,0);
 assert.equal((await f.call('feedback',{deviceId,answer:'yes',receipt:'fixture'},sign(),'official')).status,409);
 assert.equal((await f.call('estado',{deviceId},sign(),'official')).body.active,false);
 f.opts.dispatchEnabled=false;
 assert.equal((await f.call('probar',{deviceId},sign(),'official')).status,503);
 assert.equal((await f.call('dispatch',{},'',undefined,'invalid')).status,401);
 const paused=await f.call('dispatch',{},'',undefined,'valid-ticket');
 assert.equal(paused.body.paused,true);assert(!f.rpcCalls.some(x=>x.name==='goxion_push_claim'));
 f.opts.dispatchEnabled=true;f.opts.testAllowed=false;
 assert.equal((await f.call('probar',{deviceId},sign(),'official')).status,429);
 assert(f.rpcCalls.some(x=>x.name==='goxion_push_take_test'&&x.args.p_channel==='official'));
});

test('official round uses campaign-scoped receipt and private marks; yes and no both qualify',async()=>{
 for(const answer of ['yes','no']){
  const f=fixture();Object.assign(f.opts,{officialEligible:true,officialRound:true,active:true});
  const e=await f.call('elegibilidad',{},sign(),'official');assert.equal(e.body.missionChanged,true);
  assert.equal(f.writes[0].p_origin,'push_activacion');assert.equal(f.writes[0].p_campaign,'notificaciones-nov2026');
  const pilot=await f.call('probar',{deviceId},sign(),'pilot');
  assert.equal((await f.call('feedback',{deviceId,answer,receipt:pilot.body.receipt},sign(),'official')).status,409);
  const receipt=(await f.call('probar',{deviceId},sign(),'official')).body.receipt;assert(receipt);
  assert.equal((await f.call('feedback',{deviceId,answer,receipt},sign(other),'official')).status,409);
  assert.equal((await f.call('feedback',{deviceId,answer,receipt},sign(),'official')).status,200);
  assert.equal(f.writes.length,2);assert.equal(f.writes[1].p_device,deviceId);
  assert.equal(f.writes[1].p_origin,answer==='yes'?'push_feedback_si':'push_feedback_no');
  assert.equal((await f.call('feedback',{deviceId,answer,receipt},sign(),'official')).body.missionChanged,false);
  assert.equal(f.writes.length,2);
  f.opts.officialRound=false;assert.equal((await f.call('feedback',{deviceId,answer,receipt},sign(),'official')).status,409);
 }
});
