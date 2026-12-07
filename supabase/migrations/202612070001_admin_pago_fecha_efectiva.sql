-- Admin only: date-aware quote from the canonical financial engine.
-- Actual cash date is auditable in goxion_admin_pagos_externos_v1. Capture
-- timestamps and pre-existing approved payments are not rewritten.
create or replace function public.goxion_admin_cotizar_pago_externo_fecha_v1(p_cliente_id uuid,p_fecha_pago date)
returns jsonb language plpgsql set search_path='' as $f$
declare
 hoy date:=(now() at time zone 'America/Mexico_City')::date;
 q_actual jsonb; q_fecha jsonb; v_periodo date; v_ciclo uuid;
begin
 if p_fecha_pago is null or p_fecha_pago>hoy then
  raise exception 'FIN_FECHA_PAGO_INVALIDA';end if;
 -- Keep all authorization, legal and pending-proof guards of the official route.
 q_actual:=public.goxion_admin_cotizar_pago_externo_v1(p_cliente_id);
 v_periodo:=(q_actual->>'periodo')::date;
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
  if v_ciclo is null then raise exception 'FIN_FECHA_REQUIERE_CONCILIACION';end if;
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
revoke all on function public.goxion_admin_cotizar_pago_externo_fecha_v1(uuid,date) from public,anon,authenticated;
grant execute on function public.goxion_admin_cotizar_pago_externo_fecha_v1(uuid,date) to service_role;

-- The writer remains the one canonical owner. Only the audited external
-- payment wrapper may use the corroborated historical financial date.
-- Guard source fingerprints so unrelated private code cannot be overwritten.
do $patch$
declare src text;
begin
 select string_agg(btrim(x), E'\n' order by ord) into src
 from regexp_split_to_table(rtrim(pg_get_functiondef('goxion_motor.aprobar_con_efectos_v1(uuid,date,text,uuid,uuid,bigint,bigint,date,boolean,text,text)'::regprocedure),E'\n'),E'\n') with ordinality as t(x,ord);
 if md5(src)<>'fa77d4be320e1ae6bf9e07afb1b9837f' then raise exception 'FIN_MOTOR_FUENTE_DISTINTA';end if;
 src:=replace(src,$old$if p_fecha_snapshot is distinct from
(now() at time zone 'America/Mexico_City')::date then$old$,$new$if p_fecha_snapshot is distinct from (now() at time zone 'America/Mexico_City')::date
and not (p_fecha_snapshot between p_periodo and (now() at time zone 'America/Mexico_City')::date
and p_actor='admin:pago-externo-v1'
and coalesce(current_setting('goxion.pago_externo_atestacion',true),'')=
p_cliente_id::text||'|'||p_periodo::text||'|'||p_fecha_snapshot::text) then$new$);
 src:=replace(src,$old$v_hoy date:=(now() at time zone 'America/Merida')::date;$old$,$new$v_hoy date:=case when p_actor='admin:pago-externo-v1'
and coalesce(current_setting('goxion.pago_externo_atestacion',true),'')=
p_cliente_id::text||'|'||p_periodo::text||'|'||p_fecha_snapshot::text
then p_fecha_snapshot else (now() at time zone 'America/Merida')::date end;$new$);
 -- The approval timestamp is capture time; the amount was computed as of
 -- the actual date, separately recorded by the external-payment audit.
 src:=replace(src,$old$v_principal_pago,v_mora_pago,v_hoy,coalesce(p_nota,''));$old$,$new$v_principal_pago,v_mora_pago,(now() at time zone 'America/Merida')::date,coalesce(p_nota,''));$new$);
 if position('goxion.pago_externo_atestacion' in src)=0 then raise exception 'FIN_MOTOR_DELTA_INVALIDO';end if;
 execute src;
end $patch$;

do $patch$
declare src text;
begin
 select string_agg(btrim(x), E'\n' order by ord) into src
 from regexp_split_to_table(rtrim(pg_get_functiondef('public.goxion_admin_pago_externo_v1(uuid,date,bigint,date,text,uuid,boolean)'::regprocedure),E'\n'),E'\n') with ordinality as t(x,ord);
 if md5(src)<>'e1852b6fcbb0078ae95e2b3e19221551' then raise exception 'FIN_PAGO_EXTERNO_FUENTE_DISTINTA';end if;
 src:=replace(src,$old$q:=public.goxion_admin_cotizar_pago_externo_v1(p_cliente_id);$old$,$new$q:=public.goxion_admin_cotizar_pago_externo_fecha_v1(p_cliente_id,p_fecha_pago);$new$);
 src:=replace(src,$old$for item in select value from jsonb_array_elements(q->'obligaciones')$old$,$new$perform set_config('goxion.pago_externo_atestacion',p_cliente_id::text||'|'||p_periodo::text||'|'||p_fecha_pago::text,true);
for item in select value from jsonb_array_elements(q->'obligaciones')$new$);
 src:=replace(src,$old$v_saldo,v_saldo,hoy,p_fecha_pago<=((item->>'vencimiento')::date),$old$,$new$v_saldo,v_saldo,p_fecha_pago,p_fecha_pago<=((item->>'vencimiento')::date),$new$);
 src:=replace(src,$old$if v_aplicado<>p_monto_centavos or jsonb_array_length(ops)=0 then$old$,$new$perform set_config('goxion.pago_externo_atestacion','',true);
if v_aplicado<>p_monto_centavos or jsonb_array_length(ops)=0 then$new$);
 if position('goxion_admin_cotizar_pago_externo_fecha_v1' in src)=0 then raise exception 'FIN_PAGO_EXTERNO_DELTA_INVALIDO';end if;
 execute src;
end $patch$;
