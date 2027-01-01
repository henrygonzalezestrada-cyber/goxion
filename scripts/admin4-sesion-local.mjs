// Node 24. Run with the audited QA login-admin source as the only argument.
// Local requests only. No production env, real sessions or remote writes.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {stripTypeScriptTypes} from 'node:module';
const read=file=>readFileSync(file,'utf8');
const env={ADMIN_USER:'qa-local',ADMIN_PASSWORD:crypto.randomUUID(),ADMIN_SESSION_SECRET:crypto.randomUUID(),SUPABASE_URL:'https://qa.invalid',SUPABASE_SERVICE_ROLE_KEY:'qa'};
const client=crypto.randomUUID(),ref='cart:'+crypto.randomUUID();
let taken=false,readCount=0;
const calls=[];
const db={
 from(table){
  const chain={data:[],select(){return this},eq(){return this},single(){return {data:{id:client,estado:'suspendido'}}},
   update(values){assert.equal(table,'notificaciones_admin');assert.deepEqual(values,{leida:true});readCount++;return this},
   in(){return this}};
  return chain;
 },
 rpc(name,args){
  calls.push(name);
  if(name==='goxion_tomar_pedido_v1'){
   assert.equal(args.ref,ref);const data=!taken;taken=true;return {data};
  }
  assert.equal(name,'goxion_admin_estado_operativo_v1');
  assert.equal(args.p_estado,'reactivar');assert.equal(args.p_cliente_id,client);
  return {data:{ok:true,estado:'pagado'}};
 }
};
const handlers=new Map();
for(const name of ['login-admin','admin-acciones','admin-operaciones']){
 const source=read(name==='login-admin'?process.argv[2]:'docs/backend/legal-v2-official/'+name+'.ts');
 const js=stripTypeScriptTypes(source.replace(/^import .*$/gm,''));
 new Function('Deno','createClient','fetch',js)({env:{get:k=>env[k]},serve:fn=>handlers.set(name,fn)},()=>db,()=>{throw Error('Sin red')});
}
const dispatch=async(url,init)=>handlers.get(url.split('/').pop().replace(/^admin4-/,'admin-'))(new Request(url,init));
const panel=read('panel-admin/app.js');
const api='const gxMirror=true;'+panel.slice(panel.indexOf('const gxRoute='),panel.indexOf('var vn="')>=0?panel.indexOf('var vn="'):panel.indexOf('var vn=gxMirror'))+panel.slice(panel.indexOf('async function bn('),panel.indexOf('async function go(e,t){let n=await bn("login-admin"'));
let session='';
const {bn,ae}=new Function('hn','Ns','fetch',api+';return {bn,ae}')( ()=>session,env.SUPABASE_URL,dispatch);
const login=await bn('login-admin',{usuario:env.ADMIN_USER,password:env.ADMIN_PASSWORD},{login:true});
session=login.token;assert.ok(session);
await ae('admin-operaciones','marcar_notificaciones_leidas',{ids:[crypto.randomUUID()]});
assert.equal(readCount,1);assert.equal(taken,false);
for(const expected of [true,false]){
 const response=await ae('admin-operaciones','tomar_pedido',{referencia:ref});
 assert.equal(response.tomado,expected);
}
const result=await ae('admin-acciones','estado_operativo_admin',{cliente_id:client,estado:'reactivar',periodo:'2026-12-01',motivo:'Prueba QA',operation_id:crypto.randomUUID(),confirmado:true});
assert.equal(result.resultado.estado,'pagado');
assert.equal(calls.length,3);
session='';
await assert.rejects(()=>ae('admin-operaciones','tomar_pedido',{referencia:ref}),{status:401});
console.log('OK sesión, lectura, toma, repetición, reactivación y salida');
