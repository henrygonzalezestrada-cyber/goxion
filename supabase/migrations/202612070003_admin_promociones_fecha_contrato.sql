-- One existing pricing owner. The new dated Admin origin creates an independent contract.
do $patch$
declare f text; old text; replacement text;
begin
 select pg_get_functiondef('public.goxion_adquirir_promocion(uuid,uuid,date,uuid,text)'::regprocedure) into f;
 if md5(f)<>'6d5b3481def53a88713dfbe27fae2c54' then raise exception 'PROMO_OWNER_SOURCE_CHANGED';end if;
 old:=$old$  v_conditions jsonb := '{}'::jsonb;$old$;
 replacement:=$new$  v_conditions jsonb := '{}'::jsonb;
  v_admin_fecha boolean := p_origen='admin-servicios-fecha-v3';
  v_fecha_inicio date; v_fecha_fin date;
  v_today date := (now() at time zone 'America/Mexico_City')::date;
  v_new_contract jsonb; v_fin_state jsonb;$new$;
 if length(f)-length(replace(f,old,''))<>length(old) then raise exception 'PROMO_OWNER_DELTA_FAILED';end if;
 f:=replace(f,old,replacement);
 old:=$old$  if v_existing.id is not null then
    return jsonb_build_object($old$;
 replacement:=$new$  if v_existing.id is not null then
    if v_admin_fecha and (v_existing.cliente_id<>p_cliente_id or v_existing.promocion_id is distinct from p_promocion_id
       or v_existing.origen<>p_origen or (v_existing.condiciones_snapshot->>'fecha_contratacion')::date is distinct from p_periodo_inicio)
    then raise exception 'PROMO_ADMIN_CLAVE_REUTILIZADA';end if;
    return jsonb_build_object(
      'fecha_contratacion',v_existing.condiciones_snapshot->>'fecha_contratacion',
      'fecha_fin_cobertura',v_existing.condiciones_snapshot->>'fecha_fin_cobertura',$new$;
 if length(f)-length(replace(f,old,''))<>length(old) then raise exception 'PROMO_OWNER_DELTA_FAILED';end if;
 f:=replace(f,old,replacement);
 old:=$old$  v_stock := public.goxion_promocion_disponibilidad(p_promocion_id,p_cliente_id);$old$;
 replacement:=$new$  if v_admin_fecha then
    perform 1 from public.servicios s0 join public.promocion_items pi on pi.servicio_id=s0.id
      where pi.promocion_id=p.id order by s0.id for update of s0;
  end if;
  v_stock := public.goxion_promocion_disponibilidad(p_promocion_id,
    case when v_admin_fecha and p.mecanica<>'addon' then null else p_cliente_id end);
  if v_admin_fecha and p.mecanica='addon' and exists(
    select 1 from jsonb_array_elements(v_stock->'items') x
    where x->>'rol'='complemento' and coalesce((x->>'disponibles')::int,0)<=0
  ) then raise exception 'PROMO_ADMIN_SIN_CUPO';end if;$new$;
 if length(f)-length(replace(f,old,''))<>length(old) then raise exception 'PROMO_OWNER_DELTA_FAILED';end if;
 f:=replace(f,old,replacement);
 old:=$old$  v_period := date_trunc('month',v_period)::date;$old$;
 replacement:=$new$  v_period := date_trunc('month',v_period)::date;
  if v_admin_fecha then
    v_fecha_inicio:=p_periodo_inicio;
    if v_fecha_inicio is null or v_fecha_inicio>v_today
       or v_fecha_inicio<(p.inicio at time zone 'America/Mexico_City')::date
       or v_fecha_inicio>(p.fin at time zone 'America/Mexico_City')::date
    then raise exception 'PROMO_ADMIN_FECHA_INVALIDA'; end if;
    v_fecha_fin:=case when p.duracion_tipo='hasta_fin_campana' then (p.fin at time zone 'America/Mexico_City')::date
       else ((date_trunc('month',v_fecha_inicio)::date+make_interval(months=>greatest(1,p.duracion_periodos)))::date + least(extract(day from v_fecha_inicio)::int,extract(day from ((date_trunc('month',v_fecha_inicio)::date+make_interval(months=>greatest(1,p.duracion_periodos)+1))::date-interval '1 day'))::int)-1) end;
    if v_fecha_fin<=v_today or v_fecha_fin<=v_fecha_inicio then raise exception 'PROMO_ADMIN_COBERTURA_FINALIZADA';end if;
    if exists(select 1 from public.goxion_b2_regimen_cliente where cliente_id=c.id and activo)
      or exists(select 1 from public.goxion_b2_ciclos where cliente_id=c.id and estado='pendiente')
    then raise exception 'PROMO_ADMIN_CALENDARIO_REQUIERE_CONCILIACION';end if;
    v_fin_state:=public.goxion_estado_financiero(c.id);
    if coalesce(v_fin_state->>'periodo','') !~ '^[0-9]{4}-[0-9]{2}' then raise exception 'PROMO_ADMIN_PERIODO_CAMBIO';end if;
    v_period:=(left(v_fin_state->>'periodo',7)||'-01')::date;
    if v_period<date_trunc('month',v_today)::date or
        (c.periodo_pendiente is not null and v_period<c.periodo_pendiente)
    then raise exception 'PROMO_ADMIN_PERIODO_CAMBIO';end if;
    if v_fin_state->>'esta_pagado_periodo'='true' then v_period:=(v_period+interval '1 month')::date;end if;
  end if;$new$;
 if length(f)-length(replace(f,old,''))<>length(old) then raise exception 'PROMO_OWNER_DELTA_FAILED';end if;
 f:=replace(f,old,replacement);
 old:=$old$      'adquirida_at',now(),$old$;
 replacement:=$new$      'adquirida_at',now(),
      'fecha_contratacion',v_fecha_inicio,
      'fecha_fin_cobertura',v_fecha_fin,$new$;
 if length(f)-length(replace(f,old,''))<>length(old) then raise exception 'PROMO_OWNER_DELTA_FAILED';end if;
 f:=replace(f,old,replacement);
 old:=$old$    cs := null;
    select x.* into cs$old$;
 replacement:=$new$    cs := null;
    v_affects := case when p.mecanica='addon' then it.rol='complemento' else true end;
    if v_admin_fecha and v_affects then
      v_new_contract:=public.goxion_alta_servicio_admin_v1(gen_random_uuid(),p_cliente_id,s.id,s.precio);
      select * into strict cs from public.cliente_servicios where id=(v_new_contract->'servicio'->>'id')::uuid;
      v_created:=true;
    else
    select x.* into cs$new$;
 if length(f)-length(replace(f,old,''))<>length(old) then raise exception 'PROMO_OWNER_DELTA_FAILED';end if;
 f:=replace(f,old,replacement);
 old:=$old$    v_affects := case when p.mecanica='addon' then it.rol='complemento' else true end;

    if v_affects and exists($old$;
 replacement:=$new$    end if; -- dated independent contract or original assignment
    v_affects := case when p.mecanica='addon' then it.rol='complemento' else true end;

    if v_affects and exists($new$;
 if length(f)-length(replace(f,old,''))<>length(old) then raise exception 'PROMO_OWNER_DELTA_FAILED';end if;
 f:=replace(f,old,replacement);
 old:=$old$    'periodo_inicio',v_period,
    'periodo_fin',v_period_fin,$old$;
 replacement:=$new$    'periodo_inicio',v_period,
    'periodo_fin',v_period_fin,
    'fecha_contratacion',v_fecha_inicio,
    'fecha_fin_cobertura',v_fecha_fin,$new$;
 if length(f)-length(replace(f,old,''))<>length(old) then raise exception 'PROMO_OWNER_DELTA_FAILED';end if;
 f:=replace(f,old,replacement);
 execute f;
end $patch$;
create or replace function public.goxion_admin_adquirir_promocion_fecha_v1(
 p_cliente_id uuid,p_promocion_id uuid,p_fecha_contratacion date,p_operation_id uuid,p_revision int
) returns jsonb language plpgsql security invoker set search_path='' as $f$
declare c public.clientes%rowtype;p public.promociones_catalogo%rowtype;a public.promocion_adquisiciones%rowtype;
begin
 if p_cliente_id is null or p_promocion_id is null or p_fecha_contratacion is null
 or p_operation_id is null or p_revision is null or p_revision<1 then raise exception 'PROMO_ADMIN_DATOS_INVALIDOS';end if;
 select * into c from public.clientes where id=p_cliente_id for update;
 if c.id is null then raise exception 'PROMO_ADMIN_CLIENTE_NO_DISPONIBLE';end if;
 select * into a from public.promocion_adquisiciones where operation_id=p_operation_id;
 if a.id is not null then
   if a.cliente_id<>p_cliente_id or a.promocion_id is distinct from p_promocion_id or a.promocion_revision_snapshot<>p_revision
     or a.origen<>'admin-servicios-fecha-v3' or (a.condiciones_snapshot->>'fecha_contratacion')::date is distinct from p_fecha_contratacion
   then raise exception 'PROMO_ADMIN_CLAVE_REUTILIZADA';end if;
   return public.goxion_adquirir_promocion(p_cliente_id,p_promocion_id,p_fecha_contratacion,p_operation_id,'admin-servicios-fecha-v3');
 end if;
 if c.estado='suspendido' or coalesce(c.pago_en_revision,false)
 or exists(select 1 from public.goxion_b2_comprobantes where cliente_id=p_cliente_id and estado='reportado')
 or coalesce((public.goxion_legal_estado_acceso(p_cliente_id)->>'bloquea_operaciones')::boolean,false)
 then raise exception 'PROMO_ADMIN_CLIENTE_NO_DISPONIBLE';end if;
 select * into p from public.promociones_catalogo where id=p_promocion_id for share;
 if p.id is null or p.revision is distinct from p_revision then raise exception 'PROMO_ADMIN_OFERTA_CAMBIO';end if;
 return public.goxion_adquirir_promocion(p_cliente_id,p_promocion_id,p_fecha_contratacion,p_operation_id,'admin-servicios-fecha-v3');
end $f$;
revoke all on function public.goxion_admin_adquirir_promocion_fecha_v1(uuid,uuid,date,uuid,int) from public,anon,authenticated;
grant execute on function public.goxion_admin_adquirir_promocion_fecha_v1(uuid,uuid,date,uuid,int) to service_role;
-- Scope the read to the authenticated account, or all contracts in Admin only.
create or replace function public.goxion_promociones_vigencia_contratos_v1(p_cliente_id uuid default null)
returns jsonb language sql stable security invoker set search_path='' as $f$
 select coalesce(jsonb_object_agg(x.contrato::text,x.promocion),'{}'::jsonb)
 from (
  select distinct on (i.cliente_servicio_id) i.cliente_servicio_id contrato,
     jsonb_build_object('id',a.id,'nombre',a.nombre_snapshot,
       'fecha_contratacion',a.condiciones_snapshot->>'fecha_contratacion',
       'fecha_fin',a.condiciones_snapshot->>'fecha_fin_cobertura',
       'periodos',a.periodos_totales,'precio_total',a.condiciones_snapshot->'precio_total_promocion',
       'estado',case when (a.condiciones_snapshot->>'fecha_fin_cobertura')::date<=(now() at time zone 'America/Mexico_City')::date then 'finalizada' else 'vigente' end) promocion
    from public.promocion_adquisiciones a
    join public.promocion_adquisicion_items i on i.adquisicion_id=a.id and i.afecta_precio
    join public.cliente_servicios cs on cs.id=i.cliente_servicio_id and cs.activo and cs.cliente_id=a.cliente_id
    where (p_cliente_id is null or a.cliente_id=p_cliente_id)
      and a.estado in ('activa','finalizada') and a.origen='admin-servicios-fecha-v3'
      and a.condiciones_snapshot->>'fecha_contratacion' is not null
      and a.condiciones_snapshot->>'fecha_fin_cobertura' is not null
    order by i.cliente_servicio_id,a.created_at desc,a.id
 ) x
$f$;
revoke all on function public.goxion_promociones_vigencia_contratos_v1(uuid) from public,anon,authenticated;
grant execute on function public.goxion_promociones_vigencia_contratos_v1(uuid) to service_role;
