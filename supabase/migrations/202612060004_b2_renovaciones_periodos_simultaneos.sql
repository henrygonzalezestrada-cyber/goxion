-- Candidato; desplegar únicamente junto al lector y escritor certificados.
-- El ciclo adelantado conserva su periodo propio. No modifica pagos previos.
alter table public.goxion_b2_ciclos add column if not exists renovacion_anticipada boolean not null default false;
create table if not exists goxion_motor.renovaciones_anticipadas_control (
 singleton boolean primary key default true check (singleton),
 habilitado boolean not null default false
);
alter table goxion_motor.renovaciones_anticipadas_control enable row level security;
revoke all on goxion_motor.renovaciones_anticipadas_control from public,anon,authenticated,service_role;
insert into goxion_motor.renovaciones_anticipadas_control(singleton,habilitado) values(true,false) on conflict do nothing;

create or replace function public.goxion_b2_periodo_abierto_v1(p_cliente uuid,p_periodo date)
returns boolean language sql stable set search_path='' as $f$
 select exists(
  select 1 from public.clientes c
  join public.goxion_b2_regimen_cliente r on r.cliente_id=c.id and r.activo
  join public.goxion_b2_ciclos ci on ci.cliente_id=c.id and ci.periodo=p_periodo and ci.estado='pendiente'
  where c.id=p_cliente and c.estado<>'suspendido' and
  (p_periodo=c.periodo_pendiente or
   (ci.renovacion_anticipada and p_periodo=(c.periodo_pendiente+interval '1 month')::date
    and exists(select 1 from public.goxion_b2_ciclos prev
      where prev.cliente_id=c.id and prev.periodo=c.periodo_pendiente
      and prev.estado='pendiente')))
 );
$f$;

-- A benefit that needs period-specific allocation must not be guessed or
-- discarded. These are the very same sources used by the B2 financial owner.
create or replace function public.goxion_b2_anticipado_sin_beneficios_v1(p_cliente uuid,p_periodo date)
returns boolean language sql stable set search_path='' as $f$
 select coalesce((public.goxion_promociones_periodo(p_cliente,p_periodo)->>'total_ahorro')::numeric,0)=0
 and not exists(select 1 from public.descuentos_especiales where cliente_id=p_cliente and activo and monto>0)
 and not exists(select 1 from public.trato_justo_compensaciones where cliente_id=p_cliente and periodo=p_periodo and activo and monto>0)
 and not exists(select 1 from public.beneficios_programados where cliente_id=p_cliente and activo
  and periodo_inicio<=p_periodo and (modo<>'periodos_fijos' or p_periodo<(periodo_inicio+make_interval(months=>periodos_total))::date))
 and not exists(select 1 from public.goxion_b2_atribuciones_comerciales where cliente_id=p_cliente and periodo=p_periodo);
$f$;

create or replace function public.goxion_b2_preparar_renovacion_anticipada_v1(p_cliente uuid)
returns jsonb language plpgsql security definer set search_path='' as $f$
declare
 v_cli record; v_old record; v_p date; v_hoy date:=(now() at time zone 'America/Mexico_City')::date;
 v_plan jsonb; v_id uuid; v_count integer; v_created integer;
