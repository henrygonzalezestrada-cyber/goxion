-- Admin only: date-aware quote from the canonical financial engine.
-- Actual cash date is auditable in goxion_admin_pagos_externos_v1. Capture
-- timestamps and pre-existing approved payments are not rewritten.
create or replace function public.goxion_admin_cotizar_pago_externo_periodo_v1(p_cliente_id uuid,p_fecha_pago date,p_periodo date)
returns jsonb language plpgsql set search_path='' as $f$
declare
 hoy date:=(now() at time zone 'America/Mexico_City')::date;
 q_actual jsonb; q_fecha jsonb; v_periodo date; v_ciclo uuid; c record;
begin
 if p_fecha_pago is null or p_fecha_pago>hoy then
  raise exception 'FIN_FECHA_PAGO_INVALIDA';end if;
 -- Same official account-wide guards. Only the chosen open period is quoted.
 select id,estado,pago_en_revision,periodo_pendiente into c from public.clientes where id=p_cliente_id;
 if not found or c.estado='suspendido' then raise exception 'FIN_CLIENTE_NO_HABILITADO';end if;
 if c.pago_en_revision or exists(select 1 from public.goxion_b2_comprobantes where cliente_id=p_cliente_id and estado='reportado') then
  raise exception 'FIN_COMPROBANTE_EN_REVISION';end if;
 if (public.goxion_legal_estado_acceso(p_cliente_id)->>'bloquea_operaciones')::boolean is true then raise exception 'FIN_TERMINOS_RECHAZADOS';end if;
 v_periodo:=coalesce(p_periodo,c.periodo_pendiente);
 if v_periodo is null or v_periodo<>date_trunc('month',v_periodo)::date
 or (v_periodo is distinct from c.periodo_pendiente and not public.goxion_b2_periodo_abierto_v1(p_cliente_id,v_periodo))
 then raise exception 'FIN_PERIODO_NO_DISPONIBLE';end if;
 q_actual:=goxion_motor.cotizar_obligaciones_periodo_v1(p_cliente_id,hoy,v_periodo);
 if q_actual->>'ok' is distinct from 'true' or q_actual->>'cobrable' is distinct from 'true'
 or (q_actual->>'total_pendiente_centavos')::bigint<=0 or (q_actual->>'periodo')::date is distinct from v_periodo
 then raise exception 'FIN_SIN_SALDO_COBRABLE';end if;
 if p_fecha_pago=hoy then
  return q_actual||jsonb_build_object('fecha_pago',p_fecha_pago,'fecha_captura',hoy);
 end if;
 if p_fecha_pago<v_periodo then raise exception 'FIN_FECHA_ANTES_PERIODO';end if;
 -- Existing contractual terms are not a historical snapshot. If an operation
 -- changed them after the claimed date, fail closed rather than invent facts.
 if exists(select 1 from public.cliente_servicios where cliente_id=p_cliente_id
    and (greatest(created_at,updated_at) at time zone 'America/Mexico_City')::date>p_fecha_pago)
 or exists(select 1 from public.descuentos_especiales where cliente_id=p_cliente_id
    and activo and monto>0 and (created_at at time zone 'America/Mexico_City')::date>p_fecha_pago)
 or exists(select 1 from public.beneficios_programados where cliente_id=p_cliente_id
    and periodo_inicio<=v_periodo and (greatest(created_at,updated_at) at time zone 'America/Mexico_City')::date>p_fecha_pago)
 or exists(select 1 from public.trato_justo_compensaciones where cliente_id=p_cliente_id
    and periodo=v_periodo and (greatest(created_at,updated_at) at time zone 'America/Mexico_City')::date>p_fecha_pago)
 or exists(select 1 from public.promocion_adquisiciones where cliente_id=p_cliente_id
    and periodo_inicio<=v_periodo and (periodo_fin is null or periodo_fin>=v_periodo)
    and (greatest(created_at,updated_at) at time zone 'America/Mexico_City')::date>p_fecha_pago)
 or exists(select 1 from public.acuerdos_cobro where cliente_id=p_cliente_id
    and periodo=v_periodo and (greatest(created_at,updated_at) at time zone 'America/Mexico_City')::date>p_fecha_pago)
 or exists(select 1 from public.pagos_parciales where cliente_id=p_cliente_id
    and periodo=v_periodo and fecha_pago>p_fecha_pago) then
  raise exception 'FIN_FECHA_REQUIERE_CONCILIACION';end if;
 if q_actual->>'modo'='multifecha' then
  select id into v_ciclo from public.goxion_b2_ciclos where cliente_id=p_cliente_id
   and periodo=v_periodo and estado='pendiente';
  if v_ciclo is null or exists(select 1 from public.goxion_b2_ciclos
    where id=v_ciclo and renovacion_anticipada and (creado_en at time zone 'America/Mexico_City')::date>p_fecha_pago)
  then raise exception 'FIN_FECHA_REQUIERE_CONCILIACION';end if;
  -- Quotes can only calculate forward from an already materialized ledger.
  -- Never erase an accrued amount or reverse a later accepted payment.
  if exists(select 1 from public.goxion_b2_cargos b where b.ciclo_id=v_ciclo
      and not b.liquidado and b.mora_calculada_hasta>greatest(p_fecha_pago,b.fecha_vencimiento))
  or exists(select 1 from public.goxion_b2_abonos_aprobados a
      join public.goxion_b2_cargos b on b.id=a.cargo_id
      where b.ciclo_id=v_ciclo and coalesce((select e.fecha_pago from public.goxion_admin_pagos_externos_v1 e
       where e.cliente_id=p_cliente_id and exists(select 1 from jsonb_array_elements(e.resultado->'operaciones') op
          where op->>'operation_id'=a.operation_id::text)),a.fecha_aprobacion)>p_fecha_pago)
  or exists(select 1 from public.goxion_b2_prorrogas
      where ciclo_id=v_ciclo and (greatest(solicitado_en,revisado_en) at time zone 'America/Mexico_City')::date>p_fecha_pago) then
   raise exception 'FIN_FECHA_REQUIERE_CONCILIACION';end if;
 end if;
 q_fecha:=goxion_motor.cotizar_obligaciones_periodo_v1(p_cliente_id,p_fecha_pago,v_periodo);
 if q_fecha->>'ok' is distinct from 'true' or q_fecha->>'cobrable' is distinct from 'true'
    or q_fecha->>'periodo' is distinct from q_actual->>'periodo'
    or q_fecha->>'modo' is distinct from q_actual->>'modo'
    or (q_fecha->>'total_pendiente_centavos')::bigint<=0 then raise exception 'FIN_SIN_SALDO_COBRABLE';end if;
 -- An already prepared successor relies on the predecessor's loyalty loss.
 -- A backdate that would restore it requires a separate reconciliation.
 if q_fecha->>'modo'='multifecha' and coalesce((q_fecha->>'lealtad_perdida')::boolean,false)=false
    and exists(select 1 from public.goxion_b2_ciclos where cliente_id=p_cliente_id and periodo>v_periodo and renovacion_anticipada) then
  raise exception 'FIN_FECHA_REQUIERE_CONCILIACION';end if;
 return q_fecha||jsonb_build_object('fecha_pago',p_fecha_pago,'fecha_captura',hoy);
