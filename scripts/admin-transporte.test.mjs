import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {test} from 'node:test';
import {runInNewContext} from 'node:vm';

const panel=readFileSync('panel-admin/app.js','utf8');
const source=panel.slice(panel.indexOf('async function bn('),panel.indexOf('var ae=',panel.indexOf('async function bn(')));

function transport(fetch){
 let timer,cleared=false;
 const request=runInNewContext(source+'\nbn',{
  fetch,AbortController,Ns:'https://panel.test',hn:()=>'sesion-de-prueba',
  setTimeout(fn,ms){assert.equal(ms,25000);timer=fn;return 1;},
  clearTimeout(id){assert.equal(id,1);cleared=true;}
 });
 return {request,expire:()=>timer(),cleared:()=>cleared};
}

test('el límite de espera abarca la lectura del cuerpo después de recibir las cabeceras',async()=>{
 let reading;
 const started=new Promise(resolve=>{reading=resolve});
 const api=transport(async(_url,{signal})=>({status:200,ok:true,text(){
  reading();
  return new Promise((_resolve,reject)=>signal.addEventListener('abort',()=>reject(signal.reason),{once:true}));
 }}));
 const pending=api.request('acciones-financieras',{});
 await started;
 assert.equal(api.cleared(),false);
 api.expire();
 await assert.rejects(pending,{code:'ADMIN_TIMEOUT'});
 assert.equal(api.cleared(),true);
});

test('cancelar una consulta conserva la cancelación del operador',async()=>{
 const owner=new AbortController();
 const api=transport((_url,{signal})=>new Promise((_resolve,reject)=>{
  signal.addEventListener('abort',()=>reject(signal.reason),{once:true});
 }));
 const pending=api.request('admin-datos',{}, {signal:owner.signal});
 owner.abort();
 await assert.rejects(pending,{name:'AbortError'});
 assert.equal(api.cleared(),true);
});

test('conserva las respuestas y códigos del motor y exige confirmación válida',async()=>{
 for(const [response,expected] of [
  [new Response('<html/>'),{status:200,message:'El servidor no confirmó la operación.'}],
  [new Response('{}',{status:401}),{status:401}],
  [Response.json({ok:false,codigo:'FIN_MORA_DESACTUALIZADA',error:'Revisa la mora.'},{status:409}),{status:409,code:'FIN_MORA_DESACTUALIZADA'}]
 ]){
  const api=transport(()=>response);
  await assert.rejects(api.request('acciones-financieras',{}),expected);
  assert.equal(api.cleared(),true);
 }
 const api=transport((_url,{headers})=>{
  assert.equal(headers['X-Admin-Token'],'sesion-de-prueba');
  return Response.json({ok:true,resultado:{ok:true}});
 });
 assert.equal((await api.request('acciones-financieras',{})).resultado.ok,true);
});
