import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const block=JSON.parse(readFileSync('docs/edge/admin-revision-mensual-adaptativa-v1.json','utf8')).contenido;
const run=new (Object.getPrototypeOf(async function(){}).constructor)('action','data','sb','json','operationId',block);
const uid=n=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
const calls=[];
const sb={rpc:async (name,args)=>{calls.push({name,args});return {data:{ok:true}}}};
const request=(action,data)=>run('admin_'+action+'_comprobante_mensual',data,sb,(body,status=200)=>({body,status}),uid(4));
const payload={cliente_id:uid(1),reporte_id:uid(2),operation_id:uid(3),fecha_pago:'2026-12-10',monto_centavos:10000,asignaciones:[{origen_tipo:'mensual',origen_id:uid(1),monto_centavos:10000,saldo_esperado_centavos:10000}],evidencia_nota:'Prueba automatizada',confirmado:true};
assert.equal((await request('cotizar',payload)).status,200);
assert.equal(calls[0].args.p_confirmado,false);
assert.equal(calls[0].args.p_operacion,null);
assert.equal(calls[0].args.p_asignaciones,null);
for(const invalid of [{confirmado:false},{reporte_id:''},{fecha_pago:'2026-02-30'},{operation_id:''},{monto_centavos:1},{asignaciones:[]},{asignaciones:[{...payload.asignaciones[0],origen_tipo:'prepago'}]},{cliente_id:uid(5)}]){
 assert.equal((await request('aprobar',{...payload,...invalid})).status,400);
}
assert.equal(calls.length,1);
assert.equal((await request('aprobar',payload)).status,200);
assert.equal(calls[1].name,'goxion_admin_revision_mensual_v1');
assert.equal(calls[1].args.p_operacion,payload.operation_id);
assert.equal(calls[1].args.p_confirmado,true);
assert.equal(calls[1].args.p_fecha,payload.fecha_pago);
assert.deepEqual(calls[1].args.p_asignaciones,payload.asignaciones);
console.log('PASS monthly gateway: quote, eight invalid requests, confirmed request');
