import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createHmac,webcrypto} from 'node:crypto';
import {stripTypeScriptTypes} from 'node:module';
import vm from 'node:vm';
const VERSION='nov2026-mi-espacio-lanzamiento-k5',key='synthetic-secret';
const A='11111111-1111-4111-8111-111111111111', B='22222222-2222-4222-8222-222222222222';
function token(cid){const p=Buffer.from(JSON.stringify({role:'goxion_client',cliente_id:cid,exp:Date.now()/1000+100})).toString('base64url');return p+'.'+createHmac('sha256',key).update(p).digest('base64url')}
test('K5 receipt is account-bound, fixed edition, idempotent, with no other writes',async()=>{
 const receipts=new Set();let writes=0,handler;
 const ok=data=>({data,error:null});
 const sb={rpc:async()=>ok({}),from(table){let where={};const q={select:()=>q,eq:(k,v)=>{where[k]=v;return q},maybeSingle:async()=>table==='clientes'?ok({estado:'pagado'}):ok(receipts.has(where.cliente_id+':'+where.version)?{completed_at:'now'}:null),upsert:async row=>{assert.equal(table,'goxion_release_seen');const k=row.cliente_id+':'+row.version;if(!receipts.has(k))writes++;receipts.add(k);return ok(null)}};return q}};
 vm.runInNewContext(stripTypeScriptTypes(readFileSync('docs/backend/legal-v2-official/mi-espacio.ts','utf8').replace(/^import[^\n]*\n/gm,'')),{createClient:()=>sb,Deno:{env:{get:k=>k==='SUPABASE_URL'?'https://fixture.invalid':key},serve:f=>handler=f},crypto:webcrypto,TextEncoder,TextDecoder,Request,Response,atob,btoa,console});
 const call=async(modo,cid,body={})=>{const r=await handler(new Request('https://fixture.invalid',{method:'POST',headers:{'X-Client-Token':cid?token(cid):''},body:JSON.stringify({modo,version:VERSION,...body})}));return {status:r.status,result:await r.json()}};
 assert.equal((await call('novedades_estado',null)).status,401);
 assert.equal((await call('novedades_estado',A)).result.vista,false);
 assert.equal((await call('novedades_vista',A,{version:'unknown'})).status,400);
 assert.equal((await call('novedades_vista',A,{cliente_id:B})).result.vista,true);
 assert.equal((await call('novedades_vista',A)).result.vista,true);
 assert.equal((await call('novedades_estado',A)).result.vista,true);
 assert.equal((await call('novedades_estado',B)).result.vista,false);
 assert.equal(writes,1);
});