begin
 if not exists(select 1 from goxion_motor.renovaciones_anticipadas_control where singleton and habilitado) then
  return jsonb_build_object('ok',true,'creado',false,'habilitado',false);end if;
 select * into v_cli from public.clientes where id=p_cliente for update;
 if not found or v_cli.estado='suspendido' or v_cli.pago_en_revision then
  return jsonb_build_object('ok',false,'codigo','RENOVACION_NO_ELEGIBLE');end if;
 if coalesce((public.goxion_legal_estado_acceso(p_cliente)->>'bloquea_operaciones')::boolean,false) then
  return jsonb_build_object('ok',false,'codigo','TERMINOS_RECHAZADOS');end if;
 select * into v_old from public.goxion_b2_ciclos where cliente_id=p_cliente and periodo=v_cli.periodo_pendiente and estado='pendiente' for update;
 if not found then return jsonb_build_object('ok',true,'creado',false);end if;
 v_p:=(v_old.periodo+interval '1 month')::date;
 if exists(select 1 from public.goxion_b2_ciclos where cliente_id=p_cliente and periodo=v_p) then
  return jsonb_build_object('ok',true,'creado',false,'repetida',true);end if;
 v_plan:=public.goxion_b2_renovaciones_independientes_preflight_v1(p_cliente,v_hoy);
 if v_plan->>'ok' is distinct from 'true' or jsonb_array_length(v_plan->'renovaciones_pendientes_preparacion')=0 then
  return jsonb_build_object('ok',true,'creado',false);end if;
 -- Prior loyalty is definitively lost; a future loyalty amount is not inferred.
 if not (v_old.lealtad_perdida or exists(select 1 from public.goxion_b2_cargos b
  where b.ciclo_id=v_old.id and not b.liquidado and b.fecha_vencimiento<v_hoy
  and not exists(select 1 from public.goxion_b2_prorrogas pr where pr.ciclo_id=b.ciclo_id
    and pr.fecha_original=b.fecha_vencimiento and pr.estado='aprobada' and pr.fecha_pactada>=v_hoy))) then
  return jsonb_build_object('ok',false,'codigo','RENOVACION_LEALTAD_PENDIENTE');end if;
 if not public.goxion_b2_anticipado_sin_beneficios_v1(p_cliente,v_p) then
  return jsonb_build_object('ok',false,'codigo','RENOVACION_BENEFICIO_REQUIERE_CONCILIACION');end if;
 if exists(select 1 from public.pagos p where p.cliente_id=p_cliente and public.goxion_periodo_pago_canonico(p.periodo)=v_p)
 or exists(select 1 from public.pagos_parciales p where p.cliente_id=p_cliente and p.periodo=v_p and p.activo)
 or exists(select 1 from public.goxion_b2_cargos b where b.cliente_id=p_cliente and b.periodo<>v_old.periodo and not b.liquidado) then
  return jsonb_build_object('ok',false,'codigo','RENOVACION_PERIODO_NO_CONCILIADO');end if;
 -- Prepare the whole upcoming cycle, like normal B2. Only due lines are
 -- included in the exigible balance; other lines retain their future dates.
 perform 1 from public.goxion_calendario_accesos where cliente_id=p_cliente for share;
 select count(*) into v_count from public.cliente_accesos a join public.cliente_servicios s
 on s.id=a.cliente_servicio_id and s.activo and s.cliente_id=p_cliente
 where a.cliente_id=p_cliente and a.activo;
 if v_count<2 or exists(select 1 from public.cliente_servicios s where s.cliente_id=p_cliente and s.activo
 and round(s.monto*100)::bigint is distinct from
 (select coalesce(sum(cal.precio_centavos),0) from public.goxion_calendario_accesos cal
 join public.cliente_accesos a on a.id=cal.cliente_acceso_id and a.activo
 where cal.cliente_servicio_id=s.id and cal.estado='verificado')) then
  return jsonb_build_object('ok',false,'codigo','RENOVACION_PRECIO_NO_CONCILIADO');end if;
 if (select count(*) from public.cliente_accesos a join public.cliente_servicios s
 on s.id=a.cliente_servicio_id and s.activo and s.cliente_id=p_cliente
 join public.goxion_calendario_accesos cal on cal.cliente_acceso_id=a.id and cal.estado='verificado' and cal.revision>0
 join public.goxion_b2_cargos b on b.ciclo_id=v_old.id and b.cliente_acceso_id=a.id
 and b.base_centavos=cal.precio_centavos and cal.revision>=b.calendario_revision
 and extract(day from b.fecha_vencimiento)::int=least(cal.dia_corte,
  extract(day from (date_trunc('month',b.fecha_vencimiento)+interval '1 month - 1 day'))::int)
 where a.cliente_id=p_cliente and a.activo
 and cal.cobertura_hasta=b.fecha_vencimiento
 and public.goxion_b2_proxima_renovacion(b.fecha_vencimiento,cal.dia_corte)>=v_p
 and public.goxion_b2_proxima_renovacion(b.fecha_vencimiento,cal.dia_corte)<(v_p+interval '1 month')::date)<>v_count then
  return jsonb_build_object('ok',false,'codigo','RENOVACION_CALENDARIO_NO_CONCILIADO');end if;
 insert into public.goxion_b2_ciclos(cliente_id,periodo,nivel_lealtad,porcentaje_lealtad,racha_inicio,fuentes_fecha_snapshot,renovacion_anticipada)
 values(p_cliente,v_p,0,0,0,v_hoy,true) returning id into v_id;
 insert into public.goxion_b2_cargos(ciclo_id,cliente_id,cliente_servicio_id,cliente_acceso_id,periodo,fecha_vencimiento,
 calendario_revision,base_centavos,descuento_original_centavos,descuento_vigente_centavos,principal_pendiente_centavos,mora_calculada_hasta)
 select v_id,p_cliente,b.cliente_servicio_id,b.cliente_acceso_id,v_p,
 public.goxion_b2_proxima_renovacion(b.fecha_vencimiento,cal.dia_corte),cal.revision,cal.precio_centavos,0,0,cal.precio_centavos,
 public.goxion_b2_proxima_renovacion(b.fecha_vencimiento,cal.dia_corte)
 from public.goxion_b2_cargos b join public.cliente_accesos a on a.id=b.cliente_acceso_id and a.activo
 join public.cliente_servicios s on s.id=b.cliente_servicio_id and s.activo
 join public.goxion_calendario_accesos cal on cal.cliente_acceso_id=a.id
 where b.ciclo_id=v_old.id;
 get diagnostics v_created=row_count;
 if v_created<>v_count then raise exception 'RENOVACION_CANTIDAD_NO_CONCILIADA';end if;
 return jsonb_build_object('ok',true,'creado',true,'ciclo_id',v_id,'periodo',v_p);
end $f$;
revoke all on function public.goxion_b2_periodo_abierto_v1(uuid,date),public.goxion_b2_anticipado_sin_beneficios_v1(uuid,date),public.goxion_b2_preparar_renovacion_anticipada_v1(uuid) from public,anon,authenticated;
grant execute on function public.goxion_b2_periodo_abierto_v1(uuid,date),public.goxion_b2_anticipado_sin_beneficios_v1(uuid,date),public.goxion_b2_preparar_renovacion_anticipada_v1(uuid) to service_role;


