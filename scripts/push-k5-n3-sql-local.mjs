import {PGlite} from '@electric-sql/pglite';
import {readFileSync} from 'node:fs';
const read=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
const db=new PGlite();
try{
await db.exec(`
create role anon;create role authenticated;create role service_role bypassrls;
create schema vault;
create table vault.decrypted_secrets(id uuid primary key,decrypted_secret text);
create function vault.create_secret(p_secret text,p_name text,p_desc text,p_key uuid) returns uuid language plpgsql as $$declare v uuid;begin insert into vault.decrypted_secrets values(gen_random_uuid(),p_secret) returning id into v; return v;end$$;
create table public.clientes(id uuid primary key default gen_random_uuid(), usuario_acceso text,estado text,nombre text,folio text,periodo_pendiente date default date_trunc('month',now())::date,pago_en_revision boolean default false,pago_revision_estado text);
insert into public.clientes(usuario_acceso,estado,nombre,folio) values('qa-v2-push-k1','pagado','Synthetic QA','fixture-one'),('qa-other','pendiente','Synthetic QA 2','fixture-two'),('qa-blocked','suspendido','Synthetic blocked','fixture-three');
create function public.goxion_legal_estado_acceso(uuid) returns jsonb language sql stable as $$select '{"bloquea_operaciones":false}'::jsonb$$;
create table public.cliente_notificaciones(id uuid primary key default gen_random_uuid(),cliente_id uuid references public.clientes(id) on delete cascade,tipo text,titulo text,mensaje text,created_at timestamptz default now(),leida_at timestamptz);
create table public.gamificacion(id uuid primary key default gen_random_uuid(),cliente_id uuid unique references public.clientes(id),misiones_activas boolean not null default true,descuento numeric not null default 0,tareas text,misiones_version int not null default 1,cupon_ciclo int not null default 1,cupon_reclamado_ciclo int not null default 0,cupon_reclamado boolean not null default false,cupon_reclamado_at timestamptz,updated_at timestamptz default now());
create table public.cliente_misiones_progreso(cliente_id uuid references public.clientes(id),misiones_version int,mision_index int,mision_key text,tipo text,origen text,primary key(cliente_id,misiones_version,mision_index));
create table public.beneficios_programados(id uuid primary key default gen_random_uuid(),cliente_id uuid references public.clientes(id),origen text,origen_ref text,concepto text,tipo text,valor numeric,modo text,periodo_inicio date,periodos_total int,periodos_consumidos int,prioridad int,estado text,activo boolean,created_at timestamptz default now());
create unique index fixture_benefit_ref on public.beneficios_programados(origen,origen_ref) where origen_ref is not null;
create table public.beneficio_aplicaciones(beneficio_id uuid references public.beneficios_programados(id),estado text);
create table public.servicios(id uuid primary key,bienvenida_elegible boolean);
create table public.cliente_servicios(cliente_id uuid references public.clientes(id),servicio_id uuid references public.servicios(id),monto numeric,activo boolean);
create table public.pagos(cliente_id uuid,estado text,periodo text,fecha date);
create table public.notificaciones_admin(cliente_id uuid,cliente_nombre text,tipo text,titulo text,mensaje text,referencia text,leida boolean);
create function public.goxion_period_key(text) returns text language sql immutable as $$select left($1,7)$$;
create function public.goxion_promociones_periodo(uuid,date) returns jsonb language sql stable as $$select '{"total_ahorro":0,"stacking":{}}'::jsonb$$;
-- Exact canonical trigger verified in production, with fixture-only dependencies.
CREATE OR REPLACE FUNCTION public.goxion_sync_cupon_misiones_beneficio()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  c record;
  v_inicio date;
  v_ref text;
  v_pagado boolean := false;
  v_beneficio_id uuid;
begin
  if new.cupon_reclamado is not true or coalesce(new.cupon_reclamado_ciclo,0) <= 0 or coalesce(new.descuento,0) <= 0 then
    return new;
  end if;

  v_ref := new.id::text || ':ciclo:' || new.cupon_reclamado_ciclo::text;
  if exists(select 1 from public.beneficios_programados where origen='misiones' and origen_ref=v_ref) then
    return new;
  end if;

  select id,nombre,folio,periodo_pendiente,pago_en_revision,pago_revision_estado
    into c from public.clientes where id=new.cliente_id;
  if c.id is null then return new; end if;

  v_inicio := date_trunc('month',c.periodo_pendiente)::date;
  select exists(
    select 1 from public.pagos p
    where p.cliente_id=new.cliente_id
      and lower(coalesce(p.estado,'pagado'))='pagado'
      and public.goxion_period_key(coalesce(p.periodo,p.fecha::text))=to_char(v_inicio,'YYYY-MM')
  ) into v_pagado;

  if c.pago_en_revision=true or lower(coalesce(c.pago_revision_estado,''))='revision' or v_pagado then
    v_inicio := (v_inicio + interval '1 month')::date;
  end if;

  insert into public.beneficios_programados(
    cliente_id,origen,origen_ref,concepto,tipo,valor,modo,periodo_inicio,
    periodos_total,periodos_consumidos,prioridad,estado,activo
  ) values (
    new.cliente_id,'misiones',v_ref,'Cupón Misiones','porcentaje',new.descuento,
    'una_vez_elegible',v_inicio,1,0,50,
    case when v_inicio>c.periodo_pendiente then 'programado' else 'activo' end,true
  )
  on conflict (origen,origen_ref) where origen_ref is not null do nothing
  returning id into v_beneficio_id;

  if v_beneficio_id is not null then
    insert into public.notificaciones_admin(
      cliente_id,cliente_nombre,tipo,titulo,mensaje,referencia,leida
    ) values (
      c.id,c.nombre,'cupon_misiones',
      '🎯 Cupón de Misiones reclamado',
      c.nombre||' reclamó un cupón de '||trim(to_char(new.descuento,'FM999990.##'))||'%. El beneficio quedó reservado desde '||to_char(v_inicio,'MM/YYYY')||'.',
      c.folio,false
    );
  end if;

  return new;
end;
$function$
;
create trigger fixture_coupon after update on public.gamificacion for each row execute function public.goxion_sync_cupon_misiones_beneficio();
`);
await db.exec(`
alter table public.clientes add column clave text,add column dia_pago int default 15,add column promo_nuevo_elegible boolean default false;
alter table public.servicios alter column id set default gen_random_uuid();
alter table public.servicios add column nombre text,add column precio numeric,add column costo numeric,add column cuentas int,add column limite int;
alter table public.cliente_servicios add column id uuid primary key default gen_random_uuid(),add column nombre text;
alter table public.pagos add column monto numeric;
alter table public.cliente_notificaciones add column referencia text,add column prioridad smallint default 2,add column dedupe_key text;
create unique index fixture_notice_dedupe on public.cliente_notificaciones(cliente_id,dedupe_key) where dedupe_key is not null;
create table public.alertas(id uuid primary key default gen_random_uuid(),activa boolean,plataforma text,falla text,mensaje text);
create table public.cliente_accesos(id uuid primary key default gen_random_uuid(),cliente_servicio_id uuid,cliente_id uuid,servicio_id uuid,ordinal int,activo boolean);
create table public.acuerdos_cobro(id uuid primary key default gen_random_uuid(),cliente_id uuid,periodo date,fecha_original date,fecha_pactada date,motivo text,activo boolean,estado text);
create table public.goxion_b2_regimen_cliente(cliente_id uuid primary key,activo boolean,periodo_inicio date,autorizado_por text);
create table public.goxion_b2_ciclos(id uuid primary key default gen_random_uuid(),cliente_id uuid,periodo date,nivel_lealtad smallint,porcentaje_lealtad smallint,racha_inicio int,lealtad_perdida boolean default false,estado text default 'pendiente');
create table public.goxion_b2_cargos(id uuid primary key default gen_random_uuid(),ciclo_id uuid,cliente_id uuid,cliente_servicio_id uuid,cliente_acceso_id uuid,periodo date,fecha_vencimiento date,calendario_revision int,base_centavos int,descuento_original_centavos int,descuento_vigente_centavos int,descuento_comercial_centavos int default 0,principal_pendiente_centavos int,mora_calculada_hasta date,mora_generada_centavos int default 0,mora_pendiente_centavos int default 0,liquidado boolean default false);
create table public.goxion_b2_comprobantes(id uuid primary key default gen_random_uuid(),cliente_id uuid,ciclo_id uuid,periodo date,monto_reportado_centavos int,evidencia_ref text,reporte_operation_id uuid,estado text,cargos_solicitados uuid[]);
create table public.goxion_b2_prorrogas(id uuid primary key default gen_random_uuid(),cliente_id uuid,ciclo_id uuid,cargo_id uuid,fecha_original date,fecha_pactada date,estado text,operation_id uuid);
-- Fixture-only global state adapter. The actual official motor is certified via the hosted QA transaction, not this mock.
create function public.goxion_estado_financiero(p_cliente_id uuid,p_hoy date) returns jsonb language sql as $$
 select jsonb_build_object('periodo',c.periodo_pendiente,'fecha_calculo',p_hoy,
 'esta_pagado_periodo',exists(select 1 from public.pagos p where p.cliente_id=c.id and p.estado='pagado'),
 'pago_en_revision',c.pago_en_revision,'total_actual',100,'fecha_corte_original',c.periodo_pendiente+(c.dia_pago-1),
 'fecha_pactada',a.fecha_pactada,'acuerdo_cobro',case when a.id is null then null else jsonb_build_object('activo',a.activo) end,'cargos',jsonb_build_object('mora',0),'descuentos',jsonb_build_object('lealtad',0))
 from public.clientes c left join public.acuerdos_cobro a on a.cliente_id=c.id and a.periodo=c.periodo_pendiente and a.activo where c.id=p_cliente_id;
$$;
CREATE OR REPLACE FUNCTION public.goxion_b2_cotizar_ciclo(p_cliente_id uuid, p_periodo date, p_hoy date DEFAULT ((now() AT TIME ZONE 'America/Merida'::text))::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_ciclo record;v_descartado boolean;v_res jsonb;v_base int;v_n int;
begin
 if p_cliente_id is null or p_periodo is null or p_hoy is null or
  p_periodo<>date_trunc('month',p_periodo)::date then
  raise exception 'Cotización multifecha requiere cliente/periodo/día';
 end if;
 select * into v_ciclo from public.goxion_b2_ciclos
 where cliente_id=p_cliente_id and periodo=p_periodo;
 if not found then return jsonb_build_object('ok',false,
   'codigo','CICLO_NO_PREPARADO','cobrable',false);end if;
 if not exists(select 1 from public.goxion_b2_regimen_cliente
  where cliente_id=p_cliente_id and activo) then
  return jsonb_build_object('ok',false,'codigo','REGIMEN_INACTIVO','cobrable',false);
 end if;
 select v_ciclo.lealtad_perdida or exists(select 1 from public.goxion_b2_prorrogas pr
  where pr.ciclo_id=v_ciclo.id and pr.estado='aprobada')
  or exists(select 1 from public.goxion_b2_cargos b where b.ciclo_id=v_ciclo.id
    and b.fecha_vencimiento<p_hoy and not b.liquidado)
 into v_descartado;
 select coalesce(jsonb_agg(jsonb_build_object(
 'cargo_id',q.id,'acceso_id',q.cliente_acceso_id,'vence',q.fecha_vencimiento,
 'base_centavos',q.base_centavos,
 'descuento_centavos',q.descuento_efectivo,
 'descuento_comercial_centavos',q.descuento_comercial_centavos,
 'descuento_total_centavos',q.descuento_efectivo+q.descuento_comercial_centavos,
 'principal_centavos',q.principal_efectivo,
 'mora_centavos',q.mora_efectiva,
 'total_centavos',q.principal_efectivo+q.mora_efectiva,
 'pagado',q.liquidado,
 'fecha_pactada',q.fecha_pactada,'prorroga_estado',q.prorroga_estado) order by q.fecha_vencimiento,q.id),'[]'::jsonb)
 into v_res
 from (
 select b.*,case when not b.liquidado and (b.fecha_vencimiento<p_hoy or pr.estado='aprobada') then 0
    else b.descuento_vigente_centavos end descuento_efectivo,
   (b.principal_pendiente_centavos +
    case when not b.liquidado and (b.fecha_vencimiento<p_hoy or pr.estado='aprobada')
      then b.descuento_vigente_centavos else 0 end) principal_efectivo,
   case when pr.estado='aprobada' and p_hoy<=pr.fecha_pactada
       then 0 else b.mora_pendiente_centavos +
     least(greatest(0,round(b.base_centavos*.50)::int-b.mora_generada_centavos),
      greatest(0,p_hoy-greatest(b.mora_calculada_hasta,b.fecha_vencimiento))*
       round((b.principal_pendiente_centavos+
        case when not b.liquidado and (b.fecha_vencimiento<p_hoy or pr.estado='aprobada')
          then b.descuento_vigente_centavos else 0 end)*.05)::int)
     end as mora_efectiva,pr.fecha_pactada,pr.estado as prorroga_estado
 from public.goxion_b2_cargos b
 left join public.goxion_b2_prorrogas pr on pr.cargo_id=b.id
 where b.ciclo_id=v_ciclo.id
 ) q;
 return jsonb_build_object('ok',true,'modo','b2_multifecha',
  'cobrable',true,'solo_cotizacion',true,'requiere_aprobacion_admin',true,
  'cliente_id',p_cliente_id,
  'periodo',p_periodo,'lealtad_global_perdida',v_descartado,
  'cargos',v_res,
  'total_pendiente_centavos',(
   select coalesce(sum((i->>'total_centavos')::bigint),0)
   from jsonb_array_elements(v_res) i));
end $function$;
CREATE OR REPLACE FUNCTION public.goxion_prorroga_auto_cotizar(p_cliente_id uuid, p_fecha_pactada date, p_cargo_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_cliente record;v_hoy date:=(now() at time zone 'America/Merida')::date;
 v_original date;v_actual jsonb;v_futuro jsonb;
 v_periodo date;v_cargo record;v_base integer;v_fut_base integer;
 v_hoy_base jsonb;v_next_base jsonb;
 v_al_dia integer;v_incumplimiento integer;v_mora integer;v_desc integer;
 v_corte date;v_next date;
begin
 if p_cliente_id is null or p_fecha_pactada is null then
  raise exception 'PRORROGA_FECHA_INVALIDA';end if;
 select id,periodo_pendiente,dia_pago,estado,pago_en_revision
 into v_cliente from public.clientes where id=p_cliente_id;
 if not found or v_cliente.estado='suspendido' then
  raise exception 'PRORROGA_CUENTA_NO_DISPONIBLE';end if;
 if p_cargo_id is not null then
  select b.* into v_cargo from public.goxion_b2_cargos b
  join public.goxion_b2_ciclos c on c.id=b.ciclo_id and c.estado='pendiente'
  join public.goxion_b2_regimen_cliente reg on reg.cliente_id=b.cliente_id and reg.activo
  where b.id=p_cargo_id and b.cliente_id=p_cliente_id and not b.liquidado;
  if not found then raise exception 'PRORROGA_CARGO_NO_DISPONIBLE';end if;
  v_original=v_cargo.fecha_vencimiento;v_periodo=v_cargo.periodo;
  if exists(select 1 from public.goxion_b2_comprobantes r
   where r.cliente_id=p_cliente_id and r.ciclo_id=v_cargo.ciclo_id
   and r.estado='reportado'
   and (coalesce(cardinality(r.cargos_solicitados),0)=0
     or p_cargo_id=any(r.cargos_solicitados)))
  then raise exception 'PRORROGA_PAGO_EN_REVISION_B2';end if;
  if exists(select 1 from public.goxion_b2_prorrogas where cargo_id=v_cargo.id)
   then raise exception 'PRORROGA_YA_UTILIZADA_EN_CARGO';end if;
  -- Cada cargo tiene elegibilidad y fecha independientes.
  -- Importe protegido = saldo principal pendiente sin el descuento de lealtad,
  -- sin mora por los días cubiertos; conserva descuentos comerciales ya aplicados.
  v_desc=coalesce(v_cargo.descuento_vigente_centavos,0);
  v_al_dia=greatest(0,v_cargo.principal_pendiente_centavos+v_desc);
  v_mora=least(round(v_cargo.base_centavos*0.50)::int,
    round(v_al_dia*0.05)::int*least(10,greatest(0,p_fecha_pactada-v_original+1)));
  v_incumplimiento=v_al_dia+v_mora;
 else
  if v_cliente.pago_en_revision then raise exception 'PRORROGA_PAGO_EN_REVISION';end if;
  if exists(select 1 from public.goxion_b2_regimen_cliente
   where cliente_id=p_cliente_id and activo) then
   raise exception 'PRORROGA_REQUIERE_ACCESO';end if;
  v_periodo=v_cliente.periodo_pendiente;
  v_original=make_date(extract(year from v_periodo)::int,
   extract(month from v_periodo)::int,
   least(v_cliente.dia_pago,extract(day from date_trunc('month',v_periodo)+
     interval '1 month - 1 day')::int));
  if exists(select 1 from public.acuerdos_cobro
   where cliente_id=p_cliente_id and periodo=v_periodo) then
   raise exception 'PRORROGA_YA_UTILIZADA_EN_PERIODO';end if;
  v_actual=public.goxion_estado_financiero(p_cliente_id,v_hoy);
  v_futuro=public.goxion_estado_financiero(p_cliente_id,p_fecha_pactada+1);
  v_al_dia=round(coalesce((v_actual->>'total_actual')::numeric,0)*100)::int;
  v_incumplimiento=round(coalesce((v_futuro->>'total_actual')::numeric,0)*100)::int;
  v_mora=round(coalesce((v_futuro->'cargos'->>'mora')::numeric,0)*100)::int;
  v_desc=greatest(0,round(coalesce((v_actual->'descuentos'->>'lealtad')::numeric,0)*100)::int);
  v_al_dia=greatest(0,v_al_dia-round(coalesce((v_actual->'cargos'->>'mora')::numeric,0)*100)::int+v_desc);
 end if;
 if v_hoy<v_original or v_hoy>v_original+3 then raise exception 'PRORROGA_FUERA_DE_PLAZO';end if;
 if p_fecha_pactada<=v_original or p_fecha_pactada>v_original+10 then
  raise exception 'PRORROGA_MAX_10_DIAS';end if;
 return jsonb_build_object('ok',true,'fecha_original',v_original,
  'fecha_pactada',p_fecha_pactada,'periodo',v_periodo,
  'cargo_id',p_cargo_id,'importe_pactado_centavos',v_al_dia,
  'importe_si_incumple_centavos',v_incumplimiento,
  'mora_si_incumple_centavos',v_mora,'lealtad_en_riesgo_centavos',v_desc,'lealtad_no_aplicable',true,
  'requiere_admin',false,'confirmacion_necesaria',true);
end $function$;
`);
await db.exec(read('docs/sql/push_k2_schema.sql'));
await db.exec(read('docs/sql/push_k5_n1_global_transport.sql'));
await db.exec(read('docs/sql/push_k5_release_state.sql'));
await db.exec(read('docs/sql/push_k5_n2_campaign.sql'));
await db.exec(read('docs/sql/push_k5_n3_operational.sql'));
await db.exec('begin;'+read('supabase/tests/push_k5_n3_operational_qa.sql')+'rollback;');
const {rows:[r]}=await db.query("select (select count(*) from goxion_push_operational_events) events,(select count(*) from goxion_push_devices) devices,(select operational_enabled from goxion_push_settings) enabled");
if(r.events||r.devices||r.enabled)throw Error('Rollback leaked fixture');
console.log('N3 local PostgreSQL PASS — schedule, scoped recipients, verified quote, payment/review, actual suspension, dedupe, ACL, queue and rollback');
}catch(e){console.error(e.message,e.detail??'',e.where??'');process.exitCode=1}finally{await db.close()}