end $f$;
revoke all on function public.goxion_admin_cotizar_pago_externo_periodo_v1(uuid,date,date) from public,anon,authenticated;
grant execute on function public.goxion_admin_cotizar_pago_externo_periodo_v1(uuid,date,date) to service_role;


create or replace function public.goxion_admin_cotizar_pago_externo_fecha_v1(p_cliente_id uuid,p_fecha_pago date)
returns jsonb language sql set search_path='' as $f$
 select public.goxion_admin_cotizar_pago_externo_periodo_v1(p_cliente_id,p_fecha_pago,null);
$f$;
revoke all on function public.goxion_admin_cotizar_pago_externo_fecha_v1(uuid,date) from public,anon,authenticated;
grant execute on function public.goxion_admin_cotizar_pago_externo_fecha_v1(uuid,date) to service_role;

-- The list contains only real open periods, never creates a future cycle.
-- A period with a date-specific restriction stays selectable for reconciliation.
create or replace function public.goxion_admin_periodos_pago_v1(p_cliente_id uuid,p_fecha_pago date,p_periodo date)
returns jsonb language plpgsql set search_path='' as $f$
declare q jsonb; opciones jsonb; actual date;
begin
 q:=public.goxion_admin_cotizar_pago_externo_periodo_v1(p_cliente_id,p_fecha_pago,p_periodo);
 actual:=(q->>'periodo')::date;
 select coalesce(jsonb_agg(jsonb_build_object('periodo',p,'seleccionado',p=actual) order by p),'[]'::jsonb)
 into opciones
 from (select c.periodo_pendiente p from public.clientes c where c.id=p_cliente_id
       union select ci.periodo from public.goxion_b2_ciclos ci where ci.cliente_id=p_cliente_id
        and public.goxion_b2_periodo_abierto_v1(p_cliente_id,ci.periodo)) x;
 return q||jsonb_build_object('periodos_disponibles',opciones);