CREATE OR REPLACE FUNCTION public.goxion_b2_fuentes_comerciales(p_cliente_id uuid, p_periodo date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare f jsonb;claims jsonb:='[]'::jsonb; x jsonb;
 v_asof date:=(now() at time zone 'America/Merida')::date;
 ref uuid; cents integer;scope jsonb;total bigint;expected bigint;
begin
 if p_cliente_id is null or p_periodo is null or p_periodo<>date_trunc('month',p_periodo)::date
 then raise exception 'ATRIBUCION_PERIODO_INVALIDO';end if;
 if exists(select 1 from public.goxion_b2_ciclos ci join public.clientes c on c.id=ci.cliente_id
  where ci.cliente_id=p_cliente_id and ci.periodo=p_periodo and ci.renovacion_anticipada
  and c.periodo_pendiente<>p_periodo and public.goxion_b2_periodo_abierto_v1(p_cliente_id,p_periodo)) then
  if not public.goxion_b2_anticipado_sin_beneficios_v1(p_cliente_id,p_periodo) then
   return jsonb_build_object('ok',false,'codigo','RENOVACION_BENEFICIO_REQUIERE_CONCILIACION');end if;
  return jsonb_build_object('ok',true,'codigo','FUENTES_CONCILIADAS','fuentes','[]'::jsonb,
   'total_centavos',0,'oficial_centavos',0,'lealtad_oficial_centavos',0,'base_bloqueada_lealtad_centavos',0,'cobrable',false);
 end if;
 if not exists(select 1 from public.clientes
  where id=p_cliente_id and periodo_pendiente=p_periodo)
 then return jsonb_build_object('ok',false,'codigo','PERIODO_NO_PENDIENTE');end if;
 select c.fuentes_fecha_snapshot into v_asof
 from public.goxion_b2_ciclos c
 where c.cliente_id=p_cliente_id and c.periodo=p_periodo
   and c.fuentes_fecha_snapshot is not null;
 v_asof=coalesce(v_asof,(now() at time zone 'America/Merida')::date);
 f=public.goxion_estado_financiero(p_cliente_id,v_asof);
 if left(coalesce(f->>'periodo',''),7)<>to_char(p_periodo,'YYYY-MM')
 then return jsonb_build_object('ok',false,'codigo','MOTOR_NO_CONCILIADO');end if;
 for x in select value from jsonb_array_elements(coalesce(f->'promociones'->'detalles','[]'::jsonb)) loop
  ref=nullif(coalesce(x->>'adquisicion_id',x->>'asignacion_id'),'')::uuid;
  cents=round(coalesce((x->>'ahorro')::numeric,0)*100)::integer;
  if cents<=0 then continue;end if;
  if ref is null then raise exception 'PROMOCION_SIN_ID';end if;
  if x->>'fuente'='adquisicion_inmutable' then
   select coalesce(jsonb_agg(distinct y.value->>'cliente_servicio_id'),'[]'::jsonb) into scope
   from jsonb_array_elements(coalesce(x->'items','[]'::jsonb)) y
   where y.value->>'cliente_servicio_id' is not null and
    coalesce((y.value->>'afecta_precio')::boolean,false);
  else scope=case when x->>'cliente_servicio_id' is null then '[]'::jsonb
   else jsonb_build_array(x->>'cliente_servicio_id') end;end if;
  if jsonb_array_length(scope)=0 then raise exception 'PROMOCION_SIN_SERVICIO';end if;
  claims=claims||jsonb_build_array(jsonb_build_object(
   'fuente','promocion','referencia_id',ref,'monto_centavos',cents,
   'concepto',coalesce(x->>'promocion','Promoción'),'servicios_destino',scope,
   'bloqueo_lealtad',x->'acumulacion'->>'lealtad'));
 end loop;
 for x in select value from jsonb_array_elements(coalesce(f->'descuentos'->'detalles','[]'::jsonb)) loop
  if x->>'tipo' not in ('especial','trato_justo') then continue;end if;
  ref=nullif(x->>'id','')::uuid;
  cents=round(coalesce((x->>'monto')::numeric,0)*100)::integer;
  if cents<=0 then continue;end if;
  if ref is null then raise exception 'DESCUENTO_SIN_ID';end if;
  scope=case when x->>'tipo'='trato_justo' and x->>'cliente_servicio_id' is not null
   then jsonb_build_array(x->>'cliente_servicio_id') else '[]'::jsonb end;
  claims=claims||jsonb_build_array(jsonb_build_object('fuente',x->>'tipo',
   'referencia_id',ref,'monto_centavos',cents,
   'concepto',coalesce(x->>'concepto',x->>'tipo'),'servicios_destino',scope));
 end loop;
 for x in select value from jsonb_array_elements(coalesce(f->'beneficios_programados','[]'::jsonb)) loop
  ref=nullif(x->>'id','')::uuid;
  cents=round(coalesce((x->>'monto')::numeric,0)*100)::integer;
  if cents<=0 then continue;end if;
  if ref is null then raise exception 'BENEFICIO_SIN_ID';end if;
  claims=claims||jsonb_build_array(jsonb_build_object(
   'fuente','programado','referencia_id',ref,'monto_centavos',cents,
   'concepto',coalesce(x->>'concepto','Beneficio'),'origen',x->>'origen',
   'servicios_destino','[]'::jsonb));
 end loop;
 select coalesce(sum((z.value->>'monto_centavos')::bigint),0) into total
 from jsonb_array_elements(claims) z;
 expected=round(100*(coalesce((f->'descuentos'->>'promociones')::numeric,0)
 +coalesce((f->'descuentos'->>'especiales')::numeric,0)
 +coalesce((f->'descuentos'->>'trato_justo')::numeric,0)
 +coalesce((f->'descuentos'->>'programados')::numeric,0)))::bigint;
 return jsonb_build_object('ok',total=expected,
  'codigo',case when total=expected then 'FUENTES_CONCILIADAS' else 'FUENTES_NO_CUADRAN' end,
  'fuentes',claims,'total_centavos',total,'oficial_centavos',expected,
  'subtotal_centavos',round(coalesce((f->>'subtotal')::numeric,0)*100)::bigint,
  'lealtad_oficial_centavos',round(coalesce((f->'descuentos'->>'lealtad')::numeric,0)*100)::bigint,
  'base_bloqueada_lealtad_centavos',round(coalesce(
    (f->'promociones'->'stacking'->>'base_bloqueada_lealtad')::numeric,0)*100)::bigint,
  'cobrable',false);
end $function$;

do $patch$
declare src text; closure text;
begin
 select string_agg(btrim(x), E'\n' order by ord) into src from regexp_split_to_table(rtrim(pg_get_functiondef('goxion_motor.cotizar_obligaciones_v1(uuid,date)'::regprocedure),E'\n'), E'\n') with ordinality as t(x,ord);
 if md5(src)<>'d92851b5e9a131ec01de32c8ed211b88' then raise exception 'RENOVACION_FUENTE_DISTINTA: cotizar_obligaciones_v1';end if;

 if position($delta$'codigo','COTIZACION_UNICA_VERIFICADA',
'cliente_id',p_cliente_id,'periodo',v_cliente.periodo_pendiente,
'fecha_calculo',p_hoy,$delta$ in src)=0 then raise exception 'RENOVACION_DELTA_ANCLA';end if;
 src:=replace(src,$delta$'codigo','COTIZACION_UNICA_VERIFICADA',
'cliente_id',p_cliente_id,'periodo',v_cliente.periodo_pendiente,
'fecha_calculo',p_hoy,$delta$,$delta$'codigo','COTIZACION_UNICA_VERIFICADA',
'cliente_id',p_cliente_id,'periodo',coalesce(p_periodo,v_cliente.periodo_pendiente),
'fecha_calculo',p_hoy,$delta$);
 if position($delta$select * into v_ciclo from public.goxion_b2_ciclos ci
where ci.cliente_id=p_cliente_id and ci.periodo=v_cliente.periodo_pendiente;
if (v_b2 and v_ciclo.id is null)$delta$ in src)=0 then raise exception 'RENOVACION_DELTA_ANCLA';end if;
 src:=replace(src,$delta$select * into v_ciclo from public.goxion_b2_ciclos ci
where ci.cliente_id=p_cliente_id and ci.periodo=v_cliente.periodo_pendiente;
if (v_b2 and v_ciclo.id is null)$delta$,$delta$select * into v_ciclo from public.goxion_b2_ciclos ci
where ci.cliente_id=p_cliente_id and ci.periodo=coalesce(p_periodo,v_cliente.periodo_pendiente);
if p_periodo is not null and p_periodo<>v_cliente.periodo_pendiente and not public.goxion_b2_periodo_abierto_v1(p_cliente_id,p_periodo) then
return jsonb_build_object('ok',false,'codigo','PERIODO_NO_CONCILIADO','cobrable',false);end if;
if (v_b2 and v_ciclo.id is null)$delta$);
 if position($delta$and b.periodo<>v_cliente.periodo_pendiente
and not b.liquidado$delta$ in src)=0 then raise exception 'RENOVACION_DELTA_ANCLA';end if;
 src:=replace(src,$delta$and b.periodo<>v_cliente.periodo_pendiente
and not b.liquidado$delta$,$delta$and b.periodo<>v_cliente.periodo_pendiente
and not public.goxion_b2_periodo_abierto_v1(p_cliente_id,b.periodo)
and not b.liquidado$delta$);
 if position($delta$CREATE OR REPLACE FUNCTION goxion_motor.cotizar_obligaciones_v1(p_cliente_id uuid, p_hoy date DEFAULT ((now() AT TIME ZONE 'America/Mexico_City'::text))::date)
RETURNS jsonb$delta$ in src)=0 then raise exception 'RENOVACION_DELTA_ANCLA';end if;
 src:=replace(src,$delta$CREATE OR REPLACE FUNCTION goxion_motor.cotizar_obligaciones_v1(p_cliente_id uuid, p_hoy date DEFAULT ((now() AT TIME ZONE 'America/Mexico_City'::text))::date)
RETURNS jsonb$delta$,$delta$CREATE OR REPLACE FUNCTION goxion_motor.cotizar_obligaciones_periodo_v1(p_cliente_id uuid,p_hoy date,p_periodo date)
RETURNS jsonb$delta$);
 if md5(src)<>'f97c817ba5841ccfb0771a556acc4a38' then raise exception 'RENOVACION_DELTA_INVALIDO: cotizar_obligaciones_v1';end if;
 execute src;
end $patch$;

create or replace function goxion_motor.cotizar_obligaciones_v1(p_cliente_id uuid,p_hoy date default ((now() at time zone 'America/Mexico_City')::date))
returns jsonb language sql stable set search_path='' as $f$
 select goxion_motor.cotizar_obligaciones_periodo_v1(p_cliente_id,p_hoy,null);
$f$;

do $patch$
declare src text; closure text;
begin
 select string_agg(btrim(x), E'\n' order by ord) into src from regexp_split_to_table(rtrim(pg_get_functiondef('goxion_motor.sincronizar_obligaciones_cliente_v1(uuid,date)'::regprocedure),E'\n'), E'\n') with ordinality as t(x,ord);
 if md5(src)<>'f422b68dfd545ea02dbb5315fda1fadf' then raise exception 'RENOVACION_FUENTE_DISTINTA: sincronizar_obligaciones_cliente_v1';end if;

 if position($delta$if not found then raise exception 'MOTOR_V1_SNAPSHOT_CLIENTE_INEXISTENTE';end if;
v_q:=goxion_motor.cotizar_obligaciones_v1(p_cliente_id,p_hoy);
if v_q->>'ok' is distinct from 'true'$delta$ in src)=0 then raise exception 'RENOVACION_DELTA_ANCLA';end if;
 src:=replace(src,$delta$if not found then raise exception 'MOTOR_V1_SNAPSHOT_CLIENTE_INEXISTENTE';end if;
v_q:=goxion_motor.cotizar_obligaciones_v1(p_cliente_id,p_hoy);
if v_q->>'ok' is distinct from 'true'$delta$,$delta$if not found then raise exception 'MOTOR_V1_SNAPSHOT_CLIENTE_INEXISTENTE';end if;
v_periodo:=coalesce(p_periodo,v_periodo);
v_q:=goxion_motor.cotizar_obligaciones_periodo_v1(p_cliente_id,p_hoy,v_periodo);
if v_q->>'ok' is distinct from 'true'$delta$);
 if position($delta$CREATE OR REPLACE FUNCTION goxion_motor.sincronizar_obligaciones_cliente_v1(p_cliente_id uuid, p_hoy date)
RETURNS jsonb$delta$ in src)=0 then raise exception 'RENOVACION_DELTA_ANCLA';end if;
 src:=replace(src,$delta$CREATE OR REPLACE FUNCTION goxion_motor.sincronizar_obligaciones_cliente_v1(p_cliente_id uuid, p_hoy date)
RETURNS jsonb$delta$,$delta$CREATE OR REPLACE FUNCTION goxion_motor.sincronizar_obligaciones_periodo_v1(p_cliente_id uuid,p_hoy date,p_periodo date)
RETURNS jsonb$delta$);
 if md5(src)<>'e69c8821c1646fecf42c54352e8a319e' then raise exception 'RENOVACION_DELTA_INVALIDO: sincronizar_obligaciones_cliente_v1';end if;
 execute src;
end $patch$;

create or replace function goxion_motor.sincronizar_obligaciones_cliente_v1(p_cliente_id uuid,p_hoy date)
returns jsonb language sql set search_path='' as $f$
 select goxion_motor.sincronizar_obligaciones_periodo_v1(p_cliente_id,p_hoy,null);
$f$;

CREATE OR REPLACE FUNCTION public.goxion_b2_congelar_calendario_en_ciclo()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_access uuid;
begin
 v_access=case when tg_op='DELETE' then old.cliente_acceso_id
   else new.cliente_acceso_id end;
 if not exists (
  select 1 from public.goxion_b2_cargos b
  join public.goxion_b2_ciclos ciclo on ciclo.id=b.ciclo_id
  join public.goxion_b2_regimen_cliente reg on reg.cliente_id=b.cliente_id
  where b.cliente_acceso_id=v_access
   and reg.activo and ciclo.estado='pendiente'
 ) then return case when tg_op='DELETE' then old else new end;end if;
 if tg_op='DELETE' then
  raise exception 'CALENDARIO_B2_EN_COBRO: no borrar fecha pendiente';end if;
 if new.cliente_acceso_id is distinct from old.cliente_acceso_id
   or new.cliente_servicio_id is distinct from old.cliente_servicio_id
   or new.cliente_id is distinct from old.cliente_id
   or (new.cobertura_hasta is distinct from old.cobertura_hasta and not (
   new.actualizado_por='b2:renovacion_acreditada' and exists(
    select 1 from public.goxion_b2_cargos b
    join public.goxion_b2_ciclos ci on ci.id=b.ciclo_id and ci.renovacion_anticipada and ci.estado='pendiente'
    join public.goxion_b2_cargos prev on prev.cliente_acceso_id=b.cliente_acceso_id and prev.periodo=(b.periodo-interval '1 month')::date and prev.liquidado
    join public.goxion_b2_ciclos pc on pc.id=prev.ciclo_id and pc.estado='liquidado'
    where b.cliente_acceso_id=old.cliente_acceso_id and b.cliente_id=old.cliente_id
    and b.fecha_vencimiento=new.cobertura_hasta and prev.fecha_vencimiento=old.cobertura_hasta)))
   or new.dia_corte is distinct from old.dia_corte
   or new.precio_centavos is distinct from old.precio_centavos
   or new.estado is distinct from old.estado then
    raise exception 'CALENDARIO_B2_EN_COBRO: conciliar abonos antes de cambiar vencimientos';
 end if;
 return new;
end $function$;

CREATE OR REPLACE FUNCTION public.goxion_b2_registrar_comprobante_seguro(p_cliente_id uuid, p_ciclo_id uuid, p_monto_centavos integer, p_evidencia_ref text, p_operation_id uuid, p_cargo_ids uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_cli record;v_ciclo record;v_old record;v_new uuid;
 v_select_count int;v_amount bigint;v_quote jsonb;
begin
 if p_cliente_id is null or p_ciclo_id is null or p_operation_id is null
  or p_monto_centavos is null or p_monto_centavos not between 1 and 100000000
  or p_cargo_ids is null or cardinality(p_cargo_ids) not between 1 and 80
  or exists(select 1 from unnest(p_cargo_ids) as x(id) where x.id is null)
  or length(btrim(coalesce(p_evidencia_ref,''))) not between 60 and 220
  or left(p_evidencia_ref,length(p_cliente_id::text)+1)<>p_cliente_id::text||'/'
  or p_evidencia_ref ~ '[[:cntrl:]]|\.\.|^https?://' then
   raise exception 'REPORTE_B2_INVALIDO';
 end if;
 select id,periodo_pendiente,estado into v_cli
  from public.clientes where id=p_cliente_id for update;
 if not found or v_cli.estado='suspendido' then raise exception 'CLIENTE_NO_DISPONIBLE';end if;
 select * into v_old from public.goxion_b2_comprobantes
  where reporte_operation_id=p_operation_id;
 if found then
  if v_old.cliente_id is distinct from p_cliente_id
   or v_old.ciclo_id is distinct from p_ciclo_id
   or v_old.monto_reportado_centavos is distinct from p_monto_centavos
   or v_old.evidencia_ref is distinct from p_evidencia_ref
   or (select array_agg(x.id order by x.id) from unnest(v_old.cargos_solicitados) as x(id))
      is distinct from
      (select array_agg(x.id order by x.id) from unnest(p_cargo_ids) as x(id)) then
   raise exception 'REPORTE_IDEMPOTENCIA_INCOMPATIBLE';end if;
  return jsonb_build_object('ok',true,'repetido',true,'reporte_id',v_old.id,
   'estado',v_old.estado,'acreditado',v_old.estado='aprobado');
 end if;
 select * into v_ciclo from public.goxion_b2_ciclos
  where id=p_ciclo_id and cliente_id=p_cliente_id for update;
 if not found or v_ciclo.estado<>'pendiente'
  or not public.goxion_b2_periodo_abierto_v1(p_cliente_id,v_ciclo.periodo) then
   raise exception 'CICLO_B2_NO_DISPONIBLE';end if;
 if not exists(select 1 from public.goxion_b2_regimen_cliente
  where cliente_id=p_cliente_id and activo and periodo_inicio<=v_ciclo.periodo) then
   raise exception 'MULTIFECHA_NO_ACTIVADO';end if;
 -- NO aceptar cadenas de imagen enviadas por cliente sin archivo real.
 if not exists(select 1 from storage.objects
   where bucket_id='goxion-b2-evidencias' and name=p_evidencia_ref) then
  raise exception 'COMPROBANTE_ARCHIVO_NO_VERIFICADO';end if;
 -- No pueden existir cargos repetidos, ajenos, pagados o de otro ciclo.
 select count(distinct b.id) into v_select_count
 from public.goxion_b2_cargos b
 where b.id=any(p_cargo_ids) and b.cliente_id=p_cliente_id
  and b.ciclo_id=p_ciclo_id and not b.liquidado;
 if v_select_count<>cardinality(p_cargo_ids)
  then raise exception 'COMPROBANTE_CARGOS_INVALIDOS';end if;
 v_quote=public.goxion_b2_cotizar_ciclo(p_cliente_id,v_ciclo.periodo);
 select coalesce(sum((x.value->>'total_centavos')::bigint),0) into v_amount
 from jsonb_array_elements(v_quote->'cargos') as x(value)
 where (x.value->>'cargo_id')::uuid=any(p_cargo_ids);
 if v_amount is distinct from p_monto_centavos then
  raise exception 'COMPROBANTE_MONTO_CAMBIO: monto ya no coincide con cotización B2';end if;
 insert into public.goxion_b2_comprobantes(
  cliente_id,ciclo_id,periodo,monto_reportado_centavos,
  evidencia_ref,reporte_operation_id,cargos_solicitados
 ) values(p_cliente_id,p_ciclo_id,v_ciclo.periodo,p_monto_centavos,
  p_evidencia_ref,p_operation_id,p_cargo_ids)
 returning id into v_new;
 return jsonb_build_object('ok',true,'repetido',false,'reporte_id',v_new,
  'estado','reportado','acreditado',false,
  'cargo_ids',p_cargo_ids,'ciclo_id',p_ciclo_id);
end $function$;

do $patch$
declare src text; closure text;
begin
 select string_agg(btrim(x), E'\n' order by ord) into src from regexp_split_to_table(rtrim(pg_get_functiondef('goxion_motor.aprobar_comprobante_v1(uuid,uuid,jsonb,uuid,text,boolean,text)'::regprocedure),E'\n'), E'\n') with ordinality as t(x,ord);
 if md5(src)<>'bce04f2946223b9cd75c458958f5f704' then raise exception 'RENOVACION_FUENTE_DISTINTA: aprobar_comprobante_v1';end if;

 if position($delta$end if;
if v_reporte.periodo is distinct from v_cliente.periodo_pendiente then
raise exception 'PERIODO_B2_DESACTUALIZADO';$delta$ in src)=0 then raise exception 'RENOVACION_DELTA_ANCLA';end if;
 src:=replace(src,$delta$end if;
if v_reporte.periodo is distinct from v_cliente.periodo_pendiente then
raise exception 'PERIODO_B2_DESACTUALIZADO';$delta$,$delta$end if;
if not public.goxion_b2_periodo_abierto_v1(p_cliente_id,v_reporte.periodo) then
raise exception 'PERIODO_B2_DESACTUALIZADO';$delta$);
 if md5(src)<>'5a58c28d26e5a70e6acc1aa03ee0d375' then raise exception 'RENOVACION_DELTA_INVALIDO: aprobar_comprobante_v1';end if;
 execute src;
end $patch$;

do $patch$
declare src text; closure text; p_start int; p_len int;
begin
 select string_agg(btrim(x), E'\n' order by ord) into src from regexp_split_to_table(rtrim(pg_get_functiondef('goxion_motor.aprobar_con_efectos_v1(uuid,date,text,uuid,uuid,bigint,bigint,date,boolean,text,text)'::regprocedure),E'\n'), E'\n') with ordinality as t(x,ord);
 if md5(src)<>'78080a8644baf269a11274956e395fd4' then raise exception 'RENOVACION_FUENTE_DISTINTA: aprobar_con_efectos_v1';end if;
 p_start:=strpos(src,$delta$if v_fin=0 then
$delta$)+length($delta$if v_fin=0 then
$delta$);
 p_len:=strpos(substring(src from p_start),$delta$
v_origen:=jsonb_build_object$delta$)-1;
 closure:=substring(src from p_start for p_len);
 if right(closure,7)<>'end if;' then raise exception 'RENOVACION_CIERRE_FUENTE';end if;
 closure:=rtrim(left(closure,-7),E'\n');
 closure:=replace(closure,'if v_fechas=1 then',$delta$if v_fechas=1 and not exists(select 1 from public.goxion_b2_ciclos where cliente_id=p_cliente_id and periodo=(v_ciclo.periodo+interval '1 month')::date and renovacion_anticipada and estado='pendiente') then$delta$);
 execute $delta$create or replace function goxion_motor.cerrar_ciclo_b2_ordenado_v1(p_cliente_id uuid,p_ciclo uuid)
returns jsonb language plpgsql set search_path='' as $f$
declare
v_cliente record; v_ciclo record; v_lealtad_perdida boolean; v_hoy date:=(now() at time zone 'America/Merida')::date;
v_streak int;v_label text;v_sum bigint;v_item record;v_fechas int;
v_siguiente jsonb;v_error_siguiente text;v_convertido jsonb;v_error_conversion text;v_next_id uuid;
begin
select * into v_cliente from public.clientes where id=p_cliente_id for update;
select * into v_ciclo from public.goxion_b2_ciclos where id=p_ciclo and cliente_id=p_cliente_id for update;
if not found or v_ciclo.estado<>'pendiente' or v_ciclo.periodo<>v_cliente.periodo_pendiente
or exists(select 1 from public.goxion_b2_cargos b where b.ciclo_id=p_ciclo and not b.liquidado) then
return jsonb_build_object('cerrado',false);end if;
v_lealtad_perdida:=v_ciclo.lealtad_perdida;
$delta$||closure||$delta$
select id into v_next_id from public.goxion_b2_ciclos where cliente_id=p_cliente_id
and periodo=(v_ciclo.periodo+interval '1 month')::date and estado='pendiente' and renovacion_anticipada;
if v_next_id is not null and public.goxion_b2_anticipado_sin_beneficios_v1(p_cliente_id,(v_ciclo.periodo+interval '1 month')::date) and not exists(select 1 from public.goxion_b2_cargos where ciclo_id=v_next_id and not liquidado) then
perform goxion_motor.cerrar_ciclo_b2_ordenado_v1(p_cliente_id,v_next_id);
end if;
return jsonb_build_object('cerrado',true,'siguiente',v_siguiente,'error_siguiente',v_error_siguiente,
'convertido',v_convertido,'error_conversion',v_error_conversion,'fechas',v_fechas);
end $f$$delta$;
 src:=overlay(src placing 'end if;' from p_start for p_len);
 if position($delta$'error_conversion',v_error_conversion,
'acreditada_b2',true,'acreditada_global',v_fin=0);
end;$delta$ in src)=0 then raise exception 'RENOVACION_DELTA_ANCLA';end if;
 src:=replace(src,$delta$'error_conversion',v_error_conversion,
'acreditada_b2',true,'acreditada_global',v_fin=0);
end;$delta$,$delta$'error_conversion',v_error_conversion,
'acreditada_b2',true,'acreditada_global',coalesce((v_res->>'cerrado')::boolean,false));
end;$delta$);
 if position($delta$'mora_aplicada_centavos',v_mora_pago,'principal_aplicado_centavos',v_principal_pago,
'ciclo_liquidado',v_fin=0,'lealtad_perdida',v_lealtad_perdida,
'proximo_ciclo_preparado',coalesce(v_siguiente->>'ok','false')='true',$delta$ in src)=0 then raise exception 'RENOVACION_DELTA_ANCLA';end if;
 src:=replace(src,$delta$'mora_aplicada_centavos',v_mora_pago,'principal_aplicado_centavos',v_principal_pago,
'ciclo_liquidado',v_fin=0,'lealtad_perdida',v_lealtad_perdida,
'proximo_ciclo_preparado',coalesce(v_siguiente->>'ok','false')='true',$delta$,$delta$'mora_aplicada_centavos',v_mora_pago,'principal_aplicado_centavos',v_principal_pago,
'ciclo_liquidado',coalesce((v_res->>'cerrado')::boolean,false),'lealtad_perdida',v_lealtad_perdida,
'proximo_ciclo_preparado',coalesce(v_siguiente->>'ok','false')='true',$delta$);
 if position($delta$if v_fin=0 then
end if;$delta$ in src)=0 then raise exception 'RENOVACION_DELTA_ANCLA';end if;
 src:=replace(src,$delta$if v_fin=0 then
end if;$delta$,$delta$if v_fin=0 then
v_res:=goxion_motor.cerrar_ciclo_b2_ordenado_v1(p_cliente_id,v_ciclo.id);
v_siguiente:=v_res->'siguiente';v_convertido:=v_res->'convertido';
v_error_siguiente:=v_res->>'error_siguiente';v_error_conversion:=v_res->>'error_conversion';
v_fechas:=coalesce((v_res->>'fechas')::int,0);
end if;$delta$);
 if position($delta$raise exception 'Ciclo B2 liquidado o inexistente';end if;
if v_ciclo.periodo is distinct from v_cliente.periodo_pendiente then
raise exception 'Estado global cambió, requiere conciliación';end if;$delta$ in src)=0 then raise exception 'RENOVACION_DELTA_ANCLA';end if;
 src:=replace(src,$delta$raise exception 'Ciclo B2 liquidado o inexistente';end if;
if v_ciclo.periodo is distinct from v_cliente.periodo_pendiente then
raise exception 'Estado global cambió, requiere conciliación';end if;$delta$,$delta$raise exception 'Ciclo B2 liquidado o inexistente';end if;
if not public.goxion_b2_periodo_abierto_v1(p_cliente_id,v_ciclo.periodo) then
raise exception 'Estado global cambió, requiere conciliación';end if;$delta$);
 if position($delta$-- Recalcular el saldo tras parcial con la MISMA función nueva.
v_cotizacion:=goxion_motor.cotizar_obligaciones_v1(
p_cliente_id,p_fecha_snapshot);
if v_cotizacion->>'ok' is distinct from 'true'$delta$ in src)=0 then raise exception 'RENOVACION_DELTA_ANCLA';end if;
 src:=replace(src,$delta$-- Recalcular el saldo tras parcial con la MISMA función nueva.
v_cotizacion:=goxion_motor.cotizar_obligaciones_v1(
p_cliente_id,p_fecha_snapshot);
if v_cotizacion->>'ok' is distinct from 'true'$delta$,$delta$-- Recalcular el saldo tras parcial con la MISMA función nueva.
v_cotizacion:=goxion_motor.cotizar_obligaciones_periodo_v1(
p_cliente_id,p_fecha_snapshot,p_periodo);
if v_cotizacion->>'ok' is distinct from 'true'$delta$);
 if position($delta$-- Cotización ÚNICA: ya no se elige entre V1 y el contrato de lectura B2.
v_cotizacion:=goxion_motor.cotizar_obligaciones_v1(
p_cliente_id,p_fecha_snapshot);
if v_cotizacion->>'ok' is distinct from 'true'$delta$ in src)=0 then raise exception 'RENOVACION_DELTA_ANCLA';end if;
 src:=replace(src,$delta$-- Cotización ÚNICA: ya no se elige entre V1 y el contrato de lectura B2.
v_cotizacion:=goxion_motor.cotizar_obligaciones_v1(
p_cliente_id,p_fecha_snapshot);
if v_cotizacion->>'ok' is distinct from 'true'$delta$,$delta$-- Cotización ÚNICA: ya no se elige entre V1 y el contrato de lectura B2.
v_cotizacion:=goxion_motor.cotizar_obligaciones_periodo_v1(
p_cliente_id,p_fecha_snapshot,p_periodo);
if v_cotizacion->>'ok' is distinct from 'true'$delta$);
 if position($delta$end if;
if v_cliente.periodo_pendiente is distinct from p_periodo then
raise exception 'MOTOR_V1_PERIODO_DESACTUALIZADO';
end if;
-- Sincronizar hoy todas las obligaciones de este cliente BAJO LOCK.
-- Pago con saldo anterior sigue fallando: se coteja con p_saldo_esperado.
perform goxion_motor.sincronizar_obligaciones_cliente_v1(
p_cliente_id,p_fecha_snapshot);
select * into v_ob from goxion_motor.obligaciones_v1$delta$ in src)=0 then raise exception 'RENOVACION_DELTA_ANCLA';end if;
 src:=replace(src,$delta$end if;
if v_cliente.periodo_pendiente is distinct from p_periodo then
raise exception 'MOTOR_V1_PERIODO_DESACTUALIZADO';
end if;
-- Sincronizar hoy todas las obligaciones de este cliente BAJO LOCK.
-- Pago con saldo anterior sigue fallando: se coteja con p_saldo_esperado.
perform goxion_motor.sincronizar_obligaciones_cliente_v1(
p_cliente_id,p_fecha_snapshot);
select * into v_ob from goxion_motor.obligaciones_v1$delta$,$delta$end if;
if v_cliente.periodo_pendiente is distinct from p_periodo and (p_origen_tipo<>'acceso' or not public.goxion_b2_periodo_abierto_v1(p_cliente_id,p_periodo)) then
raise exception 'MOTOR_V1_PERIODO_DESACTUALIZADO';
end if;
-- Sincronizar hoy todas las obligaciones de este cliente BAJO LOCK.
-- Pago con saldo anterior sigue fallando: se coteja con p_saldo_esperado.
perform goxion_motor.sincronizar_obligaciones_periodo_v1(
p_cliente_id,p_fecha_snapshot,p_periodo);
select * into v_ob from goxion_motor.obligaciones_v1$delta$);
 if md5(src)<>'fa77d4be320e1ae6bf9e07afb1b9837f' then raise exception 'RENOVACION_DELTA_INVALIDO: aprobar_con_efectos_v1';end if;
 execute src;
