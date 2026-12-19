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
const base={ok:true,solo_lectura:true,cliente_id:id,fecha_efectiva_simulada:'2026-12-18',servicios:[{nombre:'<script>prueba</script>',precio_registrado_centavos:4900}],accesos_activos:2,saldo_ordinario_actual_centavos:15900,saldo_exigible_b2_centavos:5900,renovaciones_tras_baja_centavos:0,bloqueos:['ADEUDO_A_REVISAR']};
const markup=render(base,id);
assert.ok(markup.includes('Saldo ordinario actual $159'));
assert.ok(markup.includes('Exigible hoy (incluido en el saldo) $59'));
assert.ok(markup.includes('Renovaciones después de la baja $0'));
assert.ok(markup.includes('&lt;script&gt;'));
assert.ok(!markup.includes('<script>'));
assert.ok(markup.includes('Por revisar antes de la baja'));
assert.throws(()=>render({...base,cliente_id:'otro'},id));
assert.match(markup,/&lt;script&gt;prueba&lt;\/script&gt; \$49/);
assert.throws(()=>render({...base,solo_lectura:false},id));
assert.throws(()=>render({...base,renovaciones_tras_baja_centavos:100},id));
assert.match(render({...base,saldo_ordinario_actual_centavos:null,bloqueos:['toString']},id),/Sin verificar[\s\S]*Validación adicional necesaria/);

