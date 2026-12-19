import {readFileSync} from 'node:fs';
import {runInNewContext} from 'node:vm';
import assert from 'node:assert/strict';

const app=readFileSync(new URL('../panel-admin/app.js',import.meta.url),'utf8');
const sql=readFileSync(new URL('../supabase/migrations/20261219012600_cancelacion_integral_preflight_admin.sql',import.meta.url),'utf8');
const edge=readFileSync(new URL('../docs/edge/cancelaciones-admin/index.ts',import.meta.url),'utf8');
const id='00000000-0000-4000-8000-000000000001';
const appSlice=app.slice(app.indexOf('function gxRenderAccountCancellationPreview('),app.indexOf('function gxOpenAccountCancellationPreview('));
const escape=v=>String(v).replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;');
const render=runInNewContext(appSlice+';gxRenderAccountCancellationPreview',{h:escape,Ln:s=>/^\d{4}-\d{2}-\d{2}$/.test(s),he:v=>v,Ea:n=>'$'+n,rt:(k,v)=>escape(k)+' '+escape(v)});
const base={ok:true,solo_lectura:true,cliente_id:id,origen:'whatsapp',fecha_efectiva_simulada:'2026-12-18',servicios:[{nombre:'<script>prueba</script>'}],accesos_activos:2,saldo_ordinario_actual_centavos:15900,saldo_exigible_b2_centavos:5900,renovaciones_tras_baja_centavos:0,bloqueos:['ADEUDO_A_REVISAR']};
const markup=render(base,id,'whatsapp');
assert.ok(markup.includes('Saldo ordinario actual $159'));
assert.ok(markup.includes('Exigible hoy (incluido en el saldo) $59'));
assert.ok(markup.includes('Renovaciones después de la baja $0'));
assert.ok(markup.includes('&lt;script&gt;'));
assert.ok(!markup.includes('<script>'));
assert.ok(markup.includes('Por revisar antes de la baja'));
assert.throws(()=>render({...base,cliente_id:'otro'},id,'whatsapp'));
assert.throws(()=>render({...base,origen:'admin'},id,'whatsapp'));
assert.throws(()=>render({...base,solo_lectura:false},id,'whatsapp'));
assert.throws(()=>render({...base,renovaciones_tras_baja_centavos:100},id,'whatsapp'));
assert.match(render({...base,saldo_ordinario_actual_centavos:null,bloqueos:['toString']},id,'whatsapp'),/Sin verificar[\s\S]*Validación adicional necesaria/);

