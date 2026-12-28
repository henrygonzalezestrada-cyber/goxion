import {stripTypeScriptTypes} from 'node:module';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const src=readFileSync('docs/backend/legal-v2-official/notificar-goxion.ts','utf8');
const handlerSource=stripTypeScriptTypes(src.replace(/^import .*$/m,''));
let handler,events=[],saved=false;
const chain={select(){return this},eq(){return this},gte(){return {count:0}},insert(){return {}},update({entrega}){events.push(entrega);return this}};
const db={from(){return chain},rpc(name){assert.equal(name,'goxion_recibir_pedido_v1');events.push("db");let data=!saved;saved=true;return {data}}};
for(const qa of [false,true]){
events=[];saved=false;
const deno={env:{get:k=>qa&&k==='SUPABASE_URL'?'https://nsvybyvvdpdgbgtvydfb.supabase.co':'test'},serve(fn){handler=fn}};
new Function("Deno","createClient","fetch",handlerSource)(deno,()=>db,async()=>{events.push("discord");throw Error('offline')});
for(let i=0;i<2;i++){
 const result=await handler(new Request('https://test.invalid/',{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify({categoria:'pedidos',referencia:'cart:test',mensaje:'Prueba invitado'})}));
 const data=await result.json();
 assert.equal(data.ok,true);
 assert.equal(Boolean(data.duplicate),i===1);
}
assert.deepEqual(events,qa?['db','enviada','db']:['db','discord','fallida','db']);
}
