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
await db.exec(read('docs/sql/push_k2_schema.sql'));
await db.exec(read('docs/sql/push_k5_n1_global_transport.sql'));
await db.exec(read('docs/sql/push_k5_release_state.sql'));
await db.exec(read('docs/sql/push_k5_n2_campaign.sql'));
await db.exec('begin;'+read('supabase/tests/push_k5_n2_campaign_qa.sql')+'rollback;');
const {rows:[r]}=await db.query("select (select count(*) from goxion_push_campaigns) campaigns,(select count(*) from goxion_push_campaign_rounds) rounds,(select count(*) from goxion_push_devices) devices,(select count(*) from beneficios_programados) benefits,(select official_enabled from goxion_push_settings) enabled");
if(r.campaigns||r.rounds||r.devices||r.benefits||r.enabled)throw Error('Rollback leaked fixture');
console.log('N2 SQL PASS — campaign, ownership, expiry, idempotence, canonical coupon, nonstack, Admin ACL/counters, rollback');
}catch(e){console.error(e.message,e.detail??'',e.where??'');process.exitCode=1}finally{await db.close()}
