import assert from "node:assert/strict";
import { normalizarDivisas, consultarDivisas, actualizarDivisas, URL_DIVISAS } from "../docs/backend/legal-v2-official/finanzas-divisas.mjs";
const now=new Date();
const date=now.toISOString().slice(0,10);
const rows=[{date,base:"MXN",quote:"TRY",rate:2.5},{date,base:"MXN",quote:"INR",rate:5},{date,base:"MXN",quote:"ARS",rate:100}];
const valid=normalizarDivisas(rows,now);
assert.deepEqual(valid.map(x=>x.tipo_cambio_mxn),[0.4,0.2,0.01]);
assert.equal(normalizarDivisas([...rows,rows[0]],now).length,2);
assert.equal(normalizarDivisas([{...rows[0],date:"2000-01-01"},{...rows[1],rate:0},{...rows[2],base:"USD"}],now).length,0);
assert.equal(normalizarDivisas([{...rows[0],rate:"2.5"},{...rows[1],rate:Infinity},{...rows[2],date:"9999-01-01"}],now).length,0);
assert.equal(normalizarDivisas([rows[0]],now).length,1);
let network=0,writes=0;
const fetcher=async (url,options)=>{
  assert.equal(url,URL_DIVISAS);assert.equal(options.method,"GET");assert.equal(options.body,undefined);
  assert.equal(options.headers.Authorization,undefined);assert.equal(options.redirect,"error");
  network++;return {ok:true,json:async()=>rows};
};
assert.deepEqual(await consultarDivisas(fetcher,now),valid);
await assert.rejects(consultarDivisas(async()=>({ok:false}),now),/FX_HTTP/);
const backup={ok:true,tasas:valid,cache_usable:false};
const rpcFor=(prior,save={ok:true,tasas:valid,cache_usable:true,guardadas:3})=>({rpc:async (name,args)=>{
 if(name==="goxion_finanzas_leer_divisas_v1")return {data:prior,error:null};
 assert.equal(name,"goxion_finanzas_guardar_divisas_v1");assert(args.p_cotizaciones.length);writes++;
 return {data:save,error:null};
}});
const cache=await actualizarDivisas(rpcFor({...backup,cache_usable:true}),()=>{throw Error("no network");});
assert.equal(cache.estado,"cache");assert.equal(writes,0);
const result=await actualizarDivisas(rpcFor(backup),fetcher);
assert.equal(result.estado,"actualizado");assert.equal(writes,1);
const failed=await actualizarDivisas(rpcFor(backup),async()=>{throw Error("offline");});
assert.equal(failed.estado,"respaldo");assert.deepEqual(failed.tasas,valid);assert.equal(writes,1);
const empty=await actualizarDivisas(rpcFor({ok:true,tasas:[],cache_usable:false}),async()=>{throw Error("offline");});
assert.equal(empty.estado,"sin_datos");assert.equal(writes,1);
const partial=await actualizarDivisas(rpcFor(backup,{...backup,guardadas:1}),async()=>({ok:true,json:async()=>[rows[0]]}));
assert.equal(partial.estado,"parcial");assert.equal(writes,2);
console.log("K6.2 FX · inversión MXN, cache, datos inválidos, parcial y respaldo PASS");
if(process.argv.includes("--live")){
 const rates=await consultarDivisas();
 assert.deepEqual(rates.map(x=>x.moneda),["TRY","INR","ARS"]);
 console.log("K6.2 FX · proveedor real:",rates.map(x=>x.moneda+" "+x.fecha_fuente).join(", "));
}
