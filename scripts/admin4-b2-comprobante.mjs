// Node 24. Transporte simulado, fuera de red.
import {stripTypeScriptTypes} from "node:module";
import {readFileSync} from "node:fs";
import assert from "node:assert/strict";
const source=readFileSync("docs/backend/legal-v2-official/notificar-goxion.ts","utf8");
const id=crypto.randomUUID(),cliente=crypto.randomUUID(),events=[];
let handler;
const db={
 rpc(n,args){
   events.push(n);
   if(n==="goxion_comprobante_mensual_iniciar_v1")return {data:{id,ok:true}};
   assert.equal(n,"goxion_comprobante_mensual_resolver_v1");
   assert.equal(args.p_ref,"privado:"+id);assert.equal(args.p_estado,"confirmado");
   return {data:{ok:true}};
 },
 storage:{from(bucket){
  assert.equal(bucket,"goxion-mensual-privado");
  return {upload(path,bytes,params){
   assert.ok(path.startsWith(cliente+"/"+id+"/"));assert.equal(params.upsert,false);
   assert.equal(params.contentType,"image/png");events.push("archivo");return {error:null};
  }};
 }}
};
const runtime={env:{get:key=>key==="GOXION_COMPROBANTE_PRIVADO"?"1":key.endsWith("_WEBHOOK")?undefined:"qa"},serve:fn=>handler=fn};
new Function("Deno","createClient","fetch",stripTypeScriptTypes(source.replace(/^import .*$/m,"")))(runtime,()=>db,async url=>{
 assert.equal(url,"qa/functions/v1/mi-espacio");return Response.json({ok:true,cliente:{id:cliente}});
});
const form=new FormData();
form.append("categoria","pagos");
form.append("file",new File([Uint8Array.from([137,80,78,71,13,10,26,10,0,0])],"prueba.png"));
const response=await handler(new Request("https://qa.invalid",{method:"POST",headers:{"X-Client-Token":"test"},body:form}));
assert.equal(response.status,200);
assert.deepEqual(events,["goxion_comprobante_mensual_iniciar_v1","archivo","goxion_comprobante_mensual_resolver_v1"]);
console.log("Recepción privada sin webhook. OK");