end $f$;
revoke all on function public.goxion_admin_periodos_pago_v1(uuid,date,date) from public,anon,authenticated;
grant execute on function public.goxion_admin_periodos_pago_v1(uuid,date,date) to service_role;
-- Extend the existing external-payment workflow. No new ledger or receipt writer.
-- Service-role only: the Admin Edge function remains the authentication boundary.
create or replace function public.goxion_admin_cotizar_pago_externo_seleccion_v1(
 p_cliente_id uuid,p_fecha_pago date,p_periodo date)
returns jsonb language plpgsql set search_path='' as $f$
declare q jsonb; items jsonb;
begin
 q:=public.goxion_admin_periodos_pago_v1(p_cliente_id,p_fecha_pago,p_periodo);
 select coalesce(jsonb_agg(item||jsonb_build_object(
   'admite_abono',item->>'origen_tipo'='acceso' or (item->>'mora_centavos')::bigint=0,
   'nombre',case when item->>'origen_tipo'='mensual' then 'Ciclo mensual' else cs.nombre end,
   'ordinal',ca.ordinal)
   order by ord),'[]'::jsonb) into items
 from jsonb_array_elements(q->'obligaciones') with ordinality as t(item,ord)
 left join public.goxion_b2_cargos b on item->>'origen_tipo'='acceso' and b.id::text=item->>'origen_id' and b.cliente_id=p_cliente_id
 left join public.cliente_servicios cs on cs.id=b.cliente_servicio_id and cs.cliente_id=p_cliente_id
 left join public.cliente_accesos ca on ca.id=b.cliente_acceso_id and ca.cliente_id=p_cliente_id;
 return q||jsonb_build_object('modo_captura','seleccion_v1','obligaciones',items);
end $f$;
revoke all on function public.goxion_admin_cotizar_pago_externo_seleccion_v1(uuid,date,date) from public,anon,authenticated;
grant execute on function public.goxion_admin_cotizar_pago_externo_seleccion_v1(uuid,date,date) to service_role;


create or replace function public.goxion_admin_cotizar_pago_externo_seleccion_v1(p_cliente_id uuid,p_fecha_pago date)
returns jsonb language sql set search_path='' as $f$
 select public.goxion_admin_cotizar_pago_externo_seleccion_v1(p_cliente_id,p_fecha_pago,null);
$f$;
revoke all on function public.goxion_admin_cotizar_pago_externo_seleccion_v1(uuid,date) from public,anon,authenticated;
grant execute on function public.goxion_admin_cotizar_pago_externo_seleccion_v1(uuid,date) to service_role;

do $patch$
declare src text;
begin
 select pg_get_functiondef('public.goxion_admin_pago_externo_seleccion_v1(uuid,date,date,text,uuid,boolean,jsonb)'::regprocedure) into src;
 if (length(src)-length(replace(src,'public.goxion_admin_cotizar_pago_externo_seleccion_v1(p_cliente_id,p_fecha_pago)','')))<>length('public.goxion_admin_cotizar_pago_externo_seleccion_v1(p_cliente_id,p_fecha_pago)') then
  raise exception 'FIN_FUENTE_SELECCION_DISTINTA';end if;
 execute replace(src,'public.goxion_admin_cotizar_pago_externo_seleccion_v1(p_cliente_id,p_fecha_pago)','public.goxion_admin_cotizar_pago_externo_seleccion_v1(p_cliente_id,p_fecha_pago,p_periodo)');
end $patch$;