const edgeSlice=edge.slice(edge.indexOf('if(accion==="prever_baja_cuenta")'),edge.indexOf('if(accion==="listar")'));
assert.match(edgeSlice,/sb\.rpc\("goxion_admin_prever_baja_cuenta_v1"/);
assert.ok(edge.indexOf('await auth(req)')<edge.indexOf('if(accion==="prever_baja_cuenta")'));
assert.doesNotMatch(edgeSlice,/\.from\(|\.(insert|update|delete)\(/);
assert.match(sql,/stable security invoker/);
assert.doesNotMatch(sql,/\b(insert into|update public|delete from)\b/i);
assert.match(sql,/revoke all on function public\.goxion_admin_prever_baja_cuenta_v1\(uuid,text\) from public,anon,authenticated/);
console.log('Admin baja integral: 16 controles de contrato, presentación y no escritura aprobados.');

if(process.env.GX_PGLITE_MODULE){
 const {PGlite}=await import(process.env.GX_PGLITE_MODULE);
 const db=new PGlite();
 try{
  await db.exec(`
   create role anon; create role authenticated; create role service_role;
   create table public.clientes(id uuid primary key,pago_en_revision boolean);
   create table public.cliente_servicios(id uuid,cliente_id uuid,nombre text,activo boolean);
   create table public.cliente_accesos(cliente_id uuid,activo boolean);
   create table public.goxion_b2_ciclos(id uuid,cliente_id uuid,estado text);
   create table public.goxion_b2_cargos(id uuid,ciclo_id uuid,liquidado boolean);
   create table public.goxion_b2_abonos_aprobados(cargo_id uuid);
   create table public.goxion_b2_comprobantes(cliente_id uuid,estado text);
   create table public.goxion_b2_prorrogas(cliente_id uuid,cargo_id uuid,estado text);
   create table public.pagos_parciales(cliente_id uuid,activo boolean);
   create table public.promocion_adquisiciones(cliente_id uuid,estado text,condiciones_snapshot jsonb);
   create table public.solicitudes_cancelacion(cliente_id uuid,estado text);
   create table public.acuerdos_cobro(cliente_id uuid,estado text);
   create table public.fixture_estado_financiero(cliente_id uuid primary key,valor jsonb);
   create function public.goxion_hibrido_contrato_unico_v1(uuid,date) returns jsonb language sql stable
      as 'select valor from public.fixture_estado_financiero where cliente_id=$1';
   grant select on all tables in schema public to service_role;
  `);
  await db.exec(sql);
  const i=n=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
  const later=i(2), review=i(3), invalid=i(4), empty=i(5), part=i(6);
  for(const c of [id,later,review,invalid,empty,part]){
   await db.query('insert into public.clientes values ($1,false)',[c]);
   if(c!==empty){await db.query("insert into public.cliente_servicios values ($2,$1,'Disney+',true),($3,$1,'ViX anterior',false)",[c,i(25),i(26)]);await db.query('insert into public.cliente_accesos values ($1,true),($1,false)',[c]);}
   const f={ok:true,publicable:true,cliente_id:c,fuente_financiera:'supabase:goxion_hibrido_contrato_unico_v1',fuente_saldo:'global_legacy',total_pendiente_centavos:0};
   if(c===later||c===review||c===part)Object.assign(f,{fuente_saldo:'obligaciones_b2',total_pendiente_centavos:15900,total_exigible_centavos:c===later?0:5900});
   if(c===invalid)f.cliente_id=i(99);
   await db.query('insert into public.fixture_estado_financiero values ($1,$2)',[c,JSON.stringify(f)]);
  }
  await db.query("insert into public.goxion_b2_comprobantes values ($1,'reportado');",[review]);
  await db.query("insert into public.promocion_adquisiciones values ($1,'activa','{\"modelo_cobro\":\"prepago_v1\"}');",[review]);
  await db.query("insert into public.solicitudes_cancelacion values ($1,'aprobada');",[review]);
  await db.query("insert into public.acuerdos_cobro values ($1,'activo');",[review]);
  await db.query("insert into public.goxion_b2_ciclos values ($1,$2,'pendiente');",[i(31),part]);
  await db.query("insert into public.goxion_b2_cargos values ($1,$2,false);",[i(32),i(31)]);
  await db.query("insert into public.goxion_b2_abonos_aprobados values ($1);",[i(32)]);
  const pre=async(c,origin='admin')=>(await db.query('select public.goxion_admin_prever_baja_cuenta_v1($1,$2) as r',[c,origin])).rows[0].r;
  await db.exec('set role authenticated');
  await assert.rejects(()=>pre(id),/permission denied/);
  await db.exec('set role service_role');
  const a=await pre(id,'whatsapp');
  assert.equal(a.origen,'whatsapp');assert.equal(a.servicios.length,1);assert.equal(a.accesos_activos,1);assert.deepEqual(a.bloqueos,[]);
  const b=await pre(later);assert.equal(b.saldo_ordinario_actual_centavos,15900);assert.equal(b.saldo_exigible_b2_centavos,0);assert.deepEqual(b.bloqueos,[]);
  const c=await pre(review);assert.equal(c.renovaciones_tras_baja_centavos,0);assert.equal(c.saldo_exigible_b2_centavos,5900);
  assert.deepEqual(c.bloqueos,['ADEUDO_A_REVISAR','COMPROBANTE_EN_REVISION','PRORROGA_A_REVISAR','PREPAGO_A_REVISAR','BAJA_INDIVIDUAL_ABIERTA']);
  const d=await pre(invalid);assert.equal(d.saldo_ordinario_actual_centavos,null);assert.deepEqual(d.bloqueos,['SALDO_SIN_VERIFICAR']);
  assert.deepEqual((await pre(empty)).bloqueos,['SIN_SERVICIOS_ACTIVOS']);
  assert.deepEqual((await pre(part)).bloqueos,['ADEUDO_A_REVISAR','ABONO_A_CONCILIAR']);
  await assert.rejects(()=>pre(i(99)),/BAJA_CUENTA_CLIENTE_NO_EXISTE/);
  await assert.rejects(()=>pre(id,'sms'),/BAJA_CUENTA_DATOS_INVALIDOS/);
  assert.deepEqual(await pre(id,'whatsapp'),a);
  const inventory=await db.query('select count(*)::integer n from public.cliente_servicios where activo');
  assert.equal(inventory.rows[0].n,5);
  console.log('Admin baja integral: Postgres aislado verificó 8 escenarios, permisos y no escritura.');
 }finally{await db.close();}
}