const edgeSlice=edge.slice(edge.indexOf('if(accion==="prever_baja_cuenta")'),edge.indexOf('if(accion==="listar")'));
assert.match(edgeSlice,/sb\.rpc\("goxion_admin_prever_baja_cuenta_v1"/);
assert.ok(edge.indexOf('await auth(req)')<edge.indexOf('if(accion==="prever_baja_cuenta")'));
assert.doesNotMatch(edgeSlice,/\.from\(|\.(insert|update|delete)\(/);
assert.match(sql,/stable security invoker/);
assert.doesNotMatch(sql,/\b(insert into|update public|delete from)\b/i);
assert.match(sql,/revoke all on function public\.goxion_admin_prever_baja_cuenta_v1\(uuid\) from public,anon,authenticated/);
console.log('Admin baja integral: 16 controles de contrato, presentación y no escritura aprobados.');

if(process.env.GX_PGLITE_MODULE){
 const {PGlite}=await import(process.env.GX_PGLITE_MODULE);
 const db=new PGlite();
 try{
  await db.exec(`
   create role anon; create role authenticated; create role service_role;
   create table public.clientes(id uuid primary key,pago_en_revision boolean);
   create table public.cliente_servicios(id uuid,cliente_id uuid,nombre text,activo boolean,monto numeric,updated_at timestamptz default now());
   create table public.cliente_accesos(cliente_id uuid,activo boolean,id uuid default gen_random_uuid(),updated_at timestamptz default now());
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
   if(c!==empty){await db.query("insert into public.cliente_servicios values ($2,$1,'Disney+',true,49.50),($3,$1,'ViX anterior',false,0)",[c,i(25),i(26)]);await db.query('insert into public.cliente_accesos values ($1,true),($1,false)',[c]);}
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
  const pre=async(c)=>(await db.query('select public.goxion_admin_prever_baja_cuenta_v1($1) as r',[c])).rows[0].r;
  await db.exec('set role authenticated');
  await assert.rejects(()=>pre(id),/permission denied/);
  await db.exec('set role service_role');
  const a=await pre(id);
  assert.equal(a.servicios[0].precio_registrado_centavos,4950);assert.equal(a.servicios.length,1);assert.equal(a.accesos_activos,1);assert.deepEqual(a.bloqueos,[]);
  const b=await pre(later);assert.equal(b.saldo_ordinario_actual_centavos,15900);assert.equal(b.saldo_exigible_b2_centavos,0);assert.deepEqual(b.bloqueos,[]);
  const c=await pre(review);assert.equal(c.renovaciones_tras_baja_centavos,0);assert.equal(c.saldo_exigible_b2_centavos,5900);
  assert.deepEqual(c.bloqueos,['ADEUDO_A_REVISAR','COMPROBANTE_EN_REVISION','PRORROGA_A_REVISAR','PREPAGO_A_REVISAR','BAJA_INDIVIDUAL_ABIERTA']);
  const d=await pre(invalid);assert.equal(d.saldo_ordinario_actual_centavos,null);assert.deepEqual(d.bloqueos,['SALDO_SIN_VERIFICAR']);
  assert.deepEqual((await pre(empty)).bloqueos,['SIN_SERVICIOS_ACTIVOS']);
  assert.deepEqual((await pre(part)).bloqueos,['ADEUDO_A_REVISAR','ABONO_A_CONCILIAR']);
  await assert.rejects(()=>pre(i(99)),/BAJA_CUENTA_CLIENTE_NO_EXISTE/);
  await assert.rejects(()=>pre(null),/BAJA_CUENTA_DATOS_INVALIDOS/);
  assert.deepEqual(await pre(id),a);
  const inventory=await db.query('select count(*)::integer n from public.cliente_servicios where activo');
  assert.equal(inventory.rows[0].n,5);
  console.log('Admin baja integral: Postgres aislado verificó 8 escenarios, permisos y no escritura.');
  await db.exec(`
    reset role;
    alter table public.goxion_b2_ciclos add column periodo date;
    alter table public.goxion_b2_cargos add column fecha_vencimiento date, add column mora_generada_centavos bigint default 0,
      add column mora_pendiente_centavos bigint default 0, add column descuento_comercial_centavos bigint default 0;
    alter table public.goxion_b2_comprobantes add column ciclo_id uuid;
    alter table public.goxion_b2_prorrogas add column ciclo_id uuid;
    alter table public.pagos_parciales add column periodo date;
    create table public.goxion_b2_regimen_cliente(cliente_id uuid,activo boolean);
    create table public.goxion_b2_comprobante_aplicaciones(cargo_id uuid);
    create table public.goxion_b2_f4_eventos(ciclo_id uuid);
    create table public.goxion_b2_atribuciones_comerciales(cliente_id uuid,periodo date);
    create table public.goxion_b2_auditoria(cliente_id uuid,entidad_id uuid,despues jsonb,antes jsonb,accion text,entidad text,ocurrido_en timestamptz);
    create table public.pagos(cliente_id uuid,estado text,periodo date);
    create function public.goxion_periodo_pago_canonico(date) returns date language sql stable as 'select $1';
    create function public.goxion_b2_desactivar_cliente(uuid,boolean,text,text) returns jsonb
      language sql as 'update public.goxion_b2_regimen_cliente set activo=false where cliente_id=$1;
        select jsonb_build_object(''regimen_activo'',false)';
    create or replace function public.goxion_hibrido_contrato_unico_v1(uuid,date) returns jsonb language sql stable
      as 'select case when valor->>''fixture_post_conflicto''=''true'' or exists(select 1 from public.cliente_servicios where cliente_id=$1 and activo)
        then valor else valor||jsonb_build_object(''total_pendiente_centavos'',0) end
        from public.fixture_estado_financiero where cliente_id=$1';
    grant select,insert,update,delete on all tables in schema public to service_role;
  `);
  await db.exec(readFileSync(new URL('../supabase/migrations/20261219025735_cancelacion_integral_ejecucion_admin.sql',import.meta.url),'utf8'));
  const execute=(c,op,v)=>
    db.query("select public.goxion_admin_ejecutar_baja_cuenta_v1($1,$2,$3,'admin:qa') r",[c,op,JSON.stringify(v)]).then(q=>q.rows[0].r);
  await db.exec('set role authenticated'); await assert.rejects(()=>execute(id,i(70),a),/permission denied/);
  await db.exec("set role service_role");
  await db.query("update public.cliente_accesos set updated_at=updated_at+interval '1 second' where cliente_id=$1 and activo",[id]);
  await assert.rejects(()=>execute(id,i(70),a),/BAJA_CUENTA_VISTA_CAMBIO/);
  await assert.rejects(async()=>execute(review,i(71),await pre(review)),/BAJA_CUENTA_REQUIERE_REVISION/);
  await db.query("insert into public.goxion_b2_regimen_cliente values ($1,true)",[later]);
  await db.query("insert into public.goxion_b2_ciclos values ($1,$2,'pendiente',current_date)",[i(34),later]);
  await db.query("insert into public.goxion_b2_cargos (id,ciclo_id,liquidado,fecha_vencimiento) values ($1,$2,false,current_date+7)",[i(35),i(34)]);
  await db.query("insert into public.goxion_b2_f4_eventos values ($1)",[i(34)]);
  await assert.rejects(async()=>execute(later,i(72),await pre(later)),/BAJA_CUENTA_CICLO_CON_MOVIMIENTOS/);
  await db.query("delete from public.goxion_b2_f4_eventos where ciclo_id=$1",[i(34)]);
  await db.query(`update public.fixture_estado_financiero set valor=valor||'{"fixture_post_conflicto":true}'::jsonb where cliente_id=$1`,[later]);
  await assert.rejects(async()=>execute(later,i(72),await pre(later)),/BAJA_CUENTA_SALDO_POSTERIOR_NO_CONCILIADO/);
  assert.equal((await db.query('select count(*)::int n from public.goxion_b2_cargos where id=$1',[i(35)])).rows[0].n,1);
  assert.equal((await pre(later)).servicios.length,1);
  await db.query("update public.fixture_estado_financiero set valor=valor-'fixture_post_conflicto' where cliente_id=$1",[later]);
  const latest=await pre(id), future=await pre(later);
  assert.equal((await execute(id,i(70),latest)).servicios_desactivados,1);
  assert.equal((await execute(id,i(70),latest)).repetida,true);
  assert.equal((await execute(later,i(72),future)).renovaciones_tras_baja_centavos,0);
  assert.equal((await db.query('select count(*)::int n from public.goxion_b2_cargos where id=$1',[i(35)])).rows[0].n,0);
  assert.equal((await db.query('select count(*)::int n from public.goxion_b2_auditoria')).rows[0].n,2);
  assert.equal((await db.query('select count(*)::int n from public.cliente_servicios where cliente_id=$1',[id])).rows[0].n,2);
  assert.equal((await db.query('select count(*)::int n from public.pagos')).rows[0].n,0);
  console.log('Ejecución en Postgres aislado: permisos, cambios concurrentes de vista, adeudos, movimientos, rollback, mensual, B2 futuro e idempotencia.');

 }finally{await db.close();}
}