end $patch$;

revoke all on function goxion_motor.cotizar_obligaciones_periodo_v1(uuid,date,date),goxion_motor.sincronizar_obligaciones_periodo_v1(uuid,date,date),goxion_motor.cerrar_ciclo_b2_ordenado_v1(uuid,uuid) from public,anon,authenticated;
grant execute on function goxion_motor.cotizar_obligaciones_periodo_v1(uuid,date,date),goxion_motor.sincronizar_obligaciones_periodo_v1(uuid,date,date),goxion_motor.cerrar_ciclo_b2_ordenado_v1(uuid,uuid) to service_role;

CREATE OR REPLACE FUNCTION public.goxion_hibrido_plan_transicion_v1(p_cliente_id uuid, p_hoy date DEFAULT ((now() AT TIME ZONE 'America/Mexico_City'::text))::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare
  v_cliente record;
  v_accesos int := 0;
  v_verificados int := 0;
  v_fechas int := 0;
  v_vencimientos int := 0;
  v_precios_inconsistentes int := 0;
  v_regimen boolean := false;
  v_ciclo boolean := false;
  v_deuda_actual boolean := false;
  v_deuda_historica boolean := false;
  v_global_pagado boolean := false;
  v_revision boolean := false;
  v_parcial boolean := false;
  v_modo text;
  v_decision text;
begin
  if p_cliente_id is null or p_hoy is null then
    raise exception 'TRANSICION_CLIENTE_FECHA_REQUERIDOS';
  end if;
  select id,periodo_pendiente,pago_en_revision into v_cliente
  from public.clientes where id=p_cliente_id;
  if not found or v_cliente.periodo_pendiente is null or
      v_cliente.periodo_pendiente<>date_trunc('month',v_cliente.periodo_pendiente)::date
  then
    return jsonb_build_object('ok',false,'codigo','CLIENTE_O_PERIODO_INVALIDO',
      'cobrable',false,'ejecutable',false,'requiere_revision',true,
      'version','hibrido-transiciones-v1');
  end if;
  select count(distinct a.id)::int,
         count(distinct a.id) filter (
           where cal.estado='verificado' and cal.verificado_en is not null
             and cal.revision>0 and cal.precio_centavos>0
             and cal.cobertura_hasta>=v_cliente.periodo_pendiente
             and cal.cobertura_hasta <
               (v_cliente.periodo_pendiente+interval '1 month')::date
         )::int,
         count(distinct cal.dia_corte) filter (
           where cal.estado='verificado' and cal.verificado_en is not null
             and cal.revision>0 and cal.precio_centavos>0
             and cal.cobertura_hasta>=v_cliente.periodo_pendiente
             and cal.cobertura_hasta <
               (v_cliente.periodo_pendiente+interval '1 month')::date
         )::int,
         count(distinct cal.cobertura_hasta) filter (
           where cal.estado='verificado' and cal.verificado_en is not null
             and cal.revision>0 and cal.precio_centavos>0
             and cal.cobertura_hasta>=v_cliente.periodo_pendiente
             and cal.cobertura_hasta <
               (v_cliente.periodo_pendiente+interval '1 month')::date
         )::int
    into v_accesos,v_verificados,v_fechas,v_vencimientos
  from public.cliente_accesos a
  join public.cliente_servicios s
    on s.id=a.cliente_servicio_id and s.cliente_id=p_cliente_id and s.activo
  left join public.goxion_calendario_accesos cal
    on cal.cliente_acceso_id=a.id
  where a.cliente_id=p_cliente_id and a.activo;

  -- Los precios de los accesos tienen que conciliar contra el contrato:
  -- un descuento NO es una reducción de precio base.
  select count(*)::int into v_precios_inconsistentes
  from public.cliente_servicios s
  where s.cliente_id=p_cliente_id and s.activo
    and round(s.monto*100)::bigint is distinct from (
      select coalesce(sum(cal.precio_centavos),0)::bigint
      from public.cliente_accesos a
      join public.goxion_calendario_accesos cal
        on cal.cliente_acceso_id=a.id and cal.estado='verificado'
      where a.cliente_servicio_id=s.id and a.activo
    );

  v_modo := case
    when v_accesos=0 then 'sin_accesos'
    when v_accesos<>v_verificados or v_precios_inconsistentes>0
      then 'calendario_pendiente'
    when v_fechas>1 then 'multifecha'
    else 'fecha_unica' end;

  select coalesce(r.activo,false) into v_regimen
  from public.goxion_b2_regimen_cliente r
  where r.cliente_id=p_cliente_id;
  v_regimen:=coalesce(v_regimen,false);
  select exists(
    select 1 from public.goxion_b2_ciclos c
    where c.cliente_id=p_cliente_id and c.periodo=v_cliente.periodo_pendiente
  ) into v_ciclo;

  select coalesce(bool_or(
    not b.liquidado and (b.principal_pendiente_centavos>0 or b.mora_pendiente_centavos>0)
    ) filter(where b.periodo=v_cliente.periodo_pendiente),false),
    coalesce(bool_or(
    not b.liquidado and (b.principal_pendiente_centavos>0 or b.mora_pendiente_centavos>0)
    ) filter(where b.periodo<>v_cliente.periodo_pendiente and not public.goxion_b2_periodo_abierto_v1(p_cliente_id,b.periodo)),false)
  into v_deuda_actual,v_deuda_historica
  from public.goxion_b2_cargos b where b.cliente_id=p_cliente_id;

  select exists(
    select 1 from public.pagos p where p.cliente_id=p_cliente_id
      and p.estado='pagado'
      and public.goxion_periodo_pago_canonico(p.periodo)=v_cliente.periodo_pendiente
  ) into v_global_pagado;
  v_revision:=coalesce(v_cliente.pago_en_revision,false);
  select exists(
    select 1 from public.pagos_parciales p where p.cliente_id=p_cliente_id
      and p.periodo=v_cliente.periodo_pendiente and p.activo
  ) into v_parcial;

  v_decision:=public.goxion_hibrido_decidir_transicion_v1(
    v_modo,v_regimen,v_ciclo,v_deuda_actual,v_deuda_historica,
    v_global_pagado,v_revision,v_parcial
  );
  -- Los cortes 30 y 31 coinciden físicamente en febrero, pero siguen siendo
  -- dos fechas contractuales. B2 actual exige dos vencimientos efectivos al
  -- materializar, por lo que NO se autoriza una alta hasta resolver esa regla.
  if v_decision='CANDIDATA_ALTA_MULTIFECHA' and v_vencimientos<2 then
    v_decision:='MULTIFECHA_CORTES_COINCIDENTES_REQUIERE_ADAPTACION';
  end if;

  return jsonb_build_object(
    'ok',true,'codigo',v_decision,'version','hibrido-transiciones-v1',
    'cliente_id',p_cliente_id,'periodo',v_cliente.periodo_pendiente,
    'fecha_consulta',p_hoy,'modo_deducido',v_modo,
    'accesos_activos',v_accesos,'calendarios_verificados',v_verificados,
    'fechas_distintas',v_fechas,'dias_corte_distintos',v_fechas,
    'vencimientos_efectivos_distintos',v_vencimientos,
    'cortes_coinciden_en_periodo',(v_fechas>1 and v_vencimientos<2),
    'contratos_con_precio_discrepante',v_precios_inconsistentes,
    'b2_activo',v_regimen,'ciclo_b2_actual',v_ciclo,
    'deuda_b2_actual',v_deuda_actual,'deuda_b2_historica',v_deuda_historica,
    'pago_global_confirmado',v_global_pagado,
    'pago_global_en_revision',v_revision,
    'parcial_heredado_activo',v_parcial,
    'requiere_revision',v_decision not in ('ESTABLE_FECHA_UNICA','ESTABLE_MULTIFECHA'),
    'cobrable',false,'ejecutable',false
  );
end $function$;
