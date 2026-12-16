-- GOXION QA ONLY. Schema-only synchronization; no customer, payment, credential or file copy.
-- Baseline: GOXION B2 F3 Aceptacion Aislada. Never execute in production.
set local lock_timeout='5s';
set local statement_timeout='90s';
do $qa_preflight$ begin
 if to_regclass('public.goxion_comprobantes_mensuales_envios_v1') is not null
 or to_regprocedure('public.goxion_admin_pago_externo_seleccion_v1(uuid,date,date,text,uuid,boolean,jsonb)') is not null
 or to_regprocedure('goxion_motor.prepago_habilitado_v1()') is not null
 then raise exception 'QA_BASELINE_CHANGED';end if;
 if public.goxion_finanzas_fecha_apertura_v1() is distinct from date '2026-12-15' then raise exception 'QA_APERTURA_INCOMPATIBLE';end if;
end $qa_preflight$;
alter table public.cliente_servicios add column alta_independiente boolean not null default false, add column alta_fecha_solicitada date, add column alta_dia_solicitado smallint;
drop index if exists public.uq_cliente_servicio_nombre;
create unique index uq_cliente_servicio_nombre_legacy on public.cliente_servicios(cliente_id,nombre) where not alta_independiente;
alter table public.goxion_b2_ciclos add column renovacion_anticipada boolean not null default false;
create table goxion_motor.renovaciones_anticipadas_control(singleton boolean primary key default true check(singleton),habilitado boolean not null default false);
alter table goxion_motor.renovaciones_anticipadas_control enable row level security;
revoke all on table goxion_motor.renovaciones_anticipadas_control from public,anon,authenticated,service_role;
insert into goxion_motor.renovaciones_anticipadas_control(singleton,habilitado) values(true,false);
alter table public.pagos_parciales add column principal_restante_centavos bigint, add column mora_restante_centavos bigint, add column mora_generada_centavos bigint;
alter table public.pagos_parciales add constraint pagos_parciales_componentes_v1_check check (
 (principal_restante_centavos is null and mora_restante_centavos is null and mora_generada_centavos is null)
 or (principal_restante_centavos is not null and mora_restante_centavos is not null and mora_generada_centavos is not null
 and principal_restante_centavos>=0 and mora_restante_centavos>=0 and mora_generada_centavos>=mora_restante_centavos
 and principal_restante_centavos+mora_restante_centavos=round(saldo_restante*100)::bigint));
alter table goxion_motor.obligaciones_v1 drop constraint obligaciones_v1_origen_tipo_check, add constraint obligaciones_v1_origen_tipo_check check(origen_tipo in ('mensual','acceso','prepago'));
alter table goxion_motor.operaciones_contables_v1 drop constraint operaciones_contables_v1_origen_tipo_check, add constraint operaciones_contables_v1_origen_tipo_check check(origen_tipo in ('mensual','acceso','prepago'));
create table public.goxion_comprobantes_mensuales_envios_v1(
 id uuid not null default gen_random_uuid(),cliente_id uuid not null references public.clientes(id) on delete cascade,periodo date not null,
 monto_esperado_centavos bigint not null check(monto_esperado_centavos>0),archivo_sha256 text not null check(archivo_sha256 ~ '^[0-9a-f]{64}$'),
 estado text not null check(estado in ('enviando','confirmado','rechazado','incierto')),referencia_externa text,codigo text,
 creado_en timestamptz not null default now(),actualizado_en timestamptz not null default now(),alcance_snapshot jsonb,
 aprobado_operation_id uuid unique,aprobado_en timestamptz,resultado_aprobacion jsonb,
 primary key(id),unique(cliente_id,archivo_sha256),
 constraint comprobante_mensual_aprobacion_consistente check(
 (aprobado_operation_id is null and aprobado_en is null and resultado_aprobacion is null)
 or (aprobado_operation_id is not null and aprobado_en is not null and resultado_aprobacion is not null and estado='confirmado')));
alter table public.goxion_comprobantes_mensuales_envios_v1 enable row level security;
revoke all on table public.goxion_comprobantes_mensuales_envios_v1 from public,anon,authenticated,service_role;
grant all on table public.goxion_comprobantes_mensuales_envios_v1 to service_role;

CREATE OR REPLACE FUNCTION public.goxion_estado_cuenta_core_v1(p_cliente_id uuid, p_hoy date DEFAULT (timezone('America/Mexico_City'::text, now()))::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
c public.clientes%rowtype;
v_period date;
v_period_key text;
v_period_label text;
v_month_name text;
v_last_day int;
v_cut_day int;
v_cut_original date;
v_cut date;
v_pact_id uuid;
v_pact_date date;
v_pact_reason text;
v_diff int;
v_review text;
v_en_revision boolean;
v_pago_incompleto boolean;
v_faltante numeric := 0;
v_partial_id uuid;
v_partial_date date;
v_partial_amount numeric := 0;
v_partial_balance numeric := 0;
v_partial_mora_days int := 0;
v_partial_principal_centavos bigint;
v_partial_mora_centavos bigint;
v_partial_generada_centavos bigint;
v_paid_period boolean := false;
v_paid boolean := false;
v_subtotal_normal numeric := 0;
v_subtotal numeric := 0;
v_promo_engine jsonb := '{}'::jsonb;
v_promo_total numeric := 0;
v_promo_details jsonb := '[]'::jsonb;
v_streak_original int := 0;
v_streak int := 0;
v_streak_lost boolean := false;
v_loyalty_pct numeric := 0;
v_loyalty_amount numeric := 0;
v_special numeric := 0;
v_tj numeric := 0;
v_discount_total numeric := 0;
v_days_late int := 0;
v_mora_pct numeric := 0;
v_mora numeric := 0;
v_mora_base numeric := 0;
v_reactivation numeric := 0;
v_total_calc numeric := 0;
v_total_display numeric := 0;
v_status text := 'pendiente';
v_status_label text := 'Pendiente';
v_total_label text := 'Total a Pagar';
v_services jsonb := '[]'::jsonb;
v_special_details jsonb := '[]'::jsonb;
v_tj_details jsonb := '[]'::jsonb;
v_breakdown jsonb := '[]'::jsonb;
v_discount_details jsonb := '[]'::jsonb;
begin
select * into c from public.clientes where id=p_cliente_id;
if c.id is null then raise exception 'Cliente inexistente'; end if;

v_period := coalesce(c.periodo_pendiente, date_trunc('month',p_hoy)::date);
v_period_key := to_char(v_period,'YYYY-MM');
v_month_name := (array['enero','febrero','marzo','abril','mayo','junio','julio','agosto','septiembre','octubre','noviembre','diciembre'])[extract(month from v_period)::int];
v_period_label := v_month_name||' de '||extract(year from v_period)::int;
v_last_day := extract(day from (date_trunc('month',v_period)+interval '1 month - 1 day'))::int;
v_cut_day := least(greatest(coalesce(c.dia_pago,15),1),v_last_day);
v_cut_original := make_date(extract(year from v_period)::int,extract(month from v_period)::int,v_cut_day);

select a.id,a.fecha_pactada,a.motivo
into v_pact_id,v_pact_date,v_pact_reason
from public.acuerdos_cobro a
where a.cliente_id=p_cliente_id and a.periodo=v_period and a.activo=true and a.estado='activo'
order by a.updated_at desc,a.created_at desc limit 1;

-- Prórroga: conservamos la fecha original del ciclo.
-- Si la fecha pactada se incumple, se pierde la lealtad
-- y se reclaman TODOS los días desde el corte original.
v_cut := case when v_pact_date is not null and p_hoy<=v_pact_date
then v_pact_date else v_cut_original end;
v_diff := v_cut-p_hoy;

select coalesce(sum(monto),0),
coalesce(jsonb_agg(jsonb_build_object('id',id,'nombre',nombre,'monto',monto) order by created_at),'[]'::jsonb)
into v_subtotal_normal,v_services
from public.cliente_servicios
where cliente_id=p_cliente_id and activo=true and not goxion_motor.es_contrato_prepago_v1(id);

v_promo_engine := public.goxion_promociones_periodo(p_cliente_id,v_period);
v_promo_total := least(v_subtotal_normal,greatest(0,coalesce((v_promo_engine->>'total_ahorro')::numeric,0)));
v_promo_details := coalesce(v_promo_engine->'detalles','[]'::jsonb);
v_subtotal := greatest(0,v_subtotal_normal-v_promo_total);

select exists(
select 1 from public.pagos
where cliente_id=p_cliente_id
and lower(coalesce(estado,'pagado'))='pagado'
and public.goxion_period_key(coalesce(periodo,fecha::text))=v_period_key
) into v_paid_period;

v_review := lower(coalesce(c.pago_revision_estado,''));
v_en_revision := c.pago_en_revision=true or v_review='revision';
v_paid := v_paid_period;
if c.estado in ('pendiente','suspendido') or v_en_revision then v_paid:=false; end if;

select pp.id,pp.fecha_pago,pp.monto_pagado,pp.saldo_restante,
pp.principal_restante_centavos,pp.mora_restante_centavos,pp.mora_generada_centavos
into v_partial_id,v_partial_date,v_partial_amount,v_partial_balance,
v_partial_principal_centavos,v_partial_mora_centavos,v_partial_generada_centavos
from public.pagos_parciales pp
where pp.cliente_id=p_cliente_id and pp.periodo=v_period and pp.activo=true and pp.estado='pendiente'
order by pp.fecha_pago desc,pp.created_at desc limit 1;

v_faltante := greatest(0,coalesce(case when v_partial_id is not null then v_partial_balance else null end,c.pago_revision_monto_faltante,0));
v_pago_incompleto := (not v_paid) and (not v_en_revision) and (v_partial_id is not null or v_review='incompleto');

v_streak_original := greatest(0,coalesce(c.pagos_puntuales,0));
v_streak := v_streak_original;
if (not v_paid) and (v_diff<0 or v_pact_date is not null) and v_streak_original>0 then
v_streak:=0; v_streak_lost:=true;
end if;

if v_streak>=9 then v_loyalty_pct:=0.06;
elsif v_streak>=4 then v_loyalty_pct:=0.03;
else v_loyalty_pct:=0;
end if;

if v_en_revision then
v_status:='revision'; v_status_label:='Pago en revisión';
elsif v_paid then
v_status:='pagado'; v_status_label:='Al corriente este mes';
elsif v_pago_incompleto then
v_status:='incompleto';
v_status_label:=case when v_faltante>0 then 'Pago parcial · resta $'||to_char(v_faltante,'FM999999990.00') else 'Pago parcial' end;
elsif v_diff>0 then
v_status:='por_vencer'; v_status_label:='Vence en '||v_diff||' día(s)';
elsif v_diff=0 then
v_status:='vence_hoy'; v_status_label:='Tu corte es HOY';
else
v_status:='vencido'; v_days_late:=abs(v_diff); v_status_label:='Vencido hace '||v_days_late||' día(s)';
end if;

if (not v_paid) and v_diff<0 then
if v_pago_incompleto and v_partial_id is not null then
v_partial_mora_days:=greatest(0,p_hoy-greatest(v_cut,v_partial_date));
v_mora_pct:=least(v_partial_mora_days*0.05,0.50);
if v_partial_principal_centavos is not null then
-- On a classified partial, don't compound late fees on late fees or reset the 50% cap.
v_mora_base:=v_partial_principal_centavos::numeric/100;
v_mora:=least(round(v_mora_base*v_mora_pct),
greatest(0,round(v_subtotal*0.50)-v_partial_generada_centavos::numeric/100));
if v_mora_base=0 then v_mora_pct:=0;else v_mora_pct:=v_mora/v_mora_base;end if;
else
v_mora_base:=v_faltante;
v_mora:=round(v_mora_base*v_mora_pct);
end if;
v_days_late:=abs(v_diff);
else
v_days_late:=abs(v_diff);
v_mora_pct:=least(v_days_late*0.05,0.50);
v_mora_base:=v_subtotal;
v_mora:=round(v_mora_base*v_mora_pct);
end if;
end if;

if false then -- Cargo de reactivación 20% retirado en políticas v2
if v_pago_incompleto then
v_reactivation:=round((v_faltante+v_mora)*0.20);
else
v_reactivation:=round((v_subtotal+v_mora)*0.20);
end if;
end if;

if v_days_late=0 and v_pact_date is null and c.estado<>'suspendido' and not v_paid then
v_loyalty_amount:=round(v_subtotal*v_loyalty_pct);
end if;

select coalesce(sum(monto),0),
coalesce(jsonb_agg(jsonb_build_object('id',id,'concepto',descripcion,'monto',monto,'tipo','especial') order by created_at),'[]'::jsonb)
into v_special,v_special_details
from public.descuentos_especiales
where cliente_id=p_cliente_id and activo=true and not goxion_motor.es_contrato_prepago_v1(id) and monto>0;

select coalesce(sum(t.monto),0),
coalesce(jsonb_agg(jsonb_build_object('id',t.id,'concepto','Trato Justo · '||coalesce(cs.nombre,'Servicio')||' ('||t.dias_falla||' día'||case when t.dias_falla=1 then '' else 's' end||')','monto',t.monto,'tipo','trato_justo','dias_falla',t.dias_falla,'porcentaje',t.porcentaje,'cliente_servicio_id',t.cliente_servicio_id) order by t.created_at),'[]'::jsonb)
into v_tj,v_tj_details
from public.trato_justo_compensaciones t
left join public.cliente_servicios cs on cs.id=t.cliente_servicio_id
where t.cliente_id=p_cliente_id and t.activo=true and t.periodo=v_period and t.monto>0;

v_discount_total:=v_loyalty_amount+v_special+v_tj;
v_total_calc:=greatest(0,v_subtotal-v_discount_total+v_mora+v_reactivation);
v_total_display:=v_total_calc;

if v_paid then
v_total_display:=0; v_total_label:='Saldo Pendiente';
elsif v_pago_incompleto then
v_total_display:=greatest(0,v_faltante+v_mora+v_reactivation);
v_total_label:='Saldo Pendiente';
end if;

if v_promo_total>0 then
v_discount_details:=v_discount_details||jsonb_build_array(jsonb_build_object('tipo','promocion','concepto','Promoción aplicada','monto',v_promo_total,'detalles',v_promo_details));
end if;
if v_loyalty_amount>0 then
v_discount_details:=v_discount_details||jsonb_build_array(jsonb_build_object('tipo','lealtad','concepto','Descuento Lealtad','monto',v_loyalty_amount,'porcentaje',v_loyalty_pct*100));
end if;
v_discount_details:=v_discount_details||v_special_details||v_tj_details;

v_breakdown:=jsonb_build_array(jsonb_build_object('tipo','subtotal','concepto','Subtotal Mensual','monto',v_subtotal_normal));
if v_promo_total>0 then
v_breakdown:=v_breakdown||jsonb_build_array(jsonb_build_object('tipo','descuento','subtipo','promocion','concepto','Promociones activas','monto',-v_promo_total,'detalles',v_promo_details));
end if;
if v_loyalty_amount>0 then
v_breakdown:=v_breakdown||jsonb_build_array(jsonb_build_object('tipo','descuento','subtipo','lealtad','concepto','Descuento Lealtad','monto',-v_loyalty_amount,'porcentaje',v_loyalty_pct*100));
end if;
if jsonb_array_length(v_special_details)>0 then
v_breakdown:=v_breakdown||(select coalesce(jsonb_agg(jsonb_build_object('tipo','descuento','subtipo','especial','concepto',x->>'concepto','monto',-(x->>'monto')::numeric)),'[]'::jsonb) from jsonb_array_elements(v_special_details) x);
end if;
if jsonb_array_length(v_tj_details)>0 then
v_breakdown:=v_breakdown||(select coalesce(jsonb_agg(jsonb_build_object('tipo','descuento','subtipo','trato_justo','concepto',x->>'concepto','monto',-(x->>'monto')::numeric)),'[]'::jsonb) from jsonb_array_elements(v_tj_details) x);
end if;
if v_pago_incompleto and v_partial_id is not null then
v_breakdown:=v_breakdown||jsonb_build_array(jsonb_build_object('tipo','pago_parcial','concepto','Pago parcial registrado','monto',-v_partial_amount,'saldo_restante',v_faltante,'fecha',v_partial_date));
end if;
if v_mora>0 then
v_breakdown:=v_breakdown||jsonb_build_array(jsonb_build_object('tipo','cargo','subtipo','mora','concepto','Mora (+'||(v_mora_pct*100)::int||'%)','monto',v_mora,'porcentaje',v_mora_pct*100,'base',v_mora_base));
end if;
if v_reactivation>0 then
v_breakdown:=v_breakdown||jsonb_build_array(jsonb_build_object('tipo','cargo','subtipo','reactivacion','concepto','Cargo Reactivación','monto',v_reactivation,'porcentaje',20));
end if;

return jsonb_build_object(
'cliente_id',c.id,'folio',c.folio,'nombre',c.nombre,
'fuente','supabase:goxion_estado_cuenta','fecha_calculo',p_hoy,
'periodo',v_period,'periodo_key',v_period_key,'periodo_label',v_period_label,
'dia_pago',v_cut_day,'fecha_corte_original',v_cut_original,'fecha_corte',v_cut,'fecha_pactada',v_pact_date,
'acuerdo_cobro',case when v_pact_id is null then null else jsonb_build_object('id',v_pact_id,'fecha_original',v_cut_original,'fecha_pactada',v_pact_date,'motivo',v_pact_reason,'activo',true) end,
'dias_para_corte',case when v_diff>0 then v_diff else 0 end,'dias_atraso',v_days_late,
'estado',v_status,'estado_label',v_status_label,'estado_db',c.estado,
'pago_en_revision',v_en_revision,'pago_incompleto',v_pago_incompleto,'monto_faltante_revision',v_faltante,
'pago_parcial',case when v_partial_id is null then null else jsonb_build_object('id',v_partial_id,'fecha_pago',v_partial_date,'monto_pagado',v_partial_amount,'saldo_restante',v_faltante,'activo',true) end,
'esta_pagado_periodo',v_paid,
'subtotal',v_subtotal_normal,'subtotal_efectivo',v_subtotal,
'promociones',jsonb_build_object('total_ahorro',v_promo_total,'detalles',v_promo_details),
'total_calculado',v_total_calc,'total_actual',v_total_display,'total_label',v_total_label,
'servicios',v_services,
'lealtad',jsonb_build_object('pagos_guardados',v_streak_original,'pagos_efectivos',v_streak,'racha_reiniciada_virtual',v_streak_lost,'nivel',case when v_streak>=9 then 2 when v_streak>=4 then 1 else 0 end,'porcentaje',v_loyalty_pct*100,'monto',v_loyalty_amount),
'descuentos',jsonb_build_object('promociones',v_promo_total,'lealtad',v_loyalty_amount,'especiales',v_special,'trato_justo',v_tj,'total',v_promo_total+v_discount_total,'detalles',v_discount_details),
'cargos',jsonb_build_object('mora',v_mora,
'mora_pendiente_previa_centavos',v_partial_mora_centavos,
'mora_generada_previa_centavos',v_partial_generada_centavos,
'mora_componentes_conocidos',case when v_partial_id is not null then v_partial_principal_centavos is not null else not v_pago_incompleto end,'mora_porcentaje',v_mora_pct*100,'mora_base',v_mora_base,'mora_dias',case when v_pago_incompleto then v_partial_mora_days else v_days_late end,'reactivacion',v_reactivation,'total',v_mora+v_reactivation),
'desglose',v_breakdown
);
end;
$function$;
revoke all on function public.goxion_estado_cuenta_core_v1(uuid, date) from public,anon,authenticated,service_role;
grant execute on function public.goxion_estado_cuenta_core_v1(uuid, date) to service_role;

CREATE OR REPLACE FUNCTION public.goxion_beneficios_periodo(p_cliente_id uuid, p_periodo date, p_subtotal numeric, p_disponible numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  b record;
  v_restante numeric := greatest(0,coalesce(p_disponible,0));
  v_total numeric := 0;
  v_calc numeric := 0;
  v_efectivo numeric := 0;
  v_indice integer := 0;
  v_detalles jsonb := '[]'::jsonb;
  v_promos jsonb := '{}'::jsonb;
  v_block_programmed numeric := 0;
  v_block_welcome numeric := 0;
  v_block numeric := 0;
  v_preexisting numeric := 0;
  v_base_eligible numeric := 0;
  v_available_eligible numeric := 0;
  v_welcome_service_base numeric := 0;
begin
  if p_cliente_id is null or p_periodo is null or v_restante<=0 then
    return jsonb_build_object('total',0,'detalles','[]'::jsonb,'restante',v_restante);
  end if;

  v_promos := public.goxion_promociones_periodo(p_cliente_id,p_periodo);
  v_block_programmed := greatest(0,coalesce((v_promos->'stacking'->>'base_bloqueada_programados')::numeric,0));
  v_block_welcome := greatest(0,coalesce((v_promos->'stacking'->>'base_bloqueada_bienvenida')::numeric,0));
  v_preexisting := greatest(0,greatest(0,coalesce(p_subtotal,0))-v_restante);

  select coalesce(sum(cs.monto),0) into v_welcome_service_base
  from public.cliente_servicios cs
  join public.servicios s on s.id=cs.servicio_id
  where cs.cliente_id=p_cliente_id and cs.activo=true and coalesce(s.bienvenida_elegible,true)=true;

  for b in
    select bp.*
    from public.beneficios_programados bp
    where bp.cliente_id=p_cliente_id
      and bp.activo=true
      and bp.estado not in ('consumido','finalizado','cancelado')
      and p_periodo>=bp.periodo_inicio
      and (
        (bp.modo='periodos_fijos' and p_periodo<(bp.periodo_inicio+make_interval(months=>bp.periodos_total))::date)
        or
        (bp.modo='una_vez_elegible' and not exists(
          select 1 from public.beneficio_aplicaciones ba
          where ba.beneficio_id=bp.id and ba.estado='consumido'
        ))
      )
    order by bp.prioridad,bp.created_at,bp.id
  loop
    exit when v_restante<=0;


    -- Un solo cupón de misiones por periodo. Lealtad y descuentos
    -- independientes no impiden su aplicación; se conserva la base histórica.
    if lower(coalesce(b.origen,''))='misiones' and (
       exists(select 1 from jsonb_array_elements(v_detalles) as item(doc)
         where lower(coalesce(item.doc->>'origen',''))='misiones')
       or exists(select 1 from public.beneficio_aplicaciones ba
         join public.beneficios_programados bp on bp.id=ba.beneficio_id
         where ba.cliente_id=p_cliente_id and ba.periodo=p_periodo
           and ba.estado='consumido' and lower(coalesce(bp.origen,''))='misiones')
    ) then continue; end if;

    v_block := case when lower(coalesce(b.origen,''))='bienvenida' then v_block_welcome else v_block_programmed end;
    v_base_eligible := case when lower(coalesce(b.origen,''))='bienvenida'
      then greatest(0,least(greatest(0,coalesce(p_subtotal,0)),v_welcome_service_base)-v_block)
      else greatest(0,greatest(0,coalesce(p_subtotal,0))-v_block) end;
    v_available_eligible := greatest(0,v_base_eligible-v_preexisting-v_total);
    if v_available_eligible<=0 then continue; end if;

    if b.tipo='porcentaje' then
      v_calc := round(v_base_eligible*(b.valor/100.0),2);
    else
      v_calc := round(b.valor,2);
    end if;

    v_efectivo := least(v_calc,v_restante,v_available_eligible);
    if v_efectivo<=0 then continue; end if;

    if b.modo='periodos_fijos' then
      v_indice := ((extract(year from age(p_periodo,b.periodo_inicio))::int*12)
                   +extract(month from age(p_periodo,b.periodo_inicio))::int)+1;
    else
      v_indice := 1;
    end if;

    v_detalles := v_detalles||jsonb_build_array(jsonb_build_object(
      'id',b.id,'origen',b.origen,'concepto',b.concepto,'tipo',b.tipo,'valor',b.valor,
      'modo',b.modo,'monto',v_efectivo,'monto_teorico',v_calc,
      'base_elegible',round(v_base_eligible,2),'base_bloqueada_promocion',round(v_block,2),
      'periodo_inicio',b.periodo_inicio,'periodo_indice',v_indice,'periodos_total',b.periodos_total
    ));
    v_total := v_total+v_efectivo;
    v_restante := greatest(0,v_restante-v_efectivo);
  end loop;

  return jsonb_build_object(
    'total',round(v_total,2),
    'detalles',v_detalles,
    'restante',round(v_restante,2),
    'stacking',jsonb_build_object(
      'base_bloqueada_programados',round(v_block_programmed,2),
      'base_bloqueada_bienvenida',round(v_block_welcome,2)
    )
  );
end;
$function$;
revoke all on function public.goxion_beneficios_periodo(uuid, date, numeric, numeric) from public,anon,authenticated,service_role;
grant execute on function public.goxion_beneficios_periodo(uuid, date, numeric, numeric) to service_role;

CREATE OR REPLACE FUNCTION public.goxion_consumir_beneficios_on_pago()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_key text;
  v_period date;
  v_subtotal numeric := 0;
  v_promos jsonb := '{}'::jsonb;
  v_promo numeric := 0;
  v_subtotal_efectivo numeric := 0;
  v_block_loyalty numeric := 0;
  v_block_tj jsonb := '[]'::jsonb;
  v_special numeric := 0;
  v_tj numeric := 0;
  v_loyalty_pct numeric := 0;
  v_loyalty numeric := 0;
  v_disponible numeric := 0;
  v_engine jsonb := '{}'::jsonb;
  x jsonb;
  v_id uuid;
  v_mode text;
  v_amount numeric;
  v_last date;
  v_client public.clientes%rowtype;
  v_last_day int;
  v_cut_day int;
  v_cut date;
  v_pact_date date;
  v_payment_date date;
begin
  if lower(coalesce(new.estado,''))<>'pagado' then return new; end if;

  v_key := public.goxion_period_key(coalesce(new.periodo,new.fecha::text));
  if v_key is null then return new; end if;
  v_period := to_date(v_key||'-01','YYYY-MM-DD');
  v_payment_date := coalesce(new.fecha,(timezone('America/Mexico_City',now()))::date);
  -- B2: las aplicaciones comerciales se honran con la fecha congelada
  -- al materializar la obligación, no con la fecha del último perfil.
  -- La fecha REAL del pago (new.fecha) no se altera ni se retrodata.
  if nullif(pg_catalog.current_setting('goxion.b2_recibo_autorizado',true),'') is not null then
   select b.fuentes_fecha_snapshot into v_payment_date
   from public.goxion_b2_ciclos b
   where b.id::text=pg_catalog.current_setting('goxion.b2_recibo_autorizado',true)
    and b.cliente_id=new.cliente_id and b.periodo=v_period and b.estado='liquidado';
   if not found or v_payment_date is null then
    raise exception 'B2_CONTEXTO_CONSUMO_NO_CONCILIADO';end if;
  end if;

  select * into v_client from public.clientes where id=new.cliente_id;

  select coalesce(sum(cs.monto),0) into v_subtotal
  from public.cliente_servicios cs where cs.cliente_id=new.cliente_id and cs.activo=true and not goxion_motor.es_contrato_prepago_v1(cs.id);

  v_promos := public.goxion_promociones_periodo(new.cliente_id,v_period);
  v_promo := greatest(0,coalesce((v_promos->>'total_ahorro')::numeric,0));
  v_subtotal_efectivo := greatest(0,v_subtotal-v_promo);
  v_block_loyalty := greatest(0,coalesce((v_promos->'stacking'->>'base_bloqueada_lealtad')::numeric,0));
  v_block_tj := coalesce(v_promos->'stacking'->'servicios_bloqueados_trato_justo','[]'::jsonb);

  select coalesce(sum(de.monto),0) into v_special
  from public.descuentos_especiales de
  where de.cliente_id=new.cliente_id and de.activo=true and de.monto>0;

  select coalesce(sum(t.monto),0) into v_tj
  from public.trato_justo_compensaciones t
  where t.cliente_id=new.cliente_id
    and t.activo=true
    and t.periodo=v_period
    and t.monto>0
    and not exists(
      select 1 from jsonb_array_elements_text(v_block_tj) y
      where y=t.cliente_servicio_id::text
    );

  if v_client.id is not null and v_client.estado<>'suspendido' then
    v_last_day := extract(day from(date_trunc('month',v_period)+interval '1 month - 1 day'))::int;
    v_cut_day := least(greatest(coalesce(v_client.dia_pago,15),1),v_last_day);
    v_cut := make_date(extract(year from v_period)::int,extract(month from v_period)::int,v_cut_day);

    select a.fecha_pactada into v_pact_date
    from public.acuerdos_cobro a
    where a.cliente_id=new.cliente_id and a.periodo=v_period and a.activo=true and a.estado='activo'
    order by a.updated_at desc,a.created_at desc limit 1;
    v_cut := coalesce(v_pact_date,v_cut);

    if v_payment_date<=v_cut then
      if greatest(0,coalesce(v_client.pagos_puntuales,0))>=9 then v_loyalty_pct:=0.06;
      elsif greatest(0,coalesce(v_client.pagos_puntuales,0))>=4 then v_loyalty_pct:=0.03;
      end if;
    end if;
  end if;

  v_loyalty := round(greatest(0,v_subtotal_efectivo-v_block_loyalty)*v_loyalty_pct);

  v_disponible := greatest(0,v_subtotal_efectivo-v_loyalty-v_special-v_tj);
  v_engine := public.goxion_beneficios_periodo(new.cliente_id,v_period,v_subtotal_efectivo,v_disponible);

  for x in select value from jsonb_array_elements(coalesce(v_engine->'detalles','[]'::jsonb))
  loop
    v_id := (x->>'id')::uuid;
    v_mode := x->>'modo';
    v_amount := greatest(0,coalesce((x->>'monto')::numeric,0));
    if v_amount<=0 then continue; end if;

    insert into public.beneficio_aplicaciones(beneficio_id,cliente_id,periodo,monto_aplicado,estado)
    values(v_id,new.cliente_id,v_period,v_amount,'consumido')
    on conflict(beneficio_id,periodo) do update
      set monto_aplicado=excluded.monto_aplicado,estado='consumido';

    if v_mode='una_vez_elegible' then
      update public.beneficios_programados
      set periodos_consumidos=1,estado='consumido',activo=false,
          consumido_at=coalesce(consumido_at,now()),updated_at=now()
      where id=v_id;
    else
      update public.beneficios_programados bp
      set periodos_consumidos=(
        select count(*) from public.beneficio_aplicaciones ba
        where ba.beneficio_id=bp.id and ba.estado='consumido'
      ),updated_at=now()
      where bp.id=v_id;

      select(periodo_inicio+make_interval(months=>periodos_total-1))::date
      into v_last from public.beneficios_programados where id=v_id;

      if v_period>=v_last then
        update public.beneficios_programados
        set estado='finalizado',activo=false,consumido_at=coalesce(consumido_at,now()),updated_at=now()
        where id=v_id;
      end if;
    end if;
  end loop;
  return new;
end;
$function$;
revoke all on function public.goxion_consumir_beneficios_on_pago() from public,anon,authenticated,service_role;
grant execute on function public.goxion_consumir_beneficios_on_pago() to service_role;

CREATE OR REPLACE FUNCTION public.goxion_promociones_periodo(p_cliente_id uuid, p_periodo date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  r record;
  v_total numeric := 0;
  v_detalles jsonb := '[]'::jsonb;
  v_items jsonb := '[]'::jsonb;
  v_block_loyalty numeric := 0;
  v_block_programmed numeric := 0;
  v_block_welcome numeric := 0;
  v_block_tj jsonb := '[]'::jsonb;
  v_effective_affected numeric := 0;
  v_period_price numeric := 0;
  v_period_saving numeric := 0;
  v_package_total numeric := 0;
  v_period_base numeric := 0;
  v_indice integer := 0;
  v_legacy record;
  v_legacy_effective numeric := 0;
  v_legacy_saving numeric := 0;
begin
  if p_cliente_id is null or p_periodo is null then
    return jsonb_build_object(
      'total_ahorro',0,'detalles','[]'::jsonb,'periodo',p_periodo,
      'stacking',jsonb_build_object(
        'base_bloqueada_lealtad',0,
        'base_bloqueada_programados',0,
        'base_bloqueada_bienvenida',0,
        'servicios_bloqueados_trato_justo','[]'::jsonb
      )
    );
  end if;

  for r in
    select a.*
    from public.promocion_adquisiciones a
    where a.cliente_id=p_cliente_id
      and a.estado='activa' and a.condiciones_snapshot->>'modelo_cobro' is distinct from 'prepago_v1'
      and p_periodo>=a.periodo_inicio
      and p_periodo<a.periodo_fin
      and a.periodos_consumidos<a.periodos_totales
      and not exists(
        select 1
        from public.promocion_adquisicion_items ai
        left join public.cliente_servicios cs on cs.id=ai.cliente_servicio_id
        where ai.adquisicion_id=a.id
          and (ai.activo is not true or ai.cliente_servicio_id is null or cs.id is null or cs.activo is not true)
      )
    order by a.created_at,a.id
  loop
    select coalesce(jsonb_agg(jsonb_build_object(
      'item_id',ai.id,
      'servicio_id',ai.servicio_id,
      'cliente_servicio_id',ai.cliente_servicio_id,
      'rol',ai.rol,
      'servicio',ai.nombre_snapshot,
      'precio_normal',round(ai.precio_normal_snapshot,2),
      'precio_efectivo',round(ai.precio_efectivo_snapshot,2),
      'ahorro',round(ai.ahorro_snapshot,2),
      'afecta_precio',ai.afecta_precio
    ) order by ai.orden,ai.id),'[]'::jsonb),
    coalesce(sum(ai.precio_efectivo_snapshot) filter(where ai.afecta_precio),0)
    into v_items,v_effective_affected
    from public.promocion_adquisicion_items ai
    where ai.adquisicion_id=r.id and ai.activo=true;

    v_indice := ((extract(year from age(p_periodo,r.periodo_inicio))::int*12)
                 +extract(month from age(p_periodo,r.periodo_inicio))::int)+1;

    v_period_price := round(r.total_promocional_snapshot,2);
    v_period_saving := round(r.ahorro_snapshot,2);

    if r.mecanica_snapshot in ('precio_fijo','combo')
       and nullif(r.condiciones_snapshot->>'precio_total_promocion','') is not null then
      v_package_total := round((r.condiciones_snapshot->>'precio_total_promocion')::numeric,2);
      v_period_base := trunc((v_package_total*100)/greatest(1,r.periodos_totales))/100;
      if v_indice>=r.periodos_totales then
        v_period_price := round(v_package_total-(v_period_base*(r.periodos_totales-1)),2);
      else
        v_period_price := round(v_period_base,2);
      end if;
      v_period_saving := greatest(0,round(r.subtotal_normal_snapshot-v_period_price,2));
      v_effective_affected := least(round(r.subtotal_normal_snapshot,2),v_period_price);
    end if;

    v_total := v_total+v_period_saving;
    v_detalles := v_detalles||jsonb_build_array(jsonb_build_object(
      'fuente','adquisicion_inmutable',
      'adquisicion_id',r.id,
      'promocion_id',r.promocion_id,
      'promocion',r.nombre_snapshot,
      'titulo_publico',r.titulo_publico_snapshot,
      'mecanica',r.mecanica_snapshot,
      'precio_base',round(r.subtotal_normal_snapshot,2),
      'precio_promocional',round(v_period_price,2),
      'ahorro',round(v_period_saving,2),
      'periodo_inicio',r.periodo_inicio,
      'periodo_fin',r.periodo_fin,
      'periodo_indice',v_indice,
      'periodos_totales',r.periodos_totales,
      'periodos_consumidos',r.periodos_consumidos,
      'revision_snapshot',r.promocion_revision_snapshot,
      'acumulacion',r.acumulacion_snapshot,
      'items',v_items
    ));

    if coalesce((r.acumulacion_snapshot->>'lealtad')::boolean,true) is false then
      v_block_loyalty := v_block_loyalty+v_effective_affected;
    end if;
    if coalesce((r.acumulacion_snapshot->>'beneficios_programados')::boolean,false) is false then
      v_block_programmed := v_block_programmed+v_effective_affected;
    end if;
    -- Bienvenida no acumula con ninguna promoción.
    v_block_welcome := v_block_welcome+v_effective_affected;
    if coalesce((r.acumulacion_snapshot->>'trato_justo')::boolean,true) is false then
      v_block_tj := v_block_tj||coalesce((
        select jsonb_agg(to_jsonb(ai.cliente_servicio_id::text))
        from public.promocion_adquisicion_items ai
        where ai.adquisicion_id=r.id
          and ai.activo=true
          and ai.afecta_precio=true
          and ai.cliente_servicio_id is not null
      ),'[]'::jsonb);
    end if;
  end loop;

  for v_legacy in
    select
      csp.id asignacion_id,csp.promocion_id,csp.precio_normal_snapshot,csp.precio_promocional,
      csp.periodos_totales,csp.periodos_consumidos,csp.periodo_inicio,
      cs.id cliente_servicio_id,cs.nombre servicio_nombre,cs.monto monto_actual,
      pc.nombre promocion_nombre
    from public.cliente_servicio_promociones csp
    join public.cliente_servicios cs
      on cs.id=csp.cliente_servicio_id and cs.cliente_id=p_cliente_id and cs.activo=true
    left join public.promociones_catalogo pc on pc.id=csp.promocion_id
    where csp.activo=true
      and p_periodo>=csp.periodo_inicio
      and p_periodo<(csp.periodo_inicio+make_interval(months=>csp.periodos_totales))::date
      and csp.periodos_consumidos<csp.periodos_totales
    order by csp.created_at,csp.id
  loop
    v_legacy_effective := least(greatest(0,coalesce(v_legacy.monto_actual,0)),greatest(0,coalesce(v_legacy.precio_promocional,0)));
    v_legacy_saving := greatest(0,coalesce(v_legacy.monto_actual,0)-v_legacy_effective);
    -- Las promociones legacy también quedan fuera de bienvenida.
    v_block_welcome := v_block_welcome+v_legacy_effective;
    v_indice := ((extract(year from age(p_periodo,v_legacy.periodo_inicio))::int*12)
                 +extract(month from age(p_periodo,v_legacy.periodo_inicio))::int)+1;
    v_total := v_total+v_legacy_saving;
    v_detalles := v_detalles||jsonb_build_array(jsonb_build_object(
      'fuente','legacy',
      'asignacion_id',v_legacy.asignacion_id,
      'promocion_id',v_legacy.promocion_id,
      'promocion',coalesce(v_legacy.promocion_nombre,'Promoción asignada'),
      'cliente_servicio_id',v_legacy.cliente_servicio_id,
      'servicio',v_legacy.servicio_nombre,
      'precio_base',round(coalesce(v_legacy.monto_actual,0),2),
      'precio_normal_snapshot',round(coalesce(v_legacy.precio_normal_snapshot,0),2),
      'precio_promocional',round(v_legacy_effective,2),
      'ahorro',round(v_legacy_saving,2),
      'periodo_inicio',v_legacy.periodo_inicio,
      'periodo_indice',v_indice,
      'periodos_totales',v_legacy.periodos_totales,
      'periodos_consumidos',v_legacy.periodos_consumidos
    ));
  end loop;

  return jsonb_build_object(
    'periodo',p_periodo,
    'total_ahorro',round(v_total,2),
    'detalles',v_detalles,
    'stacking',jsonb_build_object(
      'base_bloqueada_lealtad',round(v_block_loyalty,2),
      'base_bloqueada_programados',round(v_block_programmed,2),
      'base_bloqueada_bienvenida',round(v_block_welcome,2),
      'servicios_bloqueados_trato_justo',v_block_tj
    )
  );
end;
$function$;
revoke all on function public.goxion_promociones_periodo(uuid, date) from public,anon,authenticated,service_role;
grant execute on function public.goxion_promociones_periodo(uuid, date) to service_role;

CREATE OR REPLACE FUNCTION public.goxion_adquirir_promocion(p_cliente_id uuid, p_promocion_id uuid, p_periodo_inicio date DEFAULT NULL::date, p_operation_id uuid DEFAULT NULL::uuid, p_origen text DEFAULT 'admin'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  c public.clientes%rowtype;
  p public.promociones_catalogo%rowtype;
  it record;
  s public.servicios%rowtype;
  cs public.cliente_servicios%rowtype;
  v_elig jsonb;
  v_stock jsonb;
  v_operation uuid := coalesce(p_operation_id,gen_random_uuid());
  v_existing public.promocion_adquisiciones%rowtype;
  v_acq_id uuid := gen_random_uuid();
  v_period date;
  v_period_fin date;
  v_periods_total integer := 1;
  v_created boolean;
  v_affects boolean;
  v_normal_total numeric := 0;
  v_affected_normal numeric := 0;
  v_unaffected_normal numeric := 0;
  v_offer_affected numeric := 0;
  v_offer_total numeric := 0;
  v_package_total numeric := 0;
  v_period_base numeric := 0;
  v_saving numeric := 0;
  v_running numeric := 0;
  v_effective numeric := 0;
  v_remaining numeric := 0;
  v_count integer := 0;
  v_pos integer := 0;
  v_conditions jsonb := '{}'::jsonb;
begin
  if p_origen='admin:prepago-qa-v1' and (p_operation_id is null or current_setting('goxion.prepago_adquisicion',true) is distinct from p_cliente_id::text||'|'||p_promocion_id::text||'|'||p_operation_id::text||'|'||p_periodo_inicio::text) then raise exception 'PREPAGO_ADQUISICION_NO_ATESTADA';end if;
  select * into v_existing
  from public.promocion_adquisiciones
  where operation_id=v_operation;
  if v_existing.id is not null then
    return jsonb_build_object(
      'adquisicion_id',v_existing.id,
      'reutilizada',true,
      'estado',v_existing.estado,
      'subtotal_normal',v_existing.subtotal_normal_snapshot,
      'total_promocional',v_existing.total_promocional_snapshot,
      'ahorro',v_existing.ahorro_snapshot
    );
  end if;

  select * into c from public.clientes where id=p_cliente_id for update;
  if c.id is null then raise exception 'Cliente inexistente'; end if;

  select * into p from public.promociones_catalogo where id=p_promocion_id for share;
  if p.id is null then raise exception 'Promoción inexistente'; end if;

  if goxion_motor.prepago_habilitado_v1() and p.mecanica in ('precio_fijo','combo') and p.duracion_tipo='periodos'
    and p_origen is distinct from 'admin:prepago-qa-v1' then
    raise exception 'PREPAGO_REQUIERE_ALTA_DE_PAQUETE';
  end if;
  v_elig := public.goxion_promocion_elegibilidad(p_cliente_id,p_promocion_id,case when p_origen='admin:prepago-qa-v1' then p_periodo_inicio::timestamp at time zone 'America/Mexico_City' else now() end);
  if coalesce((v_elig->>'elegible')::boolean,false) is not true then
    raise exception '%',coalesce(v_elig->>'motivo','Cliente no elegible');
  end if;

  if p_origen='admin:prepago-qa-v1' then
    perform 1 from public.servicios sv where sv.id in(select pi.servicio_id from public.promocion_items pi where pi.promocion_id=p_promocion_id) order by sv.id for update;
  end if;
  v_stock := public.goxion_promocion_disponibilidad(p_promocion_id,case when p_origen='admin:prepago-qa-v1' then null else p_cliente_id end);
  if coalesce((v_stock->>'disponible')::boolean,false) is not true then
    raise exception 'Sin disponibilidad para completar esta promoción';
  end if;

  v_period := coalesce(p_periodo_inicio,c.periodo_pendiente,date_trunc('month',timezone('America/Mexico_City',now()))::date);
  v_period := date_trunc('month',v_period)::date;
  if p_origen is distinct from 'admin:prepago-qa-v1' and c.periodo_pendiente is not null and v_period < date_trunc('month',c.periodo_pendiente)::date then
    raise exception 'La promoción no puede iniciar antes del periodo pendiente del cliente';
  end if;

  v_periods_total := greatest(1,p.duracion_periodos);
  v_period_fin := (v_period+make_interval(months=>v_periods_total))::date;

  if p.duracion_tipo='hasta_fin_campana' then
    v_period_fin := (date_trunc('month',timezone('America/Mexico_City',p.fin))+interval '1 month')::date;
    if v_period_fin<=v_period then
      raise exception 'La campaña ya no tiene periodos disponibles para adquirir';
    end if;
    v_periods_total := greatest(
      1,
      ((extract(year from v_period_fin)::int-extract(year from v_period)::int)*12)
      +(extract(month from v_period_fin)::int-extract(month from v_period)::int)
    );
  end if;

  if not exists(select 1 from public.promocion_items pi where pi.promocion_id=p.id) then
    raise exception 'La promoción no tiene plataformas configuradas';
  end if;

  insert into public.promocion_adquisiciones(
    id,cliente_id,promocion_id,promocion_revision_snapshot,mecanica_snapshot,
    nombre_snapshot,titulo_publico_snapshot,badge_snapshot,audiencia_snapshot,
    segmentacion_snapshot,acumulacion_snapshot,subtotal_normal_snapshot,
    total_promocional_snapshot,ahorro_snapshot,descuento_porcentaje_snapshot,
    periodos_totales,periodos_consumidos,periodo_inicio,periodo_fin,estado,
    origen,operation_id,condiciones_snapshot,updated_at
  ) values(
    v_acq_id,p_cliente_id,p.id,p.revision,p.mecanica,
    p.nombre,p.titulo_publico,p.badge,p.audiencia,
    p.segmentacion,p.acumulacion,0,0,0,p.descuento_porcentaje,
    v_periods_total,0,v_period,
    v_period_fin,
    'activa',left(coalesce(nullif(trim(p_origen),''),'admin'),40),v_operation,
    jsonb_build_object(
      'campana_inicio',p.inicio,
      'campana_fin',p.fin,
      'adquirida_at',now(),
      'mostrar_precio_anterior',p.mostrar_precio_anterior,
      'oferta_flash',p.oferta_flash,
      'mostrar_contador',p.mostrar_contador,
      'destacada',p.destacada,
      'duracion_tipo',p.duracion_tipo,
      'precio_total_promocion',case
        when p.mecanica in ('precio_fijo','combo') and p.duracion_tipo='periodos' then round(p.precio_promocional,2)
        else null
      end,
      'precio_periodo_base',case
        when p.mecanica in ('precio_fijo','combo') and p.duracion_tipo='periodos'
          then trunc((round(p.precio_promocional,2)*100)/greatest(1,v_periods_total))/100
        else round(p.precio_promocional,2)
      end
    ),
    now()
  );

  for it in
    select pi.servicio_id,pi.rol,pi.orden
    from public.promocion_items pi
    where pi.promocion_id=p.id
    order by pi.orden,pi.id
  loop
    select * into s from public.servicios where id=it.servicio_id;
    if s.id is null or s.activo is not true then
      raise exception 'Una plataforma de la promoción ya no está disponible';
    end if;

    cs := null;
    if p_origen is distinct from 'admin:prepago-qa-v1' then
    select x.* into cs
    from public.cliente_servicios x
    where x.cliente_id=p_cliente_id
      and (x.servicio_id=s.id or lower(trim(x.nombre))=lower(trim(s.nombre)))
    order by (x.servicio_id=s.id) desc,x.activo desc,x.created_at asc
    limit 1
    for update;
    end if;

    v_created := false;
    if cs.id is null then
      insert into public.cliente_servicios(
        cliente_id,servicio_id,nombre,monto,correo_login,perfil_nombre,perfil_pin,activo,alta_independiente
      ) values(
        p_cliente_id,s.id,s.nombre,s.precio,'','','',true,coalesce(p_origen='admin:prepago-qa-v1',false)
      )
      returning * into cs;
      v_created := true;
    elsif cs.activo is not true then
      update public.cliente_servicios
      set activo=true,servicio_id=s.id,nombre=s.nombre,monto=s.precio,updated_at=now()
      where id=cs.id
      returning * into cs;
    elsif cs.servicio_id is null then
      update public.cliente_servicios
      set servicio_id=s.id,updated_at=now()
      where id=cs.id
      returning * into cs;
    end if;

    v_affects := case when p.mecanica='addon' then it.rol='complemento' else true end;

    if v_affects and exists(
      select 1 from public.promocion_adquisicion_items pai
      where pai.cliente_servicio_id=cs.id and pai.activo=true and pai.afecta_precio=true
    ) then
      raise exception 'Una plataforma seleccionada ya tiene otra promoción adquirida activa';
    end if;

    if v_affects and exists(
      select 1 from public.cliente_servicio_promociones csp
      where csp.cliente_servicio_id=cs.id and csp.activo=true
    ) then
      raise exception 'Una plataforma seleccionada conserva una promoción heredada activa';
    end if;

    insert into public.promocion_adquisicion_items(
      adquisicion_id,servicio_id,cliente_servicio_id,rol,nombre_snapshot,
      precio_normal_snapshot,precio_efectivo_snapshot,ahorro_snapshot,
      afecta_precio,servicio_creado,activo,orden,updated_at
    ) values(
      v_acq_id,s.id,cs.id,it.rol,s.nombre,
      greatest(0,cs.monto),0,0,
      v_affects,v_created,true,it.orden,now()
    );

    v_normal_total := v_normal_total+greatest(0,cs.monto);
    if v_affects then
      v_affected_normal := v_affected_normal+greatest(0,cs.monto);
    else
      v_unaffected_normal := v_unaffected_normal+greatest(0,cs.monto);
    end if;
  end loop;

  if v_affected_normal<=0 then raise exception 'La promoción no tiene una base descontable válida'; end if;

  if p.mecanica='addon' then
    v_offer_affected := round(greatest(0,p.precio_promocional),2);
    v_offer_total := round(v_unaffected_normal+v_offer_affected,2);
  elsif p.mecanica in ('precio_fijo','combo') and p.duracion_tipo='hasta_fin_campana' then
    v_offer_affected := round(greatest(0,p.precio_promocional),2);
    v_offer_total := v_offer_affected;
  elsif p.mecanica in ('precio_fijo','combo') then
    v_package_total := round(greatest(0,p.precio_promocional),2);
    v_period_base := trunc((v_package_total*100)/greatest(1,v_periods_total))/100;
    v_offer_affected := v_period_base;
    v_offer_total := v_offer_affected;
  else
    v_offer_affected := round(greatest(0,p.precio_promocional),2);
    v_offer_total := v_offer_affected;
  end if;

  if p.mecanica in ('precio_fijo','combo') and p.duracion_tipo='periodos' then
    if v_package_total<=0 or v_package_total>=round(v_affected_normal*greatest(1,v_periods_total),2) then
      raise exception 'La oferta ya no representa un ahorro válido para todos los periodos';
    end if;
  elsif v_offer_affected<=0 or v_offer_affected>=v_affected_normal then
    raise exception 'La oferta ya no representa un ahorro válido para este cliente';
  end if;

  select count(*) into v_count
  from public.promocion_adquisicion_items
  where adquisicion_id=v_acq_id and afecta_precio=true;

  v_remaining := v_offer_affected;
  v_pos := 0;
  for it in
    select id,precio_normal_snapshot
    from public.promocion_adquisicion_items
    where adquisicion_id=v_acq_id and afecta_precio=true
    order by orden,id
  loop
    v_pos := v_pos+1;
    if v_pos=v_count then
      v_effective := round(v_remaining,2);
    else
      v_effective := round((it.precio_normal_snapshot/v_affected_normal)*v_offer_affected,2);
      v_effective := least(v_effective,v_remaining);
    end if;
    v_remaining := greatest(0,round(v_remaining-v_effective,2));
    update public.promocion_adquisicion_items
    set precio_efectivo_snapshot=v_effective,
        ahorro_snapshot=greatest(0,round(precio_normal_snapshot-v_effective,2)),
        updated_at=now()
    where id=it.id;
  end loop;

  update public.promocion_adquisicion_items
  set precio_efectivo_snapshot=precio_normal_snapshot,
      ahorro_snapshot=0,
      updated_at=now()
  where adquisicion_id=v_acq_id and afecta_precio=false;

  select coalesce(sum(precio_normal_snapshot),0),
         coalesce(sum(precio_efectivo_snapshot),0),
         coalesce(sum(ahorro_snapshot),0)
  into v_normal_total,v_offer_total,v_saving
  from public.promocion_adquisicion_items
  where adquisicion_id=v_acq_id;

  if p_origen='admin:prepago-qa-v1' then
    v_normal_total:=v_normal_total*v_periods_total;
    v_offer_total:=v_package_total;
    v_saving:=v_normal_total-v_offer_total;
  end if;
  update public.promocion_adquisiciones
  set condiciones_snapshot=condiciones_snapshot||case when p_origen='admin:prepago-qa-v1' then jsonb_build_object('modelo_cobro','prepago_v1','fecha_contratacion',p_periodo_inicio) else '{}'::jsonb end,
      subtotal_normal_snapshot=round(v_normal_total,2),
      total_promocional_snapshot=round(v_offer_total,2),
      ahorro_snapshot=round(v_saving,2),
      updated_at=now()
  where id=v_acq_id;

  return jsonb_build_object(
    'adquisicion_id',v_acq_id,
    'reutilizada',false,
    'estado','activa',
    'mecanica',p.mecanica,
    'periodo_inicio',v_period,
    'periodo_fin',v_period_fin,
    'periodos_totales',v_periods_total,
    'subtotal_normal',round(v_normal_total,2),
    'total_promocional',round(v_offer_total,2),
    'ahorro',round(v_saving,2),
    'promocion_revision_snapshot',p.revision,
    'acumulacion_snapshot',p.acumulacion,
    'items',(
      select coalesce(jsonb_agg(jsonb_build_object(
        'id',pai.id,
        'servicio_id',pai.servicio_id,
        'cliente_servicio_id',pai.cliente_servicio_id,
        'rol',pai.rol,
        'servicio',pai.nombre_snapshot,
        'precio_normal',pai.precio_normal_snapshot,
        'precio_efectivo',pai.precio_efectivo_snapshot,
        'ahorro',pai.ahorro_snapshot,
        'afecta_precio',pai.afecta_precio,
        'servicio_creado',pai.servicio_creado
      ) order by pai.orden,pai.id),'[]'::jsonb)
      from public.promocion_adquisicion_items pai
      where pai.adquisicion_id=v_acq_id
    )
  );
end;
$function$;
revoke all on function public.goxion_adquirir_promocion(uuid, uuid, date, uuid, text) from public,anon,authenticated,service_role;
grant execute on function public.goxion_adquirir_promocion(uuid, uuid, date, uuid, text) to service_role;

CREATE OR REPLACE FUNCTION public.goxion_estado_cuenta(p_cliente_id uuid, p_hoy date DEFAULT (timezone('America/Mexico_City'::text, now()))::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_base jsonb;
  v_promos jsonb;
  v_block_loyalty numeric := 0;
  v_old_loyalty numeric := 0;
  v_new_loyalty numeric := 0;
  v_loyalty_pct numeric := 0;
  v_old_tj numeric := 0;
  v_new_tj numeric := 0;
  v_special numeric := 0;
  v_promo numeric := 0;
  v_subtotal_effective numeric := 0;
  v_total_calc numeric := 0;
  v_total_actual numeric := 0;
  v_paid boolean := false;
  v_incomplete boolean := false;
  v_blocked_tj jsonb := '[]'::jsonb;
  v_tj_details jsonb := '[]'::jsonb;
  v_discount_details jsonb := '[]'::jsonb;
  v_break_noncharges jsonb := '[]'::jsonb;
  v_break_charges jsonb := '[]'::jsonb;
  v_breakdown jsonb := '[]'::jsonb;
begin
  v_base := public.goxion_estado_cuenta_core_v1(p_cliente_id,p_hoy);
  if v_base is null then return null; end if;

  -- El core v1 conserva total/detalles, pero no conoce el bloque stacking de P3.
  -- Recuperamos el contrato promocional completo directamente del motor P3.
  v_promos := public.goxion_promociones_periodo(p_cliente_id,(v_base->>'periodo')::date);
  v_block_loyalty := greatest(0,coalesce((v_promos->'stacking'->>'base_bloqueada_lealtad')::numeric,0));
  v_blocked_tj := coalesce(v_promos->'stacking'->'servicios_bloqueados_trato_justo','[]'::jsonb);

  v_old_loyalty := greatest(0,coalesce((v_base->'descuentos'->>'lealtad')::numeric,0));
  v_loyalty_pct := greatest(0,coalesce((v_base->'lealtad'->>'porcentaje')::numeric,0));
  v_subtotal_effective := greatest(0,coalesce((v_base->>'subtotal_efectivo')::numeric,0));

  if v_old_loyalty>0 and v_loyalty_pct>0 then
    v_new_loyalty := round(greatest(0,v_subtotal_effective-v_block_loyalty)*(v_loyalty_pct/100.0));
  else
    v_new_loyalty := 0;
  end if;

  v_old_tj := greatest(0,coalesce((v_base->'descuentos'->>'trato_justo')::numeric,0));
  if v_old_tj>0 then
    select coalesce(sum(t.monto),0),
           coalesce(jsonb_agg(jsonb_build_object(
             'id',t.id,
             'concepto','Trato Justo · '||coalesce(cs.nombre,'Servicio')||' ('||t.dias_falla||' día'||case when t.dias_falla=1 then '' else 's' end||')',
             'monto',t.monto,'tipo','trato_justo','dias_falla',t.dias_falla,
             'porcentaje',t.porcentaje,'cliente_servicio_id',t.cliente_servicio_id
           ) order by t.created_at),'[]'::jsonb)
    into v_new_tj,v_tj_details
    from public.trato_justo_compensaciones t
    left join public.cliente_servicios cs on cs.id=t.cliente_servicio_id
    where t.cliente_id=p_cliente_id
      and t.activo=true
      and t.periodo=(v_base->>'periodo')::date
      and t.monto>0
      and not exists(
        select 1 from jsonb_array_elements_text(v_blocked_tj) x
        where x=t.cliente_servicio_id::text
      );
  end if;

  v_special := greatest(0,coalesce((v_base->'descuentos'->>'especiales')::numeric,0));
  v_promo := greatest(0,coalesce((v_promos->>'total_ahorro')::numeric,0));

  v_total_calc := greatest(0,coalesce((v_base->>'total_calculado')::numeric,0)+v_old_loyalty+v_old_tj-v_new_loyalty-v_new_tj);
  v_paid := coalesce((v_base->>'esta_pagado_periodo')::boolean,false);
  v_incomplete := coalesce((v_base->>'pago_incompleto')::boolean,false);

  if v_paid then
    v_total_actual := 0;
  elsif v_incomplete then
    v_total_actual := greatest(0,coalesce((v_base->>'total_actual')::numeric,0));
  else
    v_total_actual := greatest(0,coalesce((v_base->>'total_actual')::numeric,0)+v_old_loyalty+v_old_tj-v_new_loyalty-v_new_tj);
  end if;

  select coalesce(jsonb_agg(value),'[]'::jsonb) into v_discount_details
  from jsonb_array_elements(coalesce(v_base->'descuentos'->'detalles','[]'::jsonb))
  where coalesce(value->>'tipo','') not in ('lealtad','trato_justo');

  if v_new_loyalty>0 then
    v_discount_details := v_discount_details||jsonb_build_array(jsonb_build_object(
      'tipo','lealtad','concepto','Descuento Lealtad','monto',v_new_loyalty,
      'porcentaje',v_loyalty_pct,'base_bloqueada_promocion',round(v_block_loyalty,2)
    ));
  end if;
  v_discount_details := v_discount_details||v_tj_details;

  select coalesce(jsonb_agg(value),'[]'::jsonb) into v_break_noncharges
  from jsonb_array_elements(coalesce(v_base->'desglose','[]'::jsonb))
  where coalesce(value->>'tipo','')<>'cargo'
    and coalesce(value->>'tipo','')<>'total'
    and not(
      coalesce(value->>'tipo','')='descuento'
      and coalesce(value->>'subtipo','') in ('lealtad','trato_justo')
    );

  select coalesce(jsonb_agg(value),'[]'::jsonb) into v_break_charges
  from jsonb_array_elements(coalesce(v_base->'desglose','[]'::jsonb))
  where coalesce(value->>'tipo','')='cargo';

  v_breakdown := v_break_noncharges;
  if v_new_loyalty>0 then
    v_breakdown := v_breakdown||jsonb_build_array(jsonb_build_object(
      'tipo','descuento','subtipo','lealtad','concepto','Descuento Lealtad',
      'monto',-v_new_loyalty,'porcentaje',v_loyalty_pct,'base_bloqueada_promocion',round(v_block_loyalty,2)
    ));
  end if;
  if jsonb_array_length(v_tj_details)>0 then
    v_breakdown := v_breakdown||(
      select coalesce(jsonb_agg(jsonb_build_object(
        'tipo','descuento','subtipo','trato_justo','concepto',x->>'concepto',
        'monto',-((x->>'monto')::numeric)
      )),'[]'::jsonb)
      from jsonb_array_elements(v_tj_details) x
    );
  end if;
  v_breakdown := v_breakdown||v_break_charges;

  return v_base
    || jsonb_build_object(
      'fuente','supabase:goxion_estado_cuenta:p3',
      'promociones',v_promos,
      'total_calculado',round(v_total_calc,2),
      'total_actual',round(v_total_actual,2),
      'lealtad',(v_base->'lealtad')||jsonb_build_object(
        'monto',round(v_new_loyalty,2),
        'base_bloqueada_promocion',round(v_block_loyalty,2)
      ),
      'descuentos',(v_base->'descuentos')||jsonb_build_object(
        'promociones',round(v_promo,2),
        'lealtad',round(v_new_loyalty,2),
        'trato_justo',round(v_new_tj,2),
        'total',round(v_promo+v_new_loyalty+v_special+v_new_tj,2),
        'detalles',v_discount_details
      ),
      'desglose',v_breakdown
    );
end;
$function$;
revoke all on function public.goxion_estado_cuenta(uuid, date) from public,anon,authenticated,service_role;
grant execute on function public.goxion_estado_cuenta(uuid, date) to service_role;

CREATE OR REPLACE FUNCTION public.goxion_promocion_disponibilidad(p_promocion_id uuid, p_cliente_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  it record;
  s public.servicios%rowtype;
  v_asignados integer := 0;
  v_disponibles integer := 0;
  v_ya_tiene boolean := false;
  v_disponible boolean := true;
  v_min_disponibles integer := null;
  v_items jsonb := '[]'::jsonb;
  v_faltantes jsonb := '[]'::jsonb;
begin
  if not exists(select 1 from public.promociones_catalogo p where p.id=p_promocion_id) then
    return jsonb_build_object(
      'disponible',false,
      'codigo','PROMOCION_INEXISTENTE',
      'motivo','Promoción inexistente',
      'min_disponibles',0,
      'items','[]'::jsonb
    );
  end if;

  for it in
    select pi.servicio_id,pi.rol,pi.orden
    from public.promocion_items pi
    where pi.promocion_id=p_promocion_id
    order by pi.orden,pi.id
  loop
    select * into s from public.servicios where id=it.servicio_id;

    if s.id is null or s.activo is not true then
      v_disponible := false;
      v_disponibles := 0;
      v_ya_tiene := false;
    else
      select exists(
        select 1
        from public.cliente_servicios cs
        where p_cliente_id is not null
          and cs.cliente_id=p_cliente_id
          and cs.activo=true
          and (
            cs.servicio_id=s.id
            or (
              cs.servicio_id is null
              and lower(trim(cs.nombre))=lower(trim(s.nombre))
            )
          )
      ) into v_ya_tiene;

      select coalesce(sum(o.cantidad),0)::integer into v_asignados
      from public.goxion_stock_ocupacion_qa_v1(s.nombre) o;

      if s.stock_manual is not null then
        v_disponibles := greatest(0,s.stock_manual);
      else
        v_disponibles := greatest(
          0,
          coalesce(s.cuentas,0)*coalesce(s.limite,0)-v_asignados
        );
      end if;

      if not v_ya_tiene and v_disponibles<=0 then
        v_disponible := false;
      end if;
    end if;

    if not v_ya_tiene then
      v_min_disponibles := case
        when v_min_disponibles is null then v_disponibles
        else least(v_min_disponibles,v_disponibles)
      end;
    end if;

    v_items := v_items || jsonb_build_array(jsonb_build_object(
      'servicio_id',it.servicio_id,
      'rol',it.rol,
      'orden',it.orden,
      'nombre',coalesce(s.nombre,'Servicio no disponible'),
      'disponibles',greatest(0,v_disponibles),
      'ya_tiene',v_ya_tiene,
      'requiere_cupo',not v_ya_tiene,
      'disponible',v_ya_tiene or v_disponibles>0
    ));

    if not (v_ya_tiene or v_disponibles>0) then
      v_faltantes := v_faltantes || jsonb_build_array(coalesce(s.nombre,'Servicio no disponible'));
    end if;
  end loop;

  if jsonb_array_length(v_items)=0 then
    return jsonb_build_object(
      'disponible',false,
      'codigo','SIN_ITEMS',
      'motivo','La promoción no tiene plataformas configuradas',
      'min_disponibles',0,
      'items',v_items,
      'faltantes',v_faltantes
    );
  end if;

  return jsonb_build_object(
    'disponible',v_disponible,
    'codigo',case when v_disponible then 'OK' else 'SIN_DISPONIBILIDAD' end,
    'motivo',case
      when v_disponible then 'Disponible'
      else 'Sin disponibilidad en una o más plataformas'
    end,
    'min_disponibles',coalesce(v_min_disponibles,1),
    'items',v_items,
    'faltantes',v_faltantes
  );
end;
$function$;
revoke all on function public.goxion_promocion_disponibilidad(uuid, uuid) from public,anon,authenticated,service_role;
grant execute on function public.goxion_promocion_disponibilidad(uuid, uuid) to service_role;

CREATE OR REPLACE FUNCTION public.goxion_guardar_calendario_contrato_borrador(p_cliente_servicio_id uuid, p_unidades jsonb, p_actor text DEFAULT 'admin'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  contrato record; elem jsonb; access_id uuid; n integer:=0; cents_total bigint:=0;
  expected integer; cents integer; fecha date; dia smallint; verif boolean; saved integer:=0;
begin
  if goxion_motor.es_contrato_prepago_v1(p_cliente_servicio_id) then
    raise exception 'PREPAGO_FECHA_PERTENECE_AL_PAQUETE';
  end if;
  select id,cliente_id,monto,activo into contrato
  from public.cliente_servicios where id=p_cliente_servicio_id for update;
  if contrato.id is null or not contrato.activo then raise exception 'Contrato no encontrado o inactivo'; end if;
  if jsonb_typeof(p_unidades) is distinct from 'array' then raise exception 'Se requiere lista de accesos'; end if;
  expected=(select count(*) from public.cliente_accesos where cliente_servicio_id=p_cliente_servicio_id and activo);
  if expected=0 or expected>30 or jsonb_array_length(p_unidades)<>expected then
    raise exception 'Debe incluir exactamente todos los accesos activos del contrato';
  end if;
  if p_actor is null or length(trim(p_actor))<1 or length(p_actor)>120 then
    raise exception 'Actor administrativo no válido';
  end if;
  create temporary table if not exists pg_temp.goxion_calendar_input (
    acceso_id uuid primary key, cobertura date not null, ancla smallint not null, cents integer not null, confirmado boolean not null
  ) on commit drop;
  truncate table pg_temp.goxion_calendar_input;
  for elem in select value from jsonb_array_elements(p_unidades) loop
    if jsonb_typeof(elem)<>'object' then raise exception 'Cada acceso debe ser un objeto'; end if;
    begin
      access_id=(elem->>'acceso_id')::uuid;
      fecha=(elem->>'cobertura_hasta')::date;
      dia=(elem->>'dia_corte')::smallint;
      cents=(elem->>'precio_centavos')::integer;
      verif=(elem->>'confirmado')::boolean;
    exception when others then
      raise exception 'Datos de cobertura, día o precio no válidos';
    end;
    if access_id is null or fecha is null or dia not between 1 and 31 or cents is null or cents<0
       or verif is null then raise exception 'Faltan datos obligatorios de acceso'; end if;
    if not exists(select 1 from public.cliente_accesos a
       where a.id=access_id and a.cliente_servicio_id=p_cliente_servicio_id
         and a.cliente_id=contrato.cliente_id and a.activo) then
      raise exception 'Acceso que no corresponde al contrato';
    end if;
    insert into pg_temp.goxion_calendar_input values (access_id,fecha,dia,cents,verif);
    n=n+1;cents_total=cents_total+cents;
  end loop;
  if n<>expected or cents_total<>round(contrato.monto*100)::bigint then
    raise exception 'El total de perfiles no coincide con el importe del contrato';
  end if;
  insert into public.goxion_calendario_accesos (
    cliente_acceso_id,cliente_servicio_id,cliente_id,cobertura_hasta,dia_corte,
    precio_centavos,estado,verificado_en,actualizado_por
  )
  select i.acceso_id,p_cliente_servicio_id,contrato.cliente_id,i.cobertura,i.ancla,
         i.cents,case when i.confirmado then 'verificado' else 'borrador' end,
         case when i.confirmado then now() else null end,p_actor
  from pg_temp.goxion_calendar_input i
  on conflict (cliente_acceso_id) do update set
    cobertura_hasta=excluded.cobertura_hasta,dia_corte=excluded.dia_corte,
    precio_centavos=excluded.precio_centavos,estado=excluded.estado,
    verificado_en=excluded.verificado_en,actualizado_por=excluded.actualizado_por;
  get diagnostics saved=row_count;
  return jsonb_build_object('ok',true,'cliente_id',contrato.cliente_id,
     'cliente_servicio_id',contrato.id,'accesos_guardados',saved,'importe_centavos',cents_total,
     'modo','calendario_sin_cobro');
end $function$;
revoke all on function public.goxion_guardar_calendario_contrato_borrador(uuid, jsonb, text) from public,anon,authenticated,service_role;
grant execute on function public.goxion_guardar_calendario_contrato_borrador(uuid, jsonb, text) to service_role;

CREATE OR REPLACE FUNCTION public.goxion_b2_iniciar_ciclo(p_cliente_id uuid, p_periodo date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_cliente record;v_reg record;v_ciclo record;v_fin jsonb;
 v_n int;v_ver int;v_fechas int;v_base bigint;v_base_of bigint;
 v_disc numeric;v_lealtad numeric;v_cargos numeric;
 v_pct int;v_nivel int;v_creados int;v_atrib jsonb;v_comercial bigint;
 v_loyalty_target bigint;v_loyalty_current bigint;v_expected_total bigint;v_actual_total bigint;
begin
 if p_cliente_id is null or p_periodo is null
   or p_periodo<>date_trunc('month',p_periodo)::date then
   raise exception 'Cliente y ciclo válidos requeridos';
 end if;
 select * into v_cliente from public.clientes where id=p_cliente_id for update;
 if not found or v_cliente.estado='suspendido' then raise exception 'Cuenta no elegible';end if;
 select * into v_reg from public.goxion_b2_regimen_cliente
 where cliente_id=p_cliente_id and activo for update;
 if not found or p_periodo<v_reg.periodo_inicio then
  raise exception 'MULTIFECHA_NO_ACTIVADO';
 end if;
 select * into v_ciclo from public.goxion_b2_ciclos
 where cliente_id=p_cliente_id and periodo=p_periodo for update;
 if found then return jsonb_build_object('ok',true,'ciclo_id',v_ciclo.id,
  'repetida',true,'modo','b2_por_acceso','cobrable',false);end if;
 if p_periodo is distinct from v_cliente.periodo_pendiente then
  raise exception 'El ciclo global requiere conciliación previa';
 end if;
 if exists(select 1 from public.pagos where cliente_id=p_cliente_id
  and estado='pagado'
  and public.goxion_periodo_pago_canonico(periodo)=p_periodo) then
  raise exception 'Hay comprobante global pagado; no duplicar';
 end if;
 if exists(select 1 from public.pagos_parciales where cliente_id=p_cliente_id
  and periodo=p_periodo and activo) then
  raise exception 'Existen abonos heredados; requieren conciliación';
 end if;
 if v_cliente.pago_en_revision then raise exception 'Comprobante global en revisión';end if;
 select count(*),count(*) filter(where cal.estado='verificado'
   and cal.precio_centavos>0 and cal.revision>0
   and public.goxion_b2_vencimiento_periodo(cal.cobertura_hasta,cal.dia_corte,p_periodo)>=p_periodo
   and public.goxion_b2_vencimiento_periodo(cal.cobertura_hasta,cal.dia_corte,p_periodo)<(p_periodo+interval '1 month')::date),
 count(distinct public.goxion_b2_vencimiento_periodo(cal.cobertura_hasta,cal.dia_corte,p_periodo)) filter(
  where public.goxion_b2_vencimiento_periodo(cal.cobertura_hasta,cal.dia_corte,p_periodo)>=p_periodo
    and public.goxion_b2_vencimiento_periodo(cal.cobertura_hasta,cal.dia_corte,p_periodo)<(p_periodo+interval '1 month')::date),
 coalesce(sum(cal.precio_centavos),0)::bigint
 into v_n,v_ver,v_fechas,v_base
 from public.cliente_accesos a
 join public.cliente_servicios s on s.id=a.cliente_servicio_id
  and s.activo and not goxion_motor.es_contrato_prepago_v1(s.id) and s.cliente_id=p_cliente_id
 left join public.goxion_calendario_accesos cal
  on cal.cliente_acceso_id=a.id
 where a.cliente_id=p_cliente_id and a.activo;
 if v_n<2 or v_n<>v_ver or v_fechas<2 then
  raise exception 'Calendarios verificados insuficientes';
 end if;
 if exists(select 1 from public.cliente_servicios s where s.cliente_id=p_cliente_id
  and s.activo and not goxion_motor.es_contrato_prepago_v1(s.id) and round(s.monto*100)::bigint is distinct from
   (select coalesce(sum(cal.precio_centavos),0) from public.goxion_calendario_accesos cal
    where cal.cliente_servicio_id=s.id and cal.estado='verificado')) then
  raise exception 'Precio de accesos sin conciliación comercial';
 end if;
 -- Evitar combo cuyo ordinal de acceso es repetido/ambiguo.
 if exists(select 1 from public.cliente_accesos a join public.cliente_servicios s
   on s.id=a.cliente_servicio_id and s.activo and not goxion_motor.es_contrato_prepago_v1(s.id)
   where a.cliente_id=p_cliente_id and a.activo
   group by a.cliente_servicio_id having count(*)<>count(distinct a.ordinal)) then
  raise exception 'Contrato con unidades ambiguas';
 end if;
 v_fin=public.goxion_estado_financiero(p_cliente_id);
 if v_fin->>'fuente_financiera'<>'supabase:goxion_estado_financiero'
   or v_fin->'contrato_financiero'->>'modo'<>'oficial'
   or left(v_fin->>'periodo',7)<>to_char(p_periodo,'YYYY-MM') then
  raise exception 'Estado financiero oficial desactualizado';
 end if;
 v_base_of=round((v_fin->>'subtotal')::numeric*100)::bigint;
 v_disc=coalesce((v_fin->'descuentos'->>'total')::numeric,0);
 v_lealtad=coalesce((v_fin->'descuentos'->>'lealtad')::numeric,0);
 v_cargos=coalesce((v_fin->'cargos'->>'total')::numeric,0);
 if v_base_of is distinct from v_base or v_cargos<>0 then
  raise exception 'B2_PRECIO_O_RECARGO_NO_CONCILIADO';end if;
 v_atrib=public.goxion_b2_validar_atribuciones(p_cliente_id,p_periodo);
 if v_atrib->>'ok'<>'true' or v_atrib->>'conciliado'<>'true' then
  raise exception 'B2_ATRIBUCION_COMERCIAL_PENDIENTE';end if;
 v_comercial=coalesce((v_atrib->>'total_centavos')::bigint,0);
 if v_comercial<>round((v_disc-v_lealtad)*100)::bigint then
  raise exception 'B2_DESCUENTOS_NO_COINCIDEN';end if;
 -- La base no acumulable por acceso concilia contra el motor oficial.
 v_pct=coalesce((v_fin->'lealtad'->>'porcentaje')::numeric,0)::integer;
 v_nivel=coalesce((v_fin->'lealtad'->>'nivel')::int,0);
 if (v_nivel,v_pct) not in ((0,0),(1,3),(2,6)) then
  raise exception 'Nivel de lealtad inconsistente';
 end if;
 -- Protege contra cambios de fecha/precio durante materialización.
 perform 1 from public.goxion_calendario_accesos cal
 join public.cliente_accesos a on a.id=cal.cliente_acceso_id
 where a.cliente_id=p_cliente_id and a.activo for share of cal;
 insert into public.goxion_b2_ciclos(cliente_id,periodo,nivel_lealtad,
  porcentaje_lealtad,racha_inicio)
 values(p_cliente_id,p_periodo,v_nivel,v_pct,v_cliente.pagos_puntuales)
 returning * into v_ciclo;
 insert into public.goxion_b2_cargos(ciclo_id,cliente_id,cliente_servicio_id,
  cliente_acceso_id,periodo,fecha_vencimiento,calendario_revision,base_centavos,
  descuento_original_centavos,descuento_vigente_centavos,
  principal_pendiente_centavos,mora_calculada_hasta)
 select v_ciclo.id,p_cliente_id,a.cliente_servicio_id,a.id,
  p_periodo,public.goxion_b2_vencimiento_periodo(cal.cobertura_hasta,cal.dia_corte,p_periodo),cal.revision,cal.precio_centavos,
  round(cal.precio_centavos*v_pct::numeric/100)::int,
  round(cal.precio_centavos*v_pct::numeric/100)::int,
  cal.precio_centavos-round(cal.precio_centavos*v_pct::numeric/100)::int,
  public.goxion_b2_vencimiento_periodo(cal.cobertura_hasta,cal.dia_corte,p_periodo)
 from public.cliente_accesos a
 join public.cliente_servicios s on s.id=a.cliente_servicio_id and s.activo and not goxion_motor.es_contrato_prepago_v1(s.id)
 join public.goxion_calendario_accesos cal on cal.cliente_acceso_id=a.id
 where a.cliente_id=p_cliente_id and a.activo and cal.estado='verificado';
 get diagnostics v_creados=row_count;
 if v_creados<>v_n then raise exception 'No se preparó la totalidad de accesos';end if;
 -- Fijar la fecha de cálculo de descuentos programados y promociones:
 -- la segunda cuota no puede recalcular el cupón con otra racha virtual.
 update public.goxion_b2_ciclos set
  fuentes_fecha_snapshot=(now() at time zone 'America/Merida')::date
 where id=v_ciclo.id;
 -- Los beneficios comerciales son persistentes; sólo la lealtad se revoca por impuntualidad.
 with sums as (
  select cliente_acceso_id,sum(monto_centavos)::int total,
   coalesce(sum(monto_centavos) filter(where fuente='promocion'),0)::int promo,
   sum(bloqueo_lealtad_centavos)::int bloqueado
  from public.goxion_b2_atribuciones_comerciales
  where cliente_id=p_cliente_id and periodo=p_periodo
  group by cliente_acceso_id
 )
 update public.goxion_b2_cargos b set
  descuento_comercial_centavos=s.total,
  descuento_original_centavos=round(greatest(0,b.base_centavos-s.promo-s.bloqueado)*v_pct::numeric/100)::int,
  descuento_vigente_centavos=round(greatest(0,b.base_centavos-s.promo-s.bloqueado)*v_pct::numeric/100)::int,
  principal_pendiente_centavos=b.base_centavos-s.total-
   round(greatest(0,b.base_centavos-s.promo-s.bloqueado)*v_pct::numeric/100)::int
 from sums s where b.ciclo_id=v_ciclo.id and b.cliente_acceso_id=s.cliente_acceso_id;
 -- Adaptar el redondeo por acceso al importe exacto de lealtad oficial.
 -- La regla porcentual permanece; un residuo de centavos se reparte
 -- proporcionalmente con restos mayores y sin inventar otro descuento.
 v_loyalty_target=round(v_lealtad*100)::bigint;
 select coalesce(sum(descuento_vigente_centavos),0)
 into v_loyalty_current from public.goxion_b2_cargos where ciclo_id=v_ciclo.id;
 if v_loyalty_target<>v_loyalty_current then
   if v_loyalty_current=0 and v_loyalty_target>0 then
      raise exception 'B2_LEALTAD_SIN_BASE_CONCILIADA';end if;
   if abs(v_loyalty_target-v_loyalty_current)>v_n*100 then
      raise exception 'B2_LEALTAD_REDONDEO_NO_CONCILIADO';end if;
   with weights as (
     select id,descuento_vigente_centavos,
       floor(descuento_vigente_centavos::numeric*v_loyalty_target/
         nullif(v_loyalty_current,0))::bigint base,
       (descuento_vigente_centavos::numeric*v_loyalty_target/
         nullif(v_loyalty_current,0)) -
       floor(descuento_vigente_centavos::numeric*v_loyalty_target/
         nullif(v_loyalty_current,0)) fraction
     from public.goxion_b2_cargos where ciclo_id=v_ciclo.id
   ), ranked as (
     select id,base,
       row_number() over(order by fraction desc,id) rn,
       sum(base) over() suma_base
     from weights
   ), apportioned as (
     select id,
       (base+case when rn<=v_loyalty_target-suma_base then 1 else 0 end)::integer exacto
     from ranked
   )
   update public.goxion_b2_cargos b set
     descuento_original_centavos=a.exacto,
     descuento_vigente_centavos=a.exacto,
     principal_pendiente_centavos=b.base_centavos-b.descuento_comercial_centavos-a.exacto
   from apportioned a where b.id=a.id;
 end if;
 -- No cambiar el total de cuenta por pasar de pago global a perfiles.
 v_expected_total=round((v_fin->>'total_actual')::numeric*100)::bigint;
 select coalesce(sum(principal_pendiente_centavos),0)
 into v_actual_total from public.goxion_b2_cargos where ciclo_id=v_ciclo.id;
 if v_actual_total is distinct from v_expected_total then
   raise exception 'B2_TOTAL_NO_COINCIDE_ESTADO_OFICIAL';
 end if;

 if exists(select 1 from public.goxion_b2_cargos
  where ciclo_id=v_ciclo.id and principal_pendiente_centavos<=0)
 then raise exception 'B2_CARGO_CUBIERTO_POR_BENEFICIO_REQUIERE_REVISION';end if;
 return jsonb_build_object('ok',true,'ciclo_id',v_ciclo.id,'accesos',v_creados,
  'porcentaje_lealtad',v_pct,'repetida',false,'modo','b2_por_acceso',
  'cobrable',false,'advertencia','Ciclo creado, aún no hay pagos aprobados');
end $function$;
revoke all on function public.goxion_b2_iniciar_ciclo(uuid, date) from public,anon,authenticated,service_role;
grant execute on function public.goxion_b2_iniciar_ciclo(uuid, date) to service_role;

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
 if v_ciclo.renovacion_anticipada and not public.goxion_b2_anticipado_sin_beneficios_v1(p_cliente_id,p_periodo) then
 return jsonb_build_object('ok',false,'codigo','RENOVACION_BENEFICIO_REQUIERE_CONCILIACION','cobrable',false);end if;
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
revoke all on function public.goxion_b2_cotizar_ciclo(uuid, date, date) from public,anon,authenticated,service_role;
grant execute on function public.goxion_b2_cotizar_ciclo(uuid, date, date) to service_role;

CREATE OR REPLACE FUNCTION public.goxion_b2_aprobar_abono(p_cliente_id uuid, p_cargo_id uuid, p_monto_centavos integer, p_saldo_esperado_centavos integer, p_operation_id uuid, p_nota text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
    declare
     v_cliente record; v_ciclo record; v_cargo record; v_op record; v_cargo_locator record;
      v_hoy date:=(now() at time zone 'America/Merida')::date;
       v_lealtad_perdida boolean; v_daydelta int; v_cobro_mora int;
        v_principal_pago int; v_mora_pago int; v_total int;
         v_estado text; v_streak int; v_label text; v_fin int; v_sum bigint;
          v_res jsonb; v_fechas int; v_siguiente jsonb:=null; v_error_siguiente text:=null;
           v_convertido jsonb:=null; v_error_conversion text:=null;
            v_atrib jsonb; v_item record;
            begin
             if p_cliente_id is null
               or p_cargo_id is null
                 or p_operation_id is null
                   or p_monto_centavos is null
                     or p_monto_centavos<=0
                       or p_saldo_esperado_centavos is null
                         or p_saldo_esperado_centavos<=0
                           or p_monto_centavos>p_saldo_esperado_centavos
                             or length(coalesce(p_nota,''))>400 then
                                raise exception 'Datos de abono multifecha incompletos';
                                 end if;
                                  -- Una sola exclusión para todos los accesos del cliente.
                                   select * into v_cliente from public.clientes where id=p_cliente_id for update;
                                    if not found or v_cliente.estado='suspendido' then raise exception 'Cliente suspendido o inexistente';end if;
                                     -- Idempotencia PERMANENTE, incluso si el ciclo avanzó después del primer intento.
                                      select * into v_op from public.goxion_b2_abonos_aprobados where operation_id=p_operation_id;
                                       if found then
                                         if v_op.cliente_id is distinct from p_cliente_id
                                            or v_op.cargo_id is distinct from p_cargo_id
                                               or v_op.monto_centavos is distinct from p_monto_centavos
                                                  or v_op.concepto is distinct from coalesce(p_nota,'') then
                                                      raise exception 'Operation ID reutilizada con distintos datos';end if;
                                                        return jsonb_build_object('ok',true,'repetida',true,'operation_id',p_operation_id,
                                                           'cargo_id',p_cargo_id,'monto_centavos',v_op.monto_centavos,
                                                              'acreditada_b2',true,'acreditada_global',false);
                                                               end if;
                                                                if not exists(select 1 from public.goxion_b2_regimen_cliente r
                                                                  where r.cliente_id=p_cliente_id and r.activo) then
                                                                     raise exception 'Régimen B2 no habilitado para esta cuenta';
                                                                      end if;
                                                                       select b.ciclo_id into v_cargo_locator
                                                                        from public.goxion_b2_cargos b
                                                                         where b.id=p_cargo_id and b.cliente_id=p_cliente_id;
                                                                          if not found then raise exception 'Cobro no pertenece a la cuenta';end if;
                                                                           select * into v_ciclo from public.goxion_b2_ciclos
                                                                            where id=v_cargo_locator.ciclo_id and cliente_id=p_cliente_id for update;
                                                                             if not found or v_ciclo.estado<>'pendiente' then
                                                                               raise exception 'Ciclo B2 liquidado o inexistente';end if;
                                                                                if v_ciclo.periodo is distinct from v_cliente.periodo_pendiente then
                                                                                   raise exception 'Estado global cambió, requiere conciliación';end if;
                                                                                   -- Una promoción/cupón que cambió desde la creación del ciclo NO
                                                                                   -- puede cobrarse sobre la asignación comercial anterior.
                                                                                    v_atrib=public.goxion_b2_validar_atribuciones(p_cliente_id,v_ciclo.periodo);
                                                                                     if v_atrib->>'ok'<>'true' or v_atrib->>'conciliado'<>'true'
                                                                                      then raise exception 'B2_BENEFICIOS_CAMBIARON_DESDE_CICLO';end if;
                                                                                      -- Bloquear todas las obligaciones, ordenadas, para evitar dobles cruces.
                                                                                       perform 1 from public.goxion_b2_cargos b
                                                                                        where b.ciclo_id=v_ciclo.id order by b.id for update;
                                                                                         -- Si algún acceso ya venció y sigue impago, se pierde la racha
                                                                                          -- global y el descuento de TODOS los accesos aún pendientes.
                                                                                           select v_ciclo.lealtad_perdida
  or exists(select 1 from public.goxion_b2_prorrogas pr
    where pr.ciclo_id=v_ciclo.id and pr.estado='aprobada')
  or exists(select 1 from public.goxion_b2_cargos b
    where b.ciclo_id=v_ciclo.id and b.fecha_vencimiento<v_hoy and not b.liquidado
      and not exists(select 1 from public.goxion_b2_prorrogas pr
        where pr.cargo_id=b.id and pr.estado='aprobada' and pr.fecha_pactada>=v_hoy))
into v_lealtad_perdida;
                                                                                                           if v_lealtad_perdida then
                                                                                                              update public.goxion_b2_ciclos set lealtad_perdida=true
                                                                                                                   where id=v_ciclo.id;
                                                                                                                      update public.goxion_b2_cargos set
                                                                                                                          principal_pendiente_centavos=principal_pendiente_centavos+descuento_vigente_centavos,
                                                                                                                              descuento_vigente_centavos=0
                                                                                                                                  where ciclo_id=v_ciclo.id and not liquidado and descuento_vigente_centavos>0
 and (fecha_vencimiento<v_hoy or exists(select 1 from public.goxion_b2_prorrogas pr
      where pr.cargo_id=goxion_b2_cargos.id and pr.estado='aprobada'));
                                                                                                                                   end if;
                                                                                                                                    -- Cada obligación genera mora POR SEPARADO desde el día posterior
                                                                                                                                     -- a su vencimiento; 5% al día del saldo principal, tope 50% de SU base.
                                                                                                                                      -- Un abono posterior reduce el saldo para la siguiente actualización.
                                                                                                                                       update public.goxion_b2_cargos b set
                                                                                                                                         mora_generada_centavos=b.mora_generada_centavos+
                                                                                                                                            least(greatest(0,round(b.base_centavos*.5)::int-b.mora_generada_centavos),
                                                                                                                                                greatest(0,v_hoy-greatest(b.mora_calculada_hasta,b.fecha_vencimiento))*
                                                                                                                                                     round(b.principal_pendiente_centavos*.05)::int),
                                                                                                                                                       mora_pendiente_centavos=b.mora_pendiente_centavos+
                                                                                                                                                          least(greatest(0,round(b.base_centavos*.5)::int-b.mora_generada_centavos),
                                                                                                                                                              greatest(0,v_hoy-greatest(b.mora_calculada_hasta,b.fecha_vencimiento))*
                                                                                                                                                                   round(b.principal_pendiente_centavos*.05)::int),
                                                                                                                                                                     mora_calculada_hasta=greatest(b.mora_calculada_hasta,v_hoy)
                                                                                                                                                                      where b.ciclo_id=v_ciclo.id and not b.liquidado
                                                                                                                                                                        and not exists(select 1 from public.goxion_b2_prorrogas pr
                                                                                                                                                                            where pr.cargo_id=b.id and pr.estado='aprobada'
                                                                                                                                                                                  and pr.fecha_pactada>=v_hoy);
                                                                                                                                                                                   select * into v_cargo from public.goxion_b2_cargos
                                                                                                                                                                                    where id=p_cargo_id for update;
                                                                                                                                                                                     if v_cargo.liquidado then raise exception 'Cargo B2 ya liquidado';end if;
                                                                                                                                                                                      v_total=v_cargo.principal_pendiente_centavos+v_cargo.mora_pendiente_centavos;
                                                                                                                                                                                       if v_total is distinct from p_saldo_esperado_centavos then
                                                                                                                                                                                         raise exception 'SALDO_B2_DESACTUALIZADO: %', v_total;end if;
                                                                                                                                                                                          if p_monto_centavos>v_total then raise exception 'Abono superior al saldo';end if;
                                                                                                                                                                                           v_principal_pago=least(v_cargo.principal_pendiente_centavos,p_monto_centavos);
                                                                                                                                                                                            v_mora_pago=p_monto_centavos-v_principal_pago;
                                                                                                                                                                                             update public.goxion_b2_cargos b set
                                                                                                                                                                                               principal_pendiente_centavos=principal_pendiente_centavos-v_principal_pago,
                                                                                                                                                                                                 mora_pendiente_centavos=mora_pendiente_centavos-v_mora_pago,
                                                                                                                                                                                                   liquidado=(v_total=p_monto_centavos)
                                                                                                                                                                                                    where id=p_cargo_id;
                                                                                                                                                                                                     insert into public.goxion_b2_abonos_aprobados(operation_id,cargo_id,cliente_id,
                                                                                                                                                                                                       monto_centavos,aplicado_principal_centavos,aplicado_mora_centavos,
                                                                                                                                                                                                         fecha_aprobacion,concepto)
                                                                                                                                                                                                          values(p_operation_id,p_cargo_id,p_cliente_id,p_monto_centavos,
                                                                                                                                                                                                            v_principal_pago,v_mora_pago,v_hoy,coalesce(p_nota,''));
                                                                                                                                                                                                             -- El estado de la CUENTA sólo cambia una vez, cuando están liquidadas
                                                                                                                                                                                                              -- TODAS las unidades: pagos ya aprobados no pierden su importe.
                                                                                                                                                                                                               select count(*) into v_fin from public.goxion_b2_cargos
                                                                                                                                                                                                                where ciclo_id=v_ciclo.id and not liquidado;
                                                                                                                                                                                                                 if v_fin=0 then
                                                                                                                                                                                                                   v_streak=case when v_lealtad_perdida then 0 else v_ciclo.racha_inicio+1 end;
                                                                                                                                                                                                                     update public.goxion_b2_ciclos set
                                                                                                                                                                                                                        estado='liquidado',liquidado_en=now(),racha_aplicada=true
                                                                                                                                                                                                                           where id=v_ciclo.id and estado='pendiente';
                                                                                                                                                                                                                             if not found then raise exception 'Ciclo ya cerrado';end if;
                                                                                                                                                                                                                               select coalesce(sum(monto_centavos),0) into v_sum
                                                                                                                                                                                                                                  from public.goxion_b2_abonos_aprobados a
                                                                                                                                                                                                                                     join public.goxion_b2_cargos b on b.id=a.cargo_id
                                                                                                                                                                                                                                        where b.ciclo_id=v_ciclo.id;
                                                                                                                                                                                                                                          v_label=(array['enero', 'febrero','marzo','abril','mayo','junio',
                                                                                                                                                                                                                                             'julio','agosto','septiembre','octubre','noviembre','diciembre'])
                                                                                                                                                                                                                                                 [extract(month from v_ciclo.periodo)::integer]
                                                                                                                                                                                                                                                     || ' de ' ||
                                                                                                                                                                                                                                                          extract(year from v_ciclo.periodo)::integer;
                                                                                                                                                                                                                                                            if exists(select 1 from public.pagos where cliente_id=p_cliente_id
                                                                                                                                                                                                                                                                and public.goxion_periodo_pago_canonico(periodo)=v_ciclo.periodo) then
                                                                                                                                                                                                                                                                   raise exception 'Pago global ya existe: impedir doble acreditación';
                                                                                                                                                                                                                                                                     end if;
                                                                                                                                                                                                                                                                       -- Sólo ESTA transacción puede insertar el recibo global B2.
                                                                                                                                                                                                                                                                         -- El trigger de guardia bloqueará cualquier aprobación mensual paralela.
                                                                                                                                                                                                                                                                           perform pg_catalog.set_config('goxion.b2_recibo_autorizado',v_ciclo.id::text,true);
                                                                                                                                                                                                                                                                             -- ÚNICO comprobante consolidado para historial y triggers existentes.
                                                                                                                                                                                                                                                                               insert into public.pagos(cliente_id,fecha,periodo,monto,estado,notas,
                                                                                                                                                                                                                                                                                  puntual,lealtad_efecto,racha_resultado)
                                                                                                                                                                                                                                                                                    values(p_cliente_id,v_hoy,v_label, v_sum::numeric/100,'pagado',
                                                                                                                                                                                                                                                                                       'B2: liquidación de vencimientos por acceso',
                                                                                                                                                                                                                                                                                          not v_lealtad_perdida,
                                                                                                                                                                                                                                                                                             case when v_lealtad_perdida then 'reinicio' else 'sumo' end,v_streak);
                                                                                                                                                                                                                                                                                               perform pg_catalog.set_config('goxion.b2_recibo_autorizado','',true);
                                                                                                                                                                                                                                                                                                 -- Sólo el recibo consolidado dispara el consumo existente de beneficios.
                                                                                                                                                                                                                                                                                                   -- Comprobar el mismo monto/origen; cualquier diferencia revierte el recibo
                                                                                                                                                                                                                                                                                                     -- y todas las aplicaciones de este comprobante.
                                                                                                                                                                                                                                                                                                       for v_item in
                                                                                                                                                                                                                                                                                                          select fuente,referencia_id,sum(monto_centavos) cents
                                                                                                                                                                                                                                                                                                             from public.goxion_b2_atribuciones_comerciales
                                                                                                                                                                                                                                                                                                                where cliente_id=p_cliente_id and periodo=v_ciclo.periodo
                                                                                                                                                                                                                                                                                                                   group by fuente,referencia_id
                                                                                                                                                                                                                                                                                                                     loop
                                                                                                                                                                                                                                                                                                                        if v_item.fuente='programado' and not exists(
                                                                                                                                                                                                                                                                                                                            select 1 from public.beneficio_aplicaciones a
                                                                                                                                                                                                                                                                                                                                where a.beneficio_id=v_item.referencia_id
                                                                                                                                                                                                                                                                                                                                     and a.cliente_id=p_cliente_id and a.periodo=v_ciclo.periodo
                                                                                                                                                                                                                                                                                                                                          and a.estado='consumido'
                                                                                                                                                                                                                                                                                                                                               and round(a.monto_aplicado*100)::bigint=v_item.cents) then
                                                                                                                                                                                                                                                                                                                                                   raise exception 'B2_CONSUMO_BENEFICIO_NO_COINCIDE';end if;
                                                                                                                                                                                                                                                                                                                                                      if v_item.fuente='promocion' and not (
                                                                                                                                                                                                                                                                                                                                                          exists(select 1 from public.promocion_adquisicion_aplicaciones a
                                                                                                                                                                                                                                                                                                                                                               where a.adquisicion_id=v_item.referencia_id
                                                                                                                                                                                                                                                                                                                                                                     and a.cliente_id=p_cliente_id and a.periodo=v_ciclo.periodo
                                                                                                                                                                                                                                                                                                                                                                           and a.estado='consumido'
                                                                                                                                                                                                                                                                                                                                                                                 and round(a.ahorro_aplicado*100)::bigint=v_item.cents)
                                                                                                                                                                                                                                                                                                                                                                                     or exists(select 1 from public.promocion_aplicaciones a
                                                                                                                                                                                                                                                                                                                                                                                          where a.asignacion_id=v_item.referencia_id
                                                                                                                                                                                                                                                                                                                                                                                                and a.cliente_id=p_cliente_id and a.periodo=v_ciclo.periodo
                                                                                                                                                                                                                                                                                                                                                                                                      and a.estado='consumido'
                                                                                                                                                                                                                                                                                                                                                                                                            and round(a.ahorro_aplicado*100)::bigint=v_item.cents)) then
                                                                                                                                                                                                                                                                                                                                                                                                                raise exception 'B2_CONSUMO_PROMOCION_NO_COINCIDE';end if;
                                                                                                                                                                                                                                                                                                                                                                                                                   if v_item.fuente='trato_justo' and exists(
                                                                                                                                                                                                                                                                                                                                                                                                                       select 1 from public.trato_justo_compensaciones a
                                                                                                                                                                                                                                                                                                                                                                                                                           where a.id=v_item.referencia_id and a.cliente_id=p_cliente_id and a.activo)
                                                                                                                                                                                                                                                                                                                                                                                                                               then raise exception 'B2_CONSUMO_TRATO_JUSTO_NO_COINCIDE';end if;
                                                                                                                                                                                                                                                                                                                                                                                                                                 end loop;
                                                                                                                                                                                                                                                                                                                                                                                                                                   update public.clientes set
                                                                                                                                                                                                                                                                                                                                                                                                                                      pagos_puntuales=v_streak,estado='pagado',pago_en_revision=false,
                                                                                                                                                                                                                                                                                                                                                                                                                                         periodo_pendiente=(v_ciclo.periodo+interval '1 month')::date,
                                                                                                                                                                                                                                                                                                                                                                                                                                            pago_revision_estado='aprobado',pago_revision_mensaje=null,
                                                                                                                                                                                                                                                                                                                                                                                                                                               pago_revision_monto_faltante=0,pago_revision_updated_at=now()
                                                                                                                                                                                                                                                                                                                                                                                                                                                 where id=p_cliente_id;
                                                                                                                                                                                                                                                                                                                                                                                                                                                   -- Siguiente vencimiento de cada acceso (29/30/31 sujeto a mes).
                                                                                                                                                                                                                                                                                                                                                                                                                                                     -- Sólo se renuevan los calendarios de accesos y servicios ACTIVOS:
                                                                                                                                                                                                                                                                                                                                                                                                                                                       -- un calendario de un servicio ya cancelado no se toca (el trigger
                                                                                                                                                                                                                                                                                                                                                                                                                                                         -- goxion_validar_calendario_acceso rechaza cualquier update de un
                                                                                                                                                                                                                                                                                                                                                                                                                                                           -- calendario inactivo y revertiría el cierre entero). Mismo patrón
                                                                                                                                                                                                                                                                                                                                                                                                                                                             -- que la regla por-cargo (Fase 2) y la conversión: de cuenta a activo.
                                                                                                                                                                                                                                                                                                                                                                                                                                                               update public.goxion_calendario_accesos cal set
                                                                                                                                                                                                                                                                                                                                                                                                                                                                   cobertura_hasta=make_date(
                                                                                                                                                                                                                                                                                                                                                                                                                                                                        extract(year from v_ciclo.periodo+interval '1 month')::integer,
                                                                                                                                                                                                                                                                                                                                                                                                                                                                             extract(month from v_ciclo.periodo+interval '1 month')::integer,
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  least(cal.dia_corte,
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        extract(day from
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                date_trunc('month', v_ciclo.periodo+interval '2 months')-interval '1 day')::integer)),
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    verificado_en=now(),actualizado_por='b2:renovacion_acreditada'
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      where cal.cliente_id=p_cliente_id and cal.estado='verificado'
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          and exists(select 1 from public.goxion_b2_cargos b
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               where b.ciclo_id=v_ciclo.id and b.cliente_acceso_id=cal.cliente_acceso_id)
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   and exists(select 1 from public.cliente_accesos a
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        join public.cliente_servicios s on s.id=a.cliente_servicio_id
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             where a.id=cal.cliente_acceso_id and a.activo and s.activo
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    and s.cliente_id=p_cliente_id);
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      -- Conversión automática a fecha única (Fase 7, principio 9): si al
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        -- cerrar el ciclo queda UNA sola fecha de cobro entre los calendarios
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          -- verificados de los accesos activos, el régimen B2 se desactiva en
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            -- esta misma operación y el cliente pasa a fecha única desde el
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              -- siguiente periodo. La conversión vive dentro del propio motor
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                -- (en el cierre de ciclo), no en otro proceso.
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  -- Se mide en FECHAS, no en servicios: un cliente con un solo
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    -- servicio pero dos fechas (Nayeli: Vix días 6 y 30) no se convierte.
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      select count(distinct cal.dia_corte) into v_fechas
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         from public.goxion_calendario_accesos cal
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            join public.cliente_accesos a on a.id=cal.cliente_acceso_id
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               join public.cliente_servicios s on s.id=a.cliente_servicio_id
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   and s.activo and s.cliente_id=p_cliente_id
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      where cal.cliente_id=p_cliente_id and cal.estado='verificado'
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          and a.activo;
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            if v_fechas=1 then
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               begin
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   v_convertido=public.goxion_b2_desactivar_cliente(
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         p_cliente_id,true,'sistema:cierre-ciclo',
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               'una sola fecha al cerrar el ciclo');
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  exception when others then
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      get stacked diagnostics v_error_conversion=MESSAGE_TEXT;
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         end;
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           end if;
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             -- Si no se convirtió (más de una fecha, o la conversión falló), se
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               -- prepara el siguiente ciclo B2 como hoy. Si la conversión falló,
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 -- iniciar_ciclo fallará igual y quedará en revisión por Admin: el
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   -- cierre NO se revierte por eso.
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     if coalesce(v_convertido->>'regimen_activo','true')<>'false' then
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        begin
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            v_siguiente=public.goxion_b2_iniciar_ciclo(
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  p_cliente_id,(v_ciclo.periodo+interval '1 month')::date);
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     exception when others then
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         get stacked diagnostics v_error_siguiente=MESSAGE_TEXT;
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            end;
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              end if;
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               end if;
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                return jsonb_build_object('ok',true,'repetida',false,'operation_id',p_operation_id,
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  'cargo_id',p_cargo_id,'monto_centavos',p_monto_centavos,
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    'saldo_restante_centavos',v_total-p_monto_centavos,
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      'mora_aplicada_centavos',v_mora_pago,'principal_aplicado_centavos',v_principal_pago,
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        'ciclo_liquidado',v_fin=0,'lealtad_perdida',v_lealtad_perdida,
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          'proximo_ciclo_preparado',coalesce(v_siguiente->>'ok','false')='true',
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            'proximo_ciclo_requiere_revision',v_error_siguiente is not null,
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              'convertido_fecha_unica',coalesce(v_convertido->>'regimen_activo','true')='false',
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                'conversion_requiere_revision',coalesce(v_fechas,0)=1 and coalesce(v_convertido->>'regimen_activo','true')<>'false',
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  'error_conversion',v_error_conversion,
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    'acreditada_b2',true,'acreditada_global',v_fin=0);
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    end;
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    $function$;
revoke all on function public.goxion_b2_aprobar_abono(uuid, uuid, integer, integer, uuid, text) from public,anon,authenticated,service_role;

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
revoke all on function public.goxion_b2_congelar_calendario_en_ciclo() from public,anon,authenticated,service_role;
grant execute on function public.goxion_b2_congelar_calendario_en_ciclo() to service_role;

CREATE OR REPLACE FUNCTION public.goxion_b2_aprobar_comprobante(p_cliente_id uuid, p_reporte_id uuid, p_asignaciones jsonb, p_operation_id uuid, p_actor text, p_excepcion_parcial boolean DEFAULT false, p_motivo text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_cliente record;v_reporte record;v_ciclo record;v_cargo record;v_line record;
 v_items int;v_total bigint:=0;v_cargo_id uuid;v_approval_id uuid;
 v_expected int;v_amount int;v_response jsonb;v_results jsonb:='[]'::jsonb;
 v_seen uuid[]:=array[]::uuid[];v_return jsonb;
begin
 if p_cliente_id is null or p_reporte_id is null or p_operation_id is null
  or length(btrim(coalesce(p_actor,''))) not between 3 and 120
  or jsonb_typeof(p_asignaciones) is distinct from 'array'
  or (p_excepcion_parcial and length(btrim(coalesce(p_motivo,'')))<10) then
   raise exception 'APROBACION_B2_INVALIDA';
 end if;
 v_items=jsonb_array_length(p_asignaciones);
 if v_items not between 1 and 80 then raise exception 'CARGOS_B2_INVALIDOS';end if;
 -- Misma orden de locks que la RPC de abonos, evitando interbloqueos.
 select id,periodo_pendiente into v_cliente from public.clientes
  where id=p_cliente_id for update;
 if not found then raise exception 'CLIENTE_NO_EXISTE';end if;
 select * into v_reporte from public.goxion_b2_comprobantes
  where id=p_reporte_id and cliente_id=p_cliente_id for update;
 if not found then raise exception 'COMPROBANTE_NO_EXISTE';end if;
 if v_reporte.estado='aprobado' then
  if v_reporte.aprobado_operation_id is distinct from p_operation_id
    or v_reporte.asignaciones_aprobadas is distinct from p_asignaciones
    or v_reporte.aprobado_por is distinct from p_actor
    or coalesce((v_reporte.resultado->>'excepcion_parcial')::boolean,false) is distinct from p_excepcion_parcial
    or coalesce(v_reporte.resultado->>'motivo','') is distinct from coalesce(p_motivo,'')
  then raise exception 'COMPROBANTE_IDEMPOTENCIA_INCOMPATIBLE';end if;
  return v_reporte.resultado || jsonb_build_object('repetido',true);
 end if;
 if v_reporte.estado<>'reportado' then
  raise exception 'COMPROBANTE_NO_APROBABLE';
 end if;
 if v_reporte.periodo is distinct from v_cliente.periodo_pendiente then
  raise exception 'PERIODO_B2_DESACTUALIZADO';
 end if;
 select * into v_ciclo from public.goxion_b2_ciclos
 where id=v_reporte.ciclo_id and cliente_id=p_cliente_id
   and periodo=v_reporte.periodo for update;
 if not found or v_ciclo.estado<>'pendiente' then
  raise exception 'CICLO_NO_APROBABLE';
 end if;
 -- Validación previa de identidad y suma. Se procesan en orden de cargo
 -- para bloquear en orden estable y no decidir montos desde JavaScript.
 for v_line in
  select value from jsonb_array_elements(p_asignaciones) value
  order by value->>'cargo_id'
 loop
  if jsonb_typeof(v_line.value) is distinct from 'object'
    or (v_line.value->>'cargo_id') is null
    or (v_line.value->>'operation_id') is null
    or (v_line.value->>'monto_centavos') is null
    or (v_line.value->>'saldo_esperado_centavos') is null then
    raise exception 'ASIGNACION_B2_INCOMPLETA';
  end if;
  v_cargo_id=(v_line.value->>'cargo_id')::uuid;
  v_approval_id=(v_line.value->>'operation_id')::uuid;
  v_amount=(v_line.value->>'monto_centavos')::int;
  v_expected=(v_line.value->>'saldo_esperado_centavos')::int;
  if v_cargo_id=any(v_seen) or v_amount<=0 or v_expected<=0
    or (not p_excepcion_parcial and v_amount<>v_expected)
    or (p_excepcion_parcial and v_amount>v_expected) then
    raise exception 'ASIGNACION_B2_DUPLICADA_O_IMPORTE_NO_VALIDO';
  end if;
  v_seen=array_append(v_seen,v_cargo_id);
  select id,cliente_id,ciclo_id,liquidado into v_cargo
    from public.goxion_b2_cargos where id=v_cargo_id for update;
  if not found or v_cargo.cliente_id is distinct from p_cliente_id
   or v_cargo.ciclo_id is distinct from v_reporte.ciclo_id or v_cargo.liquidado then
   raise exception 'CARGO_B2_NO_PERTENECE_AL_COMPROBANTE';
  end if;
  v_total=v_total+v_amount;
 end loop;
 if v_total is distinct from v_reporte.monto_reportado_centavos then
   raise exception 'COMPROBANTE_NO_CUADRA_CON_CARGOS';
 end if;
 -- La asignación Admin no puede cambiar los accesos elegidos en Index.
 -- El orden no afecta la identidad de las obligaciones.
 if v_reporte.cargos_solicitados is null
  or coalesce(array_length(v_reporte.cargos_solicitados,1),0)<>v_items
  or (select array_agg(e.id order by e.id)
      from unnest(v_reporte.cargos_solicitados) as e(id))
       is distinct from
     (select array_agg(e.id order by e.id)
      from unnest(v_seen) as e(id)) then
    raise exception 'COMPROBANTE_CARGOS_NO_COINCIDEN_CON_SOLICITUD';
 end if;
 -- Aplicación real: cada abono revalida el saldo dentro del mismo lock,
 -- incluyendo mora, lealtad y fecha; un fallo revierte TODO el comprobante.
 for v_line in
  select value from jsonb_array_elements(p_asignaciones) value
  order by value->>'cargo_id'
 loop
  v_cargo_id=(v_line.value->>'cargo_id')::uuid;
  v_approval_id=(v_line.value->>'operation_id')::uuid;
  v_amount=(v_line.value->>'monto_centavos')::int;
  v_expected=(v_line.value->>'saldo_esperado_centavos')::int;
  v_response=public.goxion_b2_aprobar_abono(
    p_cliente_id,v_cargo_id,v_amount,v_expected,v_approval_id,
    case when p_excepcion_parcial
      then 'Excepción Admin: '||p_motivo
      else 'Comprobante B2 aprobado: '||p_reporte_id::text end
  );
  if v_response->>'ok' is distinct from 'true' then
   raise exception 'ACREDITACION_INDIVIDUAL_NO_CONFIRMADA';
  end if;
  insert into public.goxion_b2_comprobante_aplicaciones(
   reporte_id,cargo_id,operation_id,monto_centavos
  ) values(p_reporte_id,v_cargo_id,v_approval_id,v_amount);
  v_results=v_results||jsonb_build_array(jsonb_build_object(
    'cargo_id',v_cargo_id,'monto_centavos',v_amount,'resultado',v_response));
 end loop;
 v_return=jsonb_build_object('ok',true,'repetido',false,
  'comprobante_id',p_reporte_id,'operation_id',p_operation_id,
  'monto_aprobado_centavos',v_total,'aplicaciones',v_results,
  'estado','aprobado','actor',p_actor,
  'excepcion_parcial',p_excepcion_parcial,'motivo',coalesce(p_motivo,''));
 update public.goxion_b2_comprobantes set
  estado='aprobado',aprobado_operation_id=p_operation_id,
  aprobado_por=p_actor,aprobado_en=now(),resultado=v_return,
  asignaciones_aprobadas=p_asignaciones
 where id=p_reporte_id;
 return v_return;
end $function$;
revoke all on function public.goxion_b2_aprobar_comprobante(uuid, uuid, jsonb, uuid, text, boolean, text) from public,anon,authenticated,service_role;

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
revoke all on function public.goxion_b2_registrar_comprobante_seguro(uuid, uuid, integer, text, uuid, uuid[]) from public,anon,authenticated,service_role;
grant execute on function public.goxion_b2_registrar_comprobante_seguro(uuid, uuid, integer, text, uuid, uuid[]) to service_role;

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
revoke all on function public.goxion_b2_fuentes_comerciales(uuid, date) from public,anon,authenticated,service_role;
grant execute on function public.goxion_b2_fuentes_comerciales(uuid, date) to service_role;

CREATE OR REPLACE FUNCTION public.goxion_b2_bloquear_mutacion_atribucion()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_id uuid; v_periodo date;
begin
 v_id=case when tg_op='INSERT' then new.cliente_id else old.cliente_id end;
 v_periodo=case when tg_op='INSERT' then new.periodo else old.periodo end;
 perform 1 from public.clientes where id=v_id for update;
 if not found then raise exception 'ATRIBUCION_CLIENTE_NO_EXISTE';end if;
 if exists(select 1 from public.goxion_b2_ciclos where cliente_id=v_id and periodo=v_periodo) then
   if tg_op<>'INSERT' or not exists(
     select 1
     from public.goxion_b2_ciclos c
     join public.clientes cl on cl.id=c.cliente_id and cl.periodo_pendiente=c.periodo
     join public.goxion_b2_regimen_cliente r on r.cliente_id=c.cliente_id and r.activo
     join public.cliente_accesos a on a.id=new.cliente_acceso_id and a.cliente_id=c.cliente_id and a.activo
     join public.cliente_servicios s on s.id=a.cliente_servicio_id and s.cliente_id=c.cliente_id and s.activo and s.alta_independiente
     join public.goxion_calendario_accesos cal on cal.cliente_acceso_id=a.id and cal.estado='verificado'
     where c.cliente_id=v_id and c.periodo=v_periodo and c.estado='pendiente'
       and s.alta_fecha_solicitada is not null
       and cal.cobertura_hasta>=v_periodo and cal.cobertura_hasta<(v_periodo+interval '1 month')::date
       and not exists(select 1 from public.goxion_b2_cargos b where b.cliente_acceso_id=a.id and b.periodo=v_periodo)
       -- Los beneficios de una contratación añadida únicamente amplían la
       -- atribución elegible: nunca redistribuyen una asignación anterior.
       and new.fuente in ('especial','programado') and new.bloqueo_lealtad_centavos=0
       and not exists(select 1 from public.beneficio_aplicaciones ba
          where ba.beneficio_id=new.referencia_id and ba.cliente_id=v_id
            and ba.periodo=v_periodo and ba.estado='consumido')
   ) then raise exception 'ATRIBUCION_CICLO_INMUTABLE';end if;
 end if;
 if tg_op='UPDATE' and (new.cliente_id is distinct from old.cliente_id or new.periodo is distinct from old.periodo) then
   raise exception 'ATRIBUCION_NO_TRANSFERIBLE';end if;
 if tg_op='DELETE' then return old; end if;
 return new;
end $function$;
revoke all on function public.goxion_b2_bloquear_mutacion_atribucion() from public,anon,authenticated,service_role;
grant execute on function public.goxion_b2_bloquear_mutacion_atribucion() to service_role;

CREATE OR REPLACE FUNCTION public.goxion_b2_desactivar_cliente(p_cliente_id uuid, p_confirmado boolean, p_actor text, p_motivo text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
    declare v_cliente record;v_reg record;
    begin
     if p_cliente_id is null or p_confirmado is distinct from true
       or length(btrim(coalesce(p_actor,'')))<3 or length(p_actor)>120 then
          raise exception 'La unificación requiere confirmación Admin';end if;
           select * into v_cliente from public.clientes where id=p_cliente_id for update;
            if not found then raise exception 'Cliente inexistente';end if;
             select * into v_reg from public.goxion_b2_regimen_cliente
              where cliente_id=p_cliente_id for update;
               if not found or not v_reg.activo then
                 return jsonb_build_object('ok',true,'repetida',true,'regimen_activo',false);
                  end if;
                   if exists(select 1 from public.goxion_b2_ciclos
                     where cliente_id=p_cliente_id and estado<>'liquidado') then
                       raise exception 'No unificar con obligaciones pendientes; conciliar/prorratear primero';
                        end if;
                         -- Deshabilita sólo la ruta B2. Admin debe confirmar que los calendarios
                          -- unificados estén efectivamente guardados y su precio/cobertura no cambia.
                           -- Sólo cuentan los calendarios de accesos y servicios ACTIVOS: un
                            -- calendario de un servicio ya cancelado no bloquea la unificación
                             -- (mismo patrón que la regla por-cargo de la Fase 2: de cuenta a activo).
                              if exists(select 1 from public.goxion_calendario_accesos cal
                                  join public.cliente_accesos a on a.id=cal.cliente_acceso_id
                                      join public.cliente_servicios s on s.id=a.cliente_servicio_id
                                           and s.activo and not goxion_motor.es_contrato_prepago_v1(s.id) and s.cliente_id=p_cliente_id
                                               where cal.cliente_id=p_cliente_id and cal.estado='verificado'
                                                    and a.activo
                                                         and cal.dia_corte is distinct from v_cliente.dia_pago) then
                                                            raise exception 'Fechas independientes siguen activas; unificar calendario en Admin';
                                                             end if;
                                                              update public.goxion_b2_regimen_cliente set activo=false,
                                                                 autorizado_por=p_actor where cliente_id=p_cliente_id;
                                                                  -- Rastro de auditoría: cada unificación (manual o automática) deja
                                                                   -- su primera fila real en goxion_b2_auditoria (principio 8 del diseño).
                                                                    -- Los literales deben estar admitidos por las CHECK de la tabla
                                                                     -- (accion IN ('crear','actualizar','eliminar'), entidad IN
                                                                      -- ('obligacion','abono','imputacion')): la unificación ES una
                                                                       -- actualización del régimen que gobierna las obligaciones; el detalle
                                                                        -- (qué cambió, quién, por qué) vive en antes/despues.
                                                                         insert into public.goxion_b2_auditoria(accion,antes,cliente_id,despues,entidad,entidad_id,ocurrido_en)
                                                                          values('actualizar',
                                                                             jsonb_build_object('regimen_activo',true),
                                                                                p_cliente_id,
                                                                                   jsonb_build_object('regimen_activo',false,'actor',p_actor,'motivo',coalesce(p_motivo,'')),
                                                                                      'obligacion',p_cliente_id,now());
                                                                                       return jsonb_build_object('ok',true,'regimen_activo',false,'cobrable_global',true);
                                                                                       end $function$;
revoke all on function public.goxion_b2_desactivar_cliente(uuid, boolean, text, text) from public,anon,authenticated,service_role;
grant execute on function public.goxion_b2_desactivar_cliente(uuid, boolean, text, text) to service_role;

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
    on s.id=a.cliente_servicio_id and s.cliente_id=p_cliente_id and s.activo and not goxion_motor.es_contrato_prepago_v1(s.id)
  left join public.goxion_calendario_accesos cal
    on cal.cliente_acceso_id=a.id
  where a.cliente_id=p_cliente_id and a.activo;

  -- Los precios de los accesos tienen que conciliar contra el contrato:
  -- un descuento NO es una reducción de precio base.
  select count(*)::int into v_precios_inconsistentes
  from public.cliente_servicios s
  where s.cliente_id=p_cliente_id and s.activo and not goxion_motor.es_contrato_prepago_v1(s.id)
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
revoke all on function public.goxion_hibrido_plan_transicion_v1(uuid, date) from public,anon,authenticated,service_role;
grant execute on function public.goxion_hibrido_plan_transicion_v1(uuid, date) to service_role;

CREATE OR REPLACE FUNCTION public.goxion_hibrido_estado_compatibilidad_v1(p_cliente_id uuid, p_hoy date DEFAULT ((now() AT TIME ZONE 'America/Mexico_City'::text))::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_periodo date;
  v_regimen boolean := false;
  v_ciclo boolean := false;
  v_historico_pendiente boolean := false;
  v_legacy jsonb;
  v_cotizacion jsonb;
  v_cargos jsonb;
  v_n int;
  v_activas int;
  v_pagadas int;
  v_sum bigint;
  v_total bigint;
  v_mora bigint;
  v_descuentos bigint;
  v_proximo date;
  v_vencimiento_efectivo date;
  v_dias_atraso int;
  v_dias_distintos int;
  v_estado text;
begin
  if p_cliente_id is null or p_hoy is null then
    raise exception 'CLIENTE_Y_FECHA_OBLIGATORIOS';
  end if;

  select c.periodo_pendiente into v_periodo
  from public.clientes c where c.id=p_cliente_id;
  if not found or v_periodo is null
    or v_periodo<>date_trunc('month',v_periodo)::date then
    return jsonb_build_object('ok',false,'codigo','PERIODO_NO_CONCILIADO',
      'cobrable',false,'publicable',false,'requiere_revision',true);
  end if;

  select coalesce(r.activo,false) into v_regimen
  from public.goxion_b2_regimen_cliente r where r.cliente_id=p_cliente_id;
  v_regimen := coalesce(v_regimen,false);
  select exists(select 1 from public.goxion_b2_ciclos ci
    where ci.cliente_id=p_cliente_id and ci.periodo=v_periodo)
  into v_ciclo;

  -- El historial no desaparece al cambiar de ciclo o dejar el régimen B2.
  select exists(select 1 from public.goxion_b2_cargos b
    where b.cliente_id=p_cliente_id and b.periodo<>v_periodo
      and not public.goxion_b2_periodo_abierto_v1(p_cliente_id,b.periodo)
      and not b.liquidado
      and (b.principal_pendiente_centavos>0 or b.mora_pendiente_centavos>0))
  into v_historico_pendiente;
  if v_historico_pendiente then
    return jsonb_build_object('ok',false,'codigo','B2_HISTORICO_PENDIENTE',
      'cobrable',false,'publicable',false,'requiere_revision',true,
      'periodo',v_periodo);
  end if;

  if not v_regimen and not v_ciclo then
    v_legacy:=public.goxion_estado_financiero(p_cliente_id,p_hoy);
    if v_legacy is null
      or v_legacy->>'fuente_financiera'<>'supabase:goxion_estado_financiero'
      or v_legacy->'contrato_financiero'->>'modo'<>'oficial'
      or left(coalesce(v_legacy->>'periodo',''),7)<>to_char(v_periodo,'YYYY-MM')
      or v_legacy->>'total_actual' is null
      or (v_legacy->>'total_actual')::numeric<0 then
      return jsonb_build_object('ok',false,'codigo','GLOBAL_NO_CONCILIADO',
        'cobrable',false,'publicable',false,'requiere_revision',true,
        'periodo',v_periodo);
    end if;
    -- No alterar el cálculo global. Esta salida es un ensayo de contrato.
    return jsonb_build_object('ok',true,'codigo','GLOBAL_VERIFICADO',
      'version','hibrido-compatibilidad-v1','fuente_saldo','global_legacy',
      'periodo',v_periodo,'total_actual',(v_legacy->>'total_actual')::numeric,
      'total_pendiente_centavos',round((v_legacy->>'total_actual')::numeric*100)::bigint,
      'estado_cuenta_origen',v_legacy,
      'cobrable',false,'publicable',false,'requiere_revision',false);
  end if;

  if not v_regimen or not v_ciclo then
    return jsonb_build_object('ok',false,'codigo',
      case when v_ciclo then 'CICLO_B2_SIN_REGIMEN' else 'CICLO_B2_NO_PREPARADO' end,
      'periodo',v_periodo,'fuente_saldo','obligaciones_b2',
      'cobrable',false,'publicable',false,'requiere_revision',true);
  end if;

  -- Para B2 no se consulta el monto global: sería otra deuda competidora.
  v_cotizacion:=public.goxion_b2_cotizar_cuenta_v1(p_cliente_id,p_hoy);
  if v_cotizacion->>'ok'<>'true'
    or jsonb_typeof(v_cotizacion->'cargos')<>'array'
    or v_cotizacion->>'total_pendiente_centavos' is null then
    return jsonb_build_object('ok',false,'codigo','COTIZACION_B2_NO_CONCILIADA',
      'periodo',v_periodo,'fuente_saldo','obligaciones_b2',
      'cobrable',false,'publicable',false,'requiere_revision',true);
  end if;
  v_cargos:=v_cotizacion->'cargos';
  v_total:=(v_cotizacion->>'total_pendiente_centavos')::bigint;

  select count(*)::int,
    count(*) filter (where coalesce((x.value->>'pagado')::boolean,false))::int,
    count(*) filter (where not coalesce((x.value->>'pagado')::boolean,false))::int,
    coalesce(sum((x.value->>'total_centavos')::bigint),0),
    coalesce(sum((x.value->>'mora_centavos')::bigint),0),
    coalesce(sum((x.value->>'descuento_total_centavos')::bigint),0),
    min(coalesce(case when x.value->>'prorroga_estado'='aprobada'
      then nullif(x.value->>'fecha_pactada','')::date
      else null::date end,(x.value->>'vence')::date))
      filter (where not coalesce((x.value->>'pagado')::boolean,false)),
    coalesce(max(greatest(0,p_hoy-coalesce(
      case when x.value->>'prorroga_estado'='aprobada'
        then nullif(x.value->>'fecha_pactada','')::date
        else null::date end,
      (x.value->>'vence')::date)))
      filter (where not coalesce((x.value->>'pagado')::boolean,false)),0)
  into v_n,v_pagadas,v_activas,v_sum,v_mora,v_descuentos,
    v_proximo,v_dias_atraso
  from jsonb_array_elements(v_cargos) x;

  if v_n=0 or v_total<0 or v_sum is distinct from v_total
     or exists(select 1 from jsonb_array_elements(v_cargos) x
       where x.value->>'cargo_id' is null
         or (x.value->>'total_centavos')::bigint<0)
  then
    return jsonb_build_object('ok',false,'codigo','B2_IMPORTES_NO_CONCILIADOS',
      'periodo',v_periodo,'fuente_saldo','obligaciones_b2',
      'cobrable',false,'publicable',false,'requiere_revision',true);
  end if;

  -- Fecha contractual: evita pasar 30/31 a fecha única en febrero.
  select count(distinct cal.dia_corte)::int into v_dias_distintos
  from public.goxion_calendario_accesos cal
  join public.cliente_accesos a on a.id=cal.cliente_acceso_id and a.activo
  join public.cliente_servicios s on s.id=a.cliente_servicio_id
    and s.activo and not goxion_motor.es_contrato_prepago_v1(s.id) and s.cliente_id=p_cliente_id
  where cal.cliente_id=p_cliente_id and cal.estado='verificado';

  v_estado:=case
    when v_activas=0 then 'pagado'
    when v_dias_atraso>0 then 'vencido'
    else 'pendiente' end;

  return jsonb_build_object(
    'ok',true,'codigo','B2_VERIFICADO','version','hibrido-compatibilidad-v1',
    'fuente_saldo','obligaciones_b2','cliente_id',p_cliente_id,
    'periodo',v_periodo,'modo_cobro','b2',
    'modo_calendario_actual',case when v_dias_distintos>1 then 'multifecha'
      when v_dias_distintos=1 then 'fecha_unica'
      else 'calendario_pendiente' end,
    'fechas_distintas',v_dias_distintos,'estado',v_estado,
    'fecha_corte',v_proximo,'dias_atraso',v_dias_atraso,
    'esta_pagado_periodo',v_activas=0,
    'pago_incompleto',v_pagadas>0 and v_activas>0,
    'cargos_liquidados',v_pagadas,'cargos_pendientes',v_activas,
    'total_actual',round(v_total::numeric/100,2),
    'total_pendiente_centavos',v_total,
    'total_exigible_centavos',v_cotizacion->'total_exigible_centavos',
    'periodos_abiertos',v_cotizacion->'periodos_abiertos',
    'mora_b2_centavos',v_mora,
    'descuento_b2_centavos',v_descuentos,
    'obligaciones',v_cargos,
    'cobrable',false,'publicable',false,'requiere_revision',false
  );
end $function$;
revoke all on function public.goxion_hibrido_estado_compatibilidad_v1(uuid, date) from public,anon,authenticated,service_role;
grant execute on function public.goxion_hibrido_estado_compatibilidad_v1(uuid, date) to service_role;

CREATE OR REPLACE FUNCTION public.goxion_hibrido_contrato_unico_v1(p_cliente_id uuid, p_hoy date DEFAULT ((now() AT TIME ZONE 'America/Mexico_City'::text))::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare
 v_fin jsonb;
 v_plan jsonb;
 v_global jsonb;
 v_res jsonb;
 v_saldo numeric;
 v_estado text;
 v_corte date;
 v_revision boolean := false;
 v_b2 boolean := false;
 v_pago_incompleto boolean := false;
 v_subtotal_centavos bigint := 0;
 v_descuento_centavos bigint := 0;
 v_mora_centavos bigint := 0;
 v_items integer := 0;
begin
 if p_cliente_id is null or p_hoy is null then
   raise exception 'CONTRATO_CLIENTE_FECHA_REQUERIDOS';
 end if;
 v_fin:=public.goxion_hibrido_estado_compatibilidad_v1(p_cliente_id,p_hoy);
 v_plan:=public.goxion_hibrido_plan_transicion_v1(p_cliente_id,p_hoy);

 -- No reintroducir un saldo global cuando falte un ciclo B2, se detecte
 -- una deuda de un ciclo anterior o exista una colisión de pagos.
 if v_fin->>'ok' is distinct from 'true'
   or v_plan->>'ok' is distinct from 'true'
   or v_plan->>'codigo' in (
      'CONFLICTO_PAGO_GLOBAL_B2',
      'CONFLICTO_REVISION_GLOBAL_B2',
      'B2_HISTORICO_PENDIENTE_CON_CICLO',
      'B2_CICLO_SIN_REGIMEN',
      'CICLO_B2_NO_PREPARADO',
      'HISTORICO_B2_PENDIENTE'
    ) then
   return jsonb_build_object(
     'ok',false,'codigo','ESTADO_NO_CONCILIADO',
     'detalle_codigo',coalesce(v_fin->>'codigo',v_plan->>'codigo'),
     'periodo',v_fin->>'periodo',
     'requiere_revision',true,
     'fuente_saldo',v_fin->>'fuente_saldo',
     'permitir_pago_global',false,
     'cobrable',false,'publicable',false,
     'version','hibrido-contrato-unico-v1'
   );
 end if;

 if v_fin->>'fuente_saldo'='global_legacy' then
   v_global:=v_fin->'estado_cuenta_origen';
   if jsonb_typeof(v_global)<>'object' then
     return jsonb_build_object('ok',false,'codigo','GLOBAL_SIN_CONTRATO',
       'requiere_revision',true,'cobrable',false,'publicable',false);
   end if;
   return goxion_motor.anexar_prepagos_estado_v1(p_cliente_id,p_hoy,v_global || jsonb_build_object(
     'ok',true,'codigo','GLOBAL_VERIFICADO',
     'fuente_saldo','global_legacy',
     'fuente_financiera','supabase:goxion_hibrido_contrato_unico_v1',
     'contrato_financiero',jsonb_build_object('modo','oficial','motor','hibrido',
       'version','2.0','contabilidad','global_legacy'),
     'cliente_id',p_cliente_id,
     'total_pendiente_centavos',v_fin->'total_pendiente_centavos',
     'modo_cobro','global',
     'modo_calendario_actual',v_plan->>'modo_deducido',
     'permitir_pago_global',false,
     'cobrable',false,'publicable',true,
     'requiere_revision',false,
     'transicion_requiere_revision',coalesce((v_plan->>'requiere_revision')::boolean,true),
     'version','hibrido-contrato-unico-v1'
   ));
 end if;

 if v_fin->>'fuente_saldo'<>'obligaciones_b2' then
   return jsonb_build_object('ok',false,'codigo','FUENTE_DESCONOCIDA',
     'requiere_revision',true,'cobrable',false,'publicable',false);
 end if;

 -- NO se utiliza el estado global para B2: ni por formato, ni para sumar
 -- subtotal/mora/beneficios. B2 es la fuente contable exclusiva del ciclo.
 v_saldo:=(v_fin->>'total_pendiente_centavos')::numeric/100;
 v_estado:=v_fin->>'estado';
 v_corte:=nullif(v_fin->>'fecha_corte','')::date;
 v_pago_incompleto:=coalesce((v_fin->>'pago_incompleto')::boolean,false);
 -- Datos desglosados del MISMO ledger B2 ya cotizado (sin recalcular cobros).
 select count(*)::integer,
   coalesce(sum((x.value->>'base_centavos')::bigint),0)
 into v_items,v_subtotal_centavos
 from jsonb_array_elements(v_fin->'obligaciones') x;
 v_descuento_centavos:=coalesce((v_fin->>'descuento_b2_centavos')::bigint,0);
 v_mora_centavos:=coalesce((v_fin->>'mora_b2_centavos')::bigint,0);
 if v_items<1 or v_subtotal_centavos<0
    or v_descuento_centavos<0 or v_mora_centavos<0
    or v_subtotal_centavos<v_descuento_centavos then
   return jsonb_build_object('ok',false,'codigo','DESGLOSE_B2_NO_CONCILIADO',
     'fuente_saldo','obligaciones_b2','cobrable',false,'publicable',false,
     'requiere_revision',true,'permitir_pago_global',false);
 end if;
 select coalesce(c.pago_en_revision,false) into v_revision
 from public.clientes c where c.id=p_cliente_id;

 v_res:=jsonb_build_object(
   'ok',true,'codigo','B2_VERIFICADO',
   'version','hibrido-contrato-unico-v1',
   'cliente_id',p_cliente_id,
   'periodo',v_fin->>'periodo',
   'fecha_calculo',p_hoy,
   'modo_cobro','b2',
   'modo_calendario_actual',v_fin->>'modo_calendario_actual',
   'fuente_saldo','obligaciones_b2',
   'fuente_financiera','supabase:goxion_hibrido_contrato_unico_v1',
   'contrato_financiero',jsonb_build_object(
      'modo','oficial','motor','hibrido',
      'version','2.0','contabilidad','obligaciones_b2'
   ),
   'estado',case when v_estado='pendiente' then 'por_vencer'
      else v_estado end,
   'estado_label',case when v_estado='pagado' then 'Pagado'
      when v_estado='vencido' then 'Vencido' else 'Por vencer' end,
   'esta_pagado_periodo',(v_fin->>'esta_pagado_periodo')::boolean,
   'pago_incompleto',v_pago_incompleto,
   'pago_en_revision',v_revision,
   'fecha_corte',v_corte,
   'dias_para_corte',case when v_corte is not null
      then greatest(0,v_corte-p_hoy) else 0 end,
   'dias_atraso',(v_fin->>'dias_atraso')::integer,
   'total_actual',v_saldo,
   'total_calculado',v_saldo,
   'total_label',case when v_estado='pagado'
      then 'Saldo liquidado' else 'Saldo pendiente' end,
   'subtotal',round(v_subtotal_centavos::numeric/100,2),
   'descuentos',jsonb_build_object(
     'total',round(v_descuento_centavos::numeric/100,2)),
   'cargos',jsonb_build_object(
     'total',round(v_mora_centavos::numeric/100,2),
     'mora',round(v_mora_centavos::numeric/100,2),
     'reactivacion',0),

   'total_pendiente_centavos',(v_fin->>'total_pendiente_centavos')::bigint,
 'total_exigible_centavos',v_fin->'total_exigible_centavos',
 'periodos_abiertos',v_fin->'periodos_abiertos',
   'descuento_total_centavos',(v_fin->>'descuento_b2_centavos')::bigint,
   'mora_total_centavos',(v_fin->>'mora_b2_centavos')::bigint,
   'cargos_pendientes',(v_fin->>'cargos_pendientes')::integer,
   'cargos_liquidados',(v_fin->>'cargos_liquidados')::integer,
   'obligaciones',v_fin->'obligaciones',
   'permitir_pago_global',false,'cobrable',false,'publicable',true,
   'requiere_revision',false,
   'transicion_requiere_revision',coalesce((v_plan->>'requiere_revision')::boolean,false)
 );
 return goxion_motor.anexar_prepagos_estado_v1(p_cliente_id,p_hoy,v_res);
end $function$;
revoke all on function public.goxion_hibrido_contrato_unico_v1(uuid, date) from public,anon,authenticated,service_role;
grant execute on function public.goxion_hibrido_contrato_unico_v1(uuid, date) to service_role;

CREATE OR REPLACE FUNCTION goxion_motor.aprobar_con_efectos_v1(p_cliente_id uuid, p_periodo date, p_origen_tipo text, p_origen_id uuid, p_operation_id uuid, p_monto_centavos bigint, p_saldo_esperado_centavos bigint, p_fecha_snapshot date, p_puntual boolean, p_nota text, p_actor text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
v_cliente record;
v_ob record;
v_op record;
v_origen jsonb;
v_cotizacion jsonb;
v_obligacion_cotizada jsonb;
v_cantidad_ledger int;
v_suma_ledger bigint;
v_cargo record;
v_periodo_estado date;
v_saldo_real bigint;
v_saldo_pre bigint;
v_ciclo_liquidado boolean;
v_recibos integer;
v_pendientes integer;
v_res jsonb;
v_nota text;
v_es_final boolean;
v_estado_legacy jsonb;
v_legacy_centavos bigint;
v_fecha date;
v_racha int;
v_efecto text;
v_label text;
v_duplicados int;
v_recibo_id uuid;
v_p_pago record;
v_nota_parcial text;
v_saldo_restante bigint;
v_mora_mensual bigint;
v_mora_pago_mensual bigint;
v_mora_restante_mensual bigint;
v_principal_restante_mensual bigint;
v_mora_generada_mensual bigint;
begin
 if p_origen_tipo='prepago' then
  return goxion_motor.aprobar_prepago_cartera_v1(p_cliente_id,p_periodo,p_origen_id,p_operation_id,
    p_monto_centavos,p_saldo_esperado_centavos,p_fecha_snapshot,p_puntual,p_nota,p_actor);
 end if;
 if p_cliente_id is null or p_periodo is null or p_origen_tipo not in ('mensual','acceso')
or p_origen_id is null or p_operation_id is null
or p_monto_centavos is null or p_monto_centavos<=0
or p_saldo_esperado_centavos is null or p_saldo_esperado_centavos<=0
or p_monto_centavos>p_saldo_esperado_centavos
or p_monto_centavos>2147483647
or p_saldo_esperado_centavos>2147483647
or p_fecha_snapshot is null or p_puntual is null
or length(btrim(coalesce(p_actor,'')))<3 or length(p_actor)>120
or length(coalesce(p_nota,''))>300
or p_periodo<>date_trunc('month',p_periodo)::date then
raise exception 'MOTOR_V1_PARAMETROS_INVALIDOS';
end if;
v_nota:=coalesce(p_nota,'');
-- La fecha se comprueba DESPUÉS del replay: una operación ya
-- acreditada debe devolver el mismo resultado incluso al día siguiente.
select id,estado,periodo_pendiente,pagos_puntuales,ciclo_cobro_manual into v_cliente
from public.clientes where id=p_cliente_id for update;
if not found then
raise exception 'MOTOR_V1_CLIENTE_INEXISTENTE';
end if;

-- Ledger propio de operaciones: el replay no ejecuta de nuevo side effects,
-- incluso cuando el período ya avanzó al mes siguiente.
select * into v_op from goxion_motor.operaciones_contables_v1
where operation_id=p_operation_id;
if found then
if v_op.cliente_id is distinct from p_cliente_id
or v_op.periodo is distinct from p_periodo
or v_op.origen_tipo is distinct from p_origen_tipo
or v_op.origen_id is distinct from p_origen_id
or v_op.monto_centavos is distinct from p_monto_centavos
or v_op.saldo_esperado_centavos is distinct from p_saldo_esperado_centavos
or v_op.fecha_snapshot is distinct from p_fecha_snapshot
or v_op.puntual is distinct from p_puntual
or v_op.nota is distinct from v_nota
or v_op.actor is distinct from p_actor then
raise exception 'MOTOR_V1_OPERATION_ID_REUTILIZADA';
end if;
return v_op.respuesta || jsonb_build_object('repetida',true,
'aplicada_nuevamente',false);
end if;

-- Validación temporal y de estado aplica a operaciones NUEVAS,
-- no al replay de una operación ya confirmada.
if v_cliente.estado='suspendido' then
raise exception 'MOTOR_V1_CLIENTE_INHABILITADO';
end if;
if p_fecha_snapshot is distinct from (now() at time zone 'America/Mexico_City')::date
and not (p_fecha_snapshot between p_periodo and (now() at time zone 'America/Mexico_City')::date
and p_actor='admin:pago-externo-v1'
and coalesce(current_setting('goxion.pago_externo_atestacion',true),'')=
p_cliente_id::text||'|'||p_periodo::text||'|'||p_fecha_snapshot::text) then
raise exception 'MOTOR_V1_COTIZACION_FUERA_DE_FECHA';
end if;
-- Una operación antigua no puede adoptarse con la misma clave en
-- una ruta nueva: evitar doble acreditación cruzada entre versiones.
if exists(select 1 from public.goxion_aprobaciones_pago_operaciones
where operation_id=p_operation_id)
or exists(select 1 from public.pagos_parciales
where operation_id=p_operation_id)
or exists(select 1 from public.goxion_b2_abonos_aprobados
where operation_id=p_operation_id) then
raise exception 'MOTOR_V1_OPERATION_ID_YA_USADA_EN_LEGADO';
end if;
if v_cliente.periodo_pendiente is distinct from p_periodo and (p_origen_tipo<>'acceso' or not public.goxion_b2_periodo_abierto_v1(p_cliente_id,p_periodo)) then
raise exception 'MOTOR_V1_PERIODO_DESACTUALIZADO';
end if;
-- Sincronizar hoy todas las obligaciones de este cliente BAJO LOCK.
-- Pago con saldo anterior sigue fallando: se coteja con p_saldo_esperado.
perform goxion_motor.sincronizar_obligaciones_periodo_v1(
p_cliente_id,p_fecha_snapshot,p_periodo);
select * into v_ob from goxion_motor.obligaciones_v1
where cliente_id=p_cliente_id and periodo=p_periodo
and origen_tipo=p_origen_tipo and origen_id=p_origen_id for update;
if not found or v_ob.fecha_snapshot<>p_fecha_snapshot
or v_ob.liquidado or v_ob.saldo_pendiente_centavos<>p_saldo_esperado_centavos then
raise exception 'MOTOR_V1_LEDGER_DESACTUALIZADO';
end if;
v_saldo_pre:=v_ob.saldo_pendiente_centavos;
v_es_final:=p_monto_centavos=v_saldo_pre;
-- Cotización ÚNICA: ya no se elige entre V1 y el contrato de lectura B2.
v_cotizacion:=goxion_motor.cotizar_obligaciones_periodo_v1(
p_cliente_id,p_fecha_snapshot,p_periodo);
if v_cotizacion->>'ok' is distinct from 'true'
or (v_cotizacion->>'periodo')::date is distinct from p_periodo
or jsonb_typeof(v_cotizacion->'obligaciones') is distinct from 'array' then
raise exception 'MOTOR_V1_COTIZACION_UNICA_NO_CONCILIADA';
end if;
-- Para liquidar desde el ledger común, la cotización de HOY debe
-- coincidir con TODAS las obligaciones del período, no solo la elegida.
select count(*)::int,coalesce(sum(o.saldo_pendiente_centavos),0)::bigint
into v_cantidad_ledger,v_suma_ledger
from goxion_motor.obligaciones_v1 o
where o.cliente_id=p_cliente_id and o.periodo=p_periodo
and o.fecha_snapshot=p_fecha_snapshot and o.origen_tipo in ('mensual','acceso');
if v_cantidad_ledger is distinct from
(v_cotizacion->>'cantidad')::int
or v_suma_ledger is distinct from
(v_cotizacion->>'total_pendiente_centavos')::bigint then
raise exception 'MOTOR_V1_CARTERA_O_COTIZACION_DESACTUALIZADA';
end if;
-- Revisión por fila, no solo suma: dos cargos pueden compensar cambios
-- de monto entre sí y dejar el mismo total, pero cambiar quién debe qué.
if exists (
select 1
from jsonb_array_elements(v_cotizacion->'obligaciones') q
left join goxion_motor.obligaciones_v1 o
on o.cliente_id=p_cliente_id and o.periodo=p_periodo
and o.origen_tipo=q.value->>'origen_tipo'
and o.origen_id=nullif(q.value->>'origen_id','')::uuid
where o.origen_id is null
or o.fecha_snapshot is distinct from p_fecha_snapshot
or o.saldo_pendiente_centavos is distinct from
(q.value->>'saldo_pendiente_centavos')::bigint
or o.liquidado is distinct from (q.value->>'liquidado')::boolean
or o.base_centavos is distinct from (q.value->>'base_centavos')::bigint
or o.descuento_centavos is distinct from
(q.value->>'descuento_centavos')::bigint
or o.mora_centavos is distinct from (q.value->>'mora_centavos')::bigint
or o.fecha_vencimiento is distinct from (q.value->>'vencimiento')::date
) then
raise exception 'MOTOR_V1_DESGLOSE_OBLIGACIONES_DESACTUALIZADO';
end if;
select x.value into v_obligacion_cotizada
from jsonb_array_elements(v_cotizacion->'obligaciones') x
where x.value->>'origen_tipo'=p_origen_tipo
and x.value->>'origen_id'=p_origen_id::text;
if v_obligacion_cotizada is null
or (v_obligacion_cotizada->>'saldo_pendiente_centavos')::bigint
is distinct from v_saldo_pre
or (v_obligacion_cotizada->>'liquidado')::boolean is distinct from false then
raise exception 'MOTOR_V1_OBLIGACION_NO_COTIZADA_O_VENCIDA';
end if;

if p_origen_tipo='mensual' then
if p_origen_id<>p_cliente_id
or v_cotizacion->>'modo'<>'mensual'
or (v_cotizacion->>'total_pendiente_centavos')::bigint<>v_saldo_pre then
raise exception 'MOTOR_V1_REGIMEN_MENSUAL_INCORRECTO';
end if;
v_fecha:=(now() at time zone 'America/Mexico_City')::date;
v_saldo_restante:=v_saldo_pre-p_monto_centavos;
if v_obligacion_cotizada->>'mora_componentes_conocidos'='true' then
v_mora_mensual:=(v_obligacion_cotizada->>'mora_centavos')::bigint;
v_mora_generada_mensual:=(v_obligacion_cotizada->>'mora_generada_centavos')::bigint;
v_mora_pago_mensual:=greatest(0,p_monto_centavos-(v_saldo_pre-v_mora_mensual));
v_mora_restante_mensual:=v_mora_mensual-v_mora_pago_mensual;
v_principal_restante_mensual:=greatest(0,v_saldo_pre-v_mora_mensual-p_monto_centavos);
end if;
if v_es_final then
-- La aprobación final, los recibos, lealtad, beneficios, retención
-- y notificaciones viven en ESTA transacción, sin llamar al
-- antiguo escritor global de pagos.
select count(*) into v_duplicados from public.pagos p
where p.cliente_id=p_cliente_id
and public.goxion_periodo_pago_canonico(p.periodo)=p_periodo;
if v_duplicados>1 then
raise exception 'MOTOR_V1_RECIBOS_HISTORICOS_AMBIGUOS';
end if;
select id into v_recibo_id from public.pagos p
where p.cliente_id=p_cliente_id
and public.goxion_periodo_pago_canonico(p.periodo)=p_periodo
for update;
if v_recibo_id is not null and exists(
select 1 from public.pagos where id=v_recibo_id and estado='pagado')
then
raise exception 'MOTOR_V1_RECIBO_YA_ACREDITADO';
end if;
v_racha:=case when p_puntual then
greatest(0,coalesce(v_cliente.pagos_puntuales,0))+1 else 0 end;
v_efecto:=case when p_puntual then 'sumo' else 'reinicio' end;
v_label:=(array['enero','febrero','marzo','abril','mayo',
'junio','julio','agosto','septiembre','octubre','noviembre','diciembre'])
[extract(month from p_periodo)::integer] || ' de ' ||
extract(year from p_periodo)::integer;
if v_recibo_id is not null then
update public.pagos set fecha=v_fecha,
monto=p_monto_centavos::numeric/100,estado='pagado',notas=v_nota,
puntual=p_puntual,lealtad_efecto=v_efecto,racha_resultado=v_racha
where id=v_recibo_id;
else
insert into public.pagos(cliente_id,fecha,periodo,monto,estado,notas,
puntual,lealtad_efecto,racha_resultado)
values(p_cliente_id,v_fecha,v_label,p_monto_centavos::numeric/100,
'pagado',v_nota,p_puntual,v_efecto,v_racha)
returning id into v_recibo_id;
end if;
-- Los triggers comerciales de public.pagos se ejecutaron arriba.
-- Los acuerdos/abonos previos se liquidan juntos y no por fuera.
update public.pagos_parciales set activo=false,estado='liquidado',
updated_at=now()
where cliente_id=p_cliente_id and periodo=p_periodo and activo;
update public.acuerdos_cobro set activo=false,estado='cumplido',
updated_at=now()
where cliente_id=p_cliente_id and periodo=p_periodo and activo;
update public.clientes set estado='pagado',pago_en_revision=false,
pagos_puntuales=v_racha,descuento_fallas=0,
periodo_pendiente=(p_periodo+interval '1 month')::date,
pago_revision_estado='aprobado',pago_revision_mensaje=null,
pago_revision_monto_faltante=0,pago_revision_updated_at=now()
where id=p_cliente_id;
v_origen:=jsonb_build_object('ok',true,'repetida',false,
'periodo_pagado',v_label,'periodo_pendiente',
(p_periodo+interval '1 month')::date,
'pagos_puntuales',v_racha,
'lealtad_efecto',v_efecto,'racha_resultado',v_racha,
'reutilizado',v_duplicados=1,
'acreditada_global',true,'acreditada_b2',false,
'escritura_mensual','nativa_v3');
v_saldo_real:=0;
else
-- Aplicación nativa de un abono mensual. No registrar recibo final
-- ni consumir beneficios hasta que la obligación se liquide.
if v_saldo_restante<=0 or v_saldo_restante>=v_saldo_pre then
raise exception 'MOTOR_V1_PARCIAL_INVALIDO';
end if;
v_nota_parcial:=coalesce(nullif(btrim(v_nota),''),
'Pago parcial registrado');
update public.pagos_parciales
set activo=false,updated_at=now()
where cliente_id=p_cliente_id and periodo=p_periodo and activo;
insert into public.pagos_parciales(cliente_id,periodo,fecha_pago,
monto_pagado,saldo_anterior,saldo_restante,notas,activo,estado,operation_id,
principal_restante_centavos,mora_restante_centavos,mora_generada_centavos)
values(p_cliente_id,p_periodo,case when p_actor='admin:pago-externo-v1'
and coalesce(current_setting('goxion.pago_externo_atestacion',true),'')=p_cliente_id::text||'|'||p_periodo::text||'|'||p_fecha_snapshot::text
then p_fecha_snapshot else v_fecha end,p_monto_centavos::numeric/100,
v_saldo_pre::numeric/100,v_saldo_restante::numeric/100,
v_nota_parcial,true,'pendiente',p_operation_id,v_principal_restante_mensual,v_mora_restante_mensual,v_mora_generada_mensual);
update public.clientes set estado='pendiente',pago_en_revision=false,
pago_revision_estado='incompleto',pago_revision_mensaje=v_nota_parcial,
pago_revision_monto_faltante=v_saldo_restante::numeric/100,
pago_revision_updated_at=now()
where id=p_cliente_id;
v_origen:=jsonb_build_object('ok',true,'repetida',false,
'monto_pagado',p_monto_centavos::numeric/100,
'saldo_restante',v_saldo_restante::numeric/100,
'escritura_mensual','nativa_v3');
-- El saldo oficial posterior se recalcula desde los pagos parciales,
-- no desde el espejo propio.
-- The selected adjustment has now been persisted in the partial components.
-- Do not apply it twice during the post-payment quote.
perform set_config('goxion.mora_admin','',true);
-- Recalcular el saldo tras parcial con la MISMA función nueva.
v_cotizacion:=goxion_motor.cotizar_obligaciones_periodo_v1(
p_cliente_id,p_fecha_snapshot,p_periodo);
if v_cotizacion->>'ok' is distinct from 'true'
or v_cotizacion->>'modo'<>'mensual' then
raise exception 'MOTOR_V1_COTIZACION_TRAS_PARCIAL_NO_VALIDA';
end if;
v_saldo_real:=(v_cotizacion->>'total_pendiente_centavos')::bigint;
if v_saldo_real is distinct from v_saldo_restante then
raise exception 'MOTOR_V1_ABONO_MENSUAL_DESCUADRADO';
end if;
end if;
v_origen:=v_origen||jsonb_build_object('mora_aplicada_centavos',v_mora_pago_mensual,
'principal_aplicado_centavos',case when v_mora_pago_mensual is null then null else p_monto_centavos-v_mora_pago_mensual end,
'mora_restante_centavos',v_mora_restante_mensual,'principal_restante_centavos',v_principal_restante_mensual);
select count(*) into v_recibos from public.pagos p
where p.cliente_id=p_cliente_id and p.estado='pagado'
and public.goxion_periodo_pago_canonico(p.periodo)=p_periodo;
if (v_es_final and v_recibos<>1)
or (not v_es_final and v_recibos<>0) then
raise exception 'MOTOR_V1_RECIBO_MENSUAL_INCONSISTENTE';
end if;
update goxion_motor.obligaciones_v1
set saldo_pendiente_centavos=v_saldo_real,
liquidado=(v_saldo_real=0),actualizado_en=now()
where cliente_id=p_cliente_id and periodo=p_periodo
and origen_tipo='mensual' and origen_id=p_origen_id;
else
if v_cotizacion->>'modo'<>'multifecha' then
raise exception 'MOTOR_V1_REGIMEN_B2_INCORRECTO';
end if;
select b.id,b.periodo,b.principal_pendiente_centavos,
b.mora_pendiente_centavos,b.liquidado,b.ciclo_id into v_cargo
from public.goxion_b2_cargos b
where b.id=p_origen_id and b.cliente_id=p_cliente_id and b.periodo=p_periodo
for update;
-- Aquí sólo validar identidad/estado. La cotización canónica incluye
-- devengos que aún no están materializados en la fila bloqueada.
-- El saldo se coteja DESPUÉS del cálculo nativo, antes de abonar.
if not found or v_cargo.liquidado then
raise exception 'MOTOR_V1_CARGO_B2_DESACTUALIZADO';
end if;
-- Motor único: el abono B2 se ejecuta AQUÍ, no en un segundo escritor.
-- Reutilizamos su lógica previamente probada, sin duplicar el importe.
<<b2_native>>
declare
p_cargo_id uuid:=p_origen_id;
p_nota text:=v_nota;
v_cliente record; v_ciclo record; v_cargo record; v_op record; v_cargo_locator record;
v_hoy date:=case when p_actor='admin:pago-externo-v1'
and coalesce(current_setting('goxion.pago_externo_atestacion',true),'')=
p_cliente_id::text||'|'||p_periodo::text||'|'||p_fecha_snapshot::text
then p_fecha_snapshot else (now() at time zone 'America/Merida')::date end;
v_lealtad_perdida boolean; v_daydelta int; v_cobro_mora int;
v_principal_pago int; v_mora_pago int; v_total int; v_mora_objetivo bigint;
v_estado text; v_streak int; v_label text; v_fin int; v_sum bigint;
v_res jsonb; v_fechas int; v_siguiente jsonb:=null; v_error_siguiente text:=null;
v_convertido jsonb:=null; v_error_conversion text:=null;
v_atrib jsonb; v_item record;
begin
if p_cliente_id is null
or p_cargo_id is null
or p_operation_id is null
or p_monto_centavos is null
or p_monto_centavos<=0
or p_saldo_esperado_centavos is null
or p_saldo_esperado_centavos<=0
or p_monto_centavos>p_saldo_esperado_centavos
or length(coalesce(p_nota,''))>400 then
raise exception 'Datos de abono multifecha incompletos';
end if;
-- Una sola exclusión para todos los accesos del cliente.
select * into v_cliente from public.clientes where id=p_cliente_id for update;
if not found or v_cliente.estado='suspendido' then raise exception 'Cliente suspendido o inexistente';end if;
-- Idempotencia PERMANENTE, incluso si el ciclo avanzó después del primer intento.
select * into v_op from public.goxion_b2_abonos_aprobados where operation_id=p_operation_id;
if found then
if v_op.cliente_id is distinct from p_cliente_id
or v_op.cargo_id is distinct from p_cargo_id
or v_op.monto_centavos is distinct from p_monto_centavos
or v_op.concepto is distinct from coalesce(p_nota,'') then
raise exception 'Operation ID reutilizada con distintos datos';end if;
-- Un reintento NO crea recibo nuevo: consultar el ciclo y recibo YA persistidos.
-- Mantener 'acreditada_global'=false como evento de este nuevo intento;
-- los consumidores pueden consultar 'recibo_global_existente' sin confundirlo.
select ci.id,ci.periodo,ci.estado into v_cargo_locator
from public.goxion_b2_cargos b
join public.goxion_b2_ciclos ci on ci.id=b.ciclo_id
where b.id=p_cargo_id and b.cliente_id=p_cliente_id
and ci.cliente_id=p_cliente_id;
if not found then raise exception 'Cargo original de operación B2 no encontrado'; end if;
return jsonb_build_object('ok',true,'repetida',true,'operation_id',p_operation_id,
'cargo_id',p_cargo_id,'monto_centavos',v_op.monto_centavos,
'acreditada_b2',true,'acreditada_global',false,
'ciclo_liquidado',v_cargo_locator.estado='liquidado',
'recibo_global_existente',exists(
select 1 from public.pagos p
where p.cliente_id=p_cliente_id and p.estado='pagado'
and public.goxion_periodo_pago_canonico(p.periodo)=v_cargo_locator.periodo
));
end if;
if not exists(select 1 from public.goxion_b2_regimen_cliente r
where r.cliente_id=p_cliente_id and r.activo) then
raise exception 'Régimen B2 no habilitado para esta cuenta';
end if;
select b.ciclo_id into v_cargo_locator
from public.goxion_b2_cargos b
where b.id=p_cargo_id and b.cliente_id=p_cliente_id;
if not found then raise exception 'Cobro no pertenece a la cuenta';end if;
select * into v_ciclo from public.goxion_b2_ciclos
where id=v_cargo_locator.ciclo_id and cliente_id=p_cliente_id for update;
if not found or v_ciclo.estado<>'pendiente' then
raise exception 'Ciclo B2 liquidado o inexistente';end if;
if not public.goxion_b2_periodo_abierto_v1(p_cliente_id,v_ciclo.periodo) then
raise exception 'Estado global cambió, requiere conciliación';end if;
-- Una promoción/cupón que cambió desde la creación del ciclo NO
-- puede cobrarse sobre la asignación comercial anterior.
v_atrib=public.goxion_b2_validar_atribuciones(p_cliente_id,v_ciclo.periodo);
if v_atrib->>'ok'<>'true' or v_atrib->>'conciliado'<>'true'
then raise exception 'B2_BENEFICIOS_CAMBIARON_DESDE_CICLO';end if;
-- Bloquear todas las obligaciones, ordenadas, para evitar dobles cruces.
perform 1 from public.goxion_b2_cargos b
where b.ciclo_id=v_ciclo.id order by b.id for update;
-- Si algún acceso ya venció y sigue impago, se pierde la racha
-- global y el descuento de TODOS los accesos aún pendientes.
select v_ciclo.lealtad_perdida or exists(
select 1 from public.goxion_b2_cargos b where b.ciclo_id=v_ciclo.id
and b.fecha_vencimiento<v_hoy and not b.liquidado
and not exists(select 1 from public.goxion_b2_prorrogas pr
where pr.ciclo_id=b.ciclo_id and pr.fecha_original=b.fecha_vencimiento and pr.estado='aprobada'
and pr.fecha_pactada>=v_hoy)) into v_lealtad_perdida;
if v_lealtad_perdida and not v_ciclo.lealtad_perdida then
update public.goxion_b2_ciclos set lealtad_perdida=true
where id=v_ciclo.id;
update public.goxion_b2_cargos set
principal_pendiente_centavos=principal_pendiente_centavos+descuento_vigente_centavos,
descuento_vigente_centavos=0
where ciclo_id=v_ciclo.id and not liquidado;
end if;
-- Cada obligación genera mora POR SEPARADO desde el día posterior
-- a su vencimiento; 5% al día del saldo principal, tope 50% de SU base.
-- Un abono posterior reduce el saldo para la siguiente actualización.
update public.goxion_b2_cargos b set
mora_generada_centavos=b.mora_generada_centavos+
least(greatest(0,round(b.base_centavos*.5)::int-b.mora_generada_centavos),
greatest(0,v_hoy-greatest(b.mora_calculada_hasta,b.fecha_vencimiento))*
round(b.principal_pendiente_centavos*.05)::int),
mora_pendiente_centavos=b.mora_pendiente_centavos+
least(greatest(0,round(b.base_centavos*.5)::int-b.mora_generada_centavos),
greatest(0,v_hoy-greatest(b.mora_calculada_hasta,b.fecha_vencimiento))*
round(b.principal_pendiente_centavos*.05)::int),
mora_calculada_hasta=greatest(b.mora_calculada_hasta,v_hoy)
where b.ciclo_id=v_ciclo.id and not b.liquidado
and not exists(select 1 from public.goxion_b2_prorrogas pr
where pr.ciclo_id=b.ciclo_id and pr.fecha_original=b.fecha_vencimiento and pr.estado='aprobada'
and pr.fecha_pactada>=v_hoy);
select * into v_cargo from public.goxion_b2_cargos
where id=p_cargo_id for update;
if v_cargo.liquidado then raise exception 'Cargo B2 ya liquidado';end if;
v_mora_objetivo:=goxion_motor.mora_admin_objetivo_v1(p_cliente_id,v_ciclo.periodo,v_hoy,'acceso',p_cargo_id,v_cargo.mora_pendiente_centavos);
if v_mora_objetivo is distinct from v_cargo.mora_pendiente_centavos then
if v_mora_objetivo>v_cargo.mora_pendiente_centavos+greatest(0,round(v_cargo.base_centavos*.50)::bigint-v_cargo.mora_generada_centavos) then
raise exception 'FIN_MORA_DECISION_INVALIDA';end if;
update public.goxion_b2_cargos set
mora_generada_centavos=mora_generada_centavos+greatest(0,v_mora_objetivo-mora_pendiente_centavos),
mora_pendiente_centavos=v_mora_objetivo where id=p_cargo_id;
select * into v_cargo from public.goxion_b2_cargos where id=p_cargo_id for update;
end if;
v_total=v_cargo.principal_pendiente_centavos+v_cargo.mora_pendiente_centavos;
if v_total is distinct from p_saldo_esperado_centavos then
raise exception 'SALDO_B2_DESACTUALIZADO: %', v_total;end if;
if p_monto_centavos>v_total then raise exception 'Abono superior al saldo';end if;
v_principal_pago=least(v_cargo.principal_pendiente_centavos,p_monto_centavos);
v_mora_pago=p_monto_centavos-v_principal_pago;
update public.goxion_b2_cargos b set
principal_pendiente_centavos=principal_pendiente_centavos-v_principal_pago,
mora_pendiente_centavos=mora_pendiente_centavos-v_mora_pago,
liquidado=(v_total=p_monto_centavos)
where id=p_cargo_id;
insert into public.goxion_b2_abonos_aprobados(operation_id,cargo_id,cliente_id,
monto_centavos,aplicado_principal_centavos,aplicado_mora_centavos,
fecha_aprobacion,concepto)
values(p_operation_id,p_cargo_id,p_cliente_id,p_monto_centavos,
v_principal_pago,v_mora_pago,(now() at time zone 'America/Merida')::date,coalesce(p_nota,''));
-- El estado de la CUENTA sólo cambia una vez, cuando están liquidadas
-- TODAS las unidades: pagos ya aprobados no pierden su importe.
select count(*) into v_fin from public.goxion_b2_cargos
where ciclo_id=v_ciclo.id and not liquidado;
if v_fin=0 then
v_res:=goxion_motor.cerrar_ciclo_b2_ordenado_v1(p_cliente_id,v_ciclo.id);
v_siguiente:=v_res->'siguiente';v_convertido:=v_res->'convertido';
v_error_siguiente:=v_res->>'error_siguiente';v_error_conversion:=v_res->>'error_conversion';
v_fechas:=coalesce((v_res->>'fechas')::int,0);
end if;
v_origen:=jsonb_build_object('ok',true,'repetida',false,'operation_id',p_operation_id,
'cargo_id',p_cargo_id,'monto_centavos',p_monto_centavos,
'saldo_restante_centavos',v_total-p_monto_centavos,
'mora_aplicada_centavos',v_mora_pago,'principal_aplicado_centavos',v_principal_pago,
'ciclo_liquidado',coalesce((v_res->>'cerrado')::boolean,false),'lealtad_perdida',v_lealtad_perdida,
'proximo_ciclo_preparado',coalesce(v_siguiente->>'ok','false')='true',
'proximo_ciclo_requiere_revision',v_error_siguiente is not null,
'convertido_fecha_unica',coalesce(v_convertido->>'regimen_activo','true')='false',
'conversion_requiere_revision',coalesce(v_fechas,0)=1 and coalesce(v_convertido->>'regimen_activo','true')<>'false',
'error_conversion',v_error_conversion,
'acreditada_b2',true,'acreditada_global',coalesce((v_res->>'cerrado')::boolean,false));
end;

if v_origen->>'ok' is distinct from 'true' then
raise exception 'MOTOR_V1_ABONO_B2_INCOMPLETO';
end if;
-- El escritor B2 puede generar mora o anular lealtad de OTROS cargos
-- del mismo ciclo. Reflejar TODOS en la misma transacción, nunca sólo
-- el cargo seleccionado. Esta copia no decide cuánto debe el cliente.
update goxion_motor.obligaciones_v1 o
set base_centavos=b.base_centavos,
descuento_centavos=b.descuento_comercial_centavos+b.descuento_vigente_centavos,
mora_centavos=b.mora_pendiente_centavos,
saldo_pendiente_centavos=b.principal_pendiente_centavos+b.mora_pendiente_centavos,
liquidado=b.liquidado,actualizado_en=now()
from public.goxion_b2_cargos b
where o.cliente_id=p_cliente_id and o.periodo=p_periodo
and o.origen_tipo='acceso' and o.origen_id=b.id
and b.ciclo_id=v_cargo.ciclo_id and b.cliente_id=p_cliente_id;
select (b.principal_pendiente_centavos+b.mora_pendiente_centavos)::bigint
into v_saldo_real
from public.goxion_b2_cargos b where b.id=p_origen_id;
if v_saldo_real is distinct from v_saldo_pre-p_monto_centavos then
raise exception 'MOTOR_V1_ABONO_B2_DESCUADRADO';
end if;
-- El recibo consolidado sólo aparece cuando se liquida TODO el ciclo.
select estado='liquidado' into v_ciclo_liquidado
from public.goxion_b2_ciclos where id=v_cargo.ciclo_id;
select count(*) into v_recibos from public.pagos p
where p.cliente_id=p_cliente_id and p.estado='pagado'
and public.goxion_periodo_pago_canonico(p.periodo)=p_periodo;
if (v_ciclo_liquidado and v_recibos<>1)
or (not v_ciclo_liquidado and v_recibos<>0) then
raise exception 'MOTOR_V1_RECIBO_B2_INCONSISTENTE';
end if;
-- Comprobar que el detalle B2 de la proyección no quedó parcial.
select count(*) into v_pendientes from public.goxion_b2_cargos b
where b.ciclo_id=v_cargo.ciclo_id and not exists(
select 1 from goxion_motor.obligaciones_v1 o
where o.cliente_id=p_cliente_id and o.periodo=p_periodo
and o.origen_tipo='acceso' and o.origen_id=b.id
and o.saldo_pendiente_centavos=
b.principal_pendiente_centavos+b.mora_pendiente_centavos
and o.liquidado=b.liquidado);
if v_pendientes<>0 then
raise exception 'MOTOR_V1_DETALLE_B2_DESINCRONIZADO';
end if;
end if;

v_res:=jsonb_build_object(
'ok',true,'repetida',false,'operation_id',p_operation_id,
'cliente_id',p_cliente_id,'periodo',p_periodo,
'origen_tipo',p_origen_tipo,'origen_id',p_origen_id,
'monto_centavos',p_monto_centavos,
'saldo_restante_centavos',v_saldo_real,
'recibo_global_existente',coalesce(v_recibos,0)=1,
'ciclo_liquidado',coalesce(v_ciclo_liquidado,false),
'acreditacion_original',v_origen,
'modo','canonica_v1','solo_qa',false,
'contabilidad_real_actualizada',true);
-- Conservar la bitácora histórica de operaciones globales para rollback
-- y consumidores que aún necesitan consultar por operation_id.
if p_origen_tipo='mensual' and v_es_final then
insert into public.goxion_aprobaciones_pago_operaciones(
operation_id,cliente_id,periodo,monto_centavos,puntual,notas,resultado)
values(p_operation_id,p_cliente_id,p_periodo,p_monto_centavos,
p_puntual,v_nota,v_res);
end if;
insert into goxion_motor.operaciones_contables_v1(
operation_id,cliente_id,periodo,origen_tipo,origen_id,
monto_centavos,saldo_esperado_centavos,saldo_resultante_centavos,
fecha_snapshot,puntual,nota,actor,respuesta)
values(p_operation_id,p_cliente_id,p_periodo,p_origen_tipo,p_origen_id,
p_monto_centavos,p_saldo_esperado_centavos,v_saldo_real,
p_fecha_snapshot,p_puntual,v_nota,p_actor,v_res);
return v_res;
end $function$;
revoke all on function goxion_motor.aprobar_con_efectos_v1(uuid, date, text, uuid, uuid, bigint, bigint, date, boolean, text, text) from public,anon,authenticated,service_role;
grant execute on function goxion_motor.aprobar_con_efectos_v1(uuid, date, text, uuid, uuid, bigint, bigint, date, boolean, text, text) to service_role;

CREATE OR REPLACE FUNCTION goxion_motor.aprobar_comprobante_v1(p_cliente_id uuid, p_reporte_id uuid, p_asignaciones jsonb, p_operation_id uuid, p_actor text, p_excepcion_parcial boolean DEFAULT false, p_motivo text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
v_cliente record;v_reporte record;v_ciclo record;v_cargo record;v_line record;
v_items int;v_total bigint:=0;v_cargo_id uuid;v_approval_id uuid;
v_expected int;v_amount int;v_response jsonb;v_results jsonb:='[]'::jsonb;
v_seen uuid[]:=array[]::uuid[];v_return jsonb;v_unificado jsonb;
begin
if p_cliente_id is null or p_reporte_id is null or p_operation_id is null
or length(btrim(coalesce(p_actor,''))) not between 3 and 120
or jsonb_typeof(p_asignaciones) is distinct from 'array'
or (p_excepcion_parcial and length(btrim(coalesce(p_motivo,'')))<10) then
raise exception 'APROBACION_B2_INVALIDA';
end if;
v_items=jsonb_array_length(p_asignaciones);
if v_items not between 1 and 80 then raise exception 'CARGOS_B2_INVALIDOS';end if;
-- Misma orden de locks que la RPC de abonos, evitando interbloqueos.
select id,periodo_pendiente into v_cliente from public.clientes
where id=p_cliente_id for update;
if not found then raise exception 'CLIENTE_NO_EXISTE';end if;
select * into v_reporte from public.goxion_b2_comprobantes
where id=p_reporte_id and cliente_id=p_cliente_id for update;
if not found then raise exception 'COMPROBANTE_NO_EXISTE';end if;
if v_reporte.estado='aprobado' then
if v_reporte.aprobado_operation_id is distinct from p_operation_id
or v_reporte.asignaciones_aprobadas is distinct from p_asignaciones
or v_reporte.aprobado_por is distinct from p_actor
or coalesce((v_reporte.resultado->>'excepcion_parcial')::boolean,false) is distinct from p_excepcion_parcial
or coalesce(v_reporte.resultado->>'motivo','') is distinct from coalesce(p_motivo,'')
then raise exception 'COMPROBANTE_IDEMPOTENCIA_INCOMPATIBLE';end if;
return v_reporte.resultado || jsonb_build_object('repetido',true);
end if;
if v_reporte.estado<>'reportado' then
raise exception 'COMPROBANTE_NO_APROBABLE';
end if;
if not public.goxion_b2_periodo_abierto_v1(p_cliente_id,v_reporte.periodo) then
raise exception 'PERIODO_B2_DESACTUALIZADO';
end if;
select * into v_ciclo from public.goxion_b2_ciclos
where id=v_reporte.ciclo_id and cliente_id=p_cliente_id
and periodo=v_reporte.periodo for update;
if not found or v_ciclo.estado<>'pendiente' then
raise exception 'CICLO_NO_APROBABLE';
end if;
-- Validación previa de identidad y suma. Se procesan en orden de cargo
-- para bloquear en orden estable y no decidir montos desde JavaScript.
for v_line in
select value from jsonb_array_elements(p_asignaciones) value
order by value->>'cargo_id'
loop
if jsonb_typeof(v_line.value) is distinct from 'object'
or (v_line.value->>'cargo_id') is null
or (v_line.value->>'operation_id') is null
or (v_line.value->>'monto_centavos') is null
or (v_line.value->>'saldo_esperado_centavos') is null then
raise exception 'ASIGNACION_B2_INCOMPLETA';
end if;
v_cargo_id=(v_line.value->>'cargo_id')::uuid;
v_approval_id=(v_line.value->>'operation_id')::uuid;
v_amount=(v_line.value->>'monto_centavos')::int;
v_expected=(v_line.value->>'saldo_esperado_centavos')::int;
if v_cargo_id=any(v_seen) or v_amount<=0 or v_expected<=0
or (not p_excepcion_parcial and v_amount<>v_expected)
or (p_excepcion_parcial and v_amount>v_expected) then
raise exception 'ASIGNACION_B2_DUPLICADA_O_IMPORTE_NO_VALIDO';
end if;
v_seen=array_append(v_seen,v_cargo_id);
select id,cliente_id,ciclo_id,liquidado into v_cargo
from public.goxion_b2_cargos where id=v_cargo_id for update;
if not found or v_cargo.cliente_id is distinct from p_cliente_id
or v_cargo.ciclo_id is distinct from v_reporte.ciclo_id or v_cargo.liquidado then
raise exception 'CARGO_B2_NO_PERTENECE_AL_COMPROBANTE';
end if;
v_total=v_total+v_amount;
end loop;
if v_total is distinct from v_reporte.monto_reportado_centavos then
raise exception 'COMPROBANTE_NO_CUADRA_CON_CARGOS';
end if;
-- La asignación Admin no puede cambiar los accesos elegidos en Index.
-- El orden no afecta la identidad de las obligaciones.
if v_reporte.cargos_solicitados is null
or coalesce(array_length(v_reporte.cargos_solicitados,1),0)<>v_items
or (select array_agg(e.id order by e.id)
from unnest(v_reporte.cargos_solicitados) as e(id))
is distinct from
(select array_agg(e.id order by e.id)
from unnest(v_seen) as e(id)) then
raise exception 'COMPROBANTE_CARGOS_NO_COINCIDEN_CON_SOLICITUD';
end if;
-- Aplicación real: cada abono revalida el saldo dentro del mismo lock,
-- incluyendo mora, lealtad y fecha; un fallo revierte TODO el comprobante.
for v_line in
select value from jsonb_array_elements(p_asignaciones) value
order by value->>'cargo_id'
loop
v_cargo_id=(v_line.value->>'cargo_id')::uuid;
v_approval_id=(v_line.value->>'operation_id')::uuid;
v_amount=(v_line.value->>'monto_centavos')::int;
v_expected=(v_line.value->>'saldo_esperado_centavos')::int;
-- Validación del comprobante sin cambios; solo sustituye su escritor.
v_unificado=goxion_motor.aprobar_con_efectos_v1(
p_cliente_id,v_reporte.periodo,'acceso',v_cargo_id,v_approval_id,
v_amount,v_expected,
(now() at time zone 'America/Mexico_City')::date,
true,case when p_excepcion_parcial
then 'Excepción Admin: '||p_motivo
else 'Comprobante B2 aprobado: '||p_reporte_id::text end,
p_actor
);
-- Mantener la forma pública previa, incluida la respuesta B2 original.
v_response=coalesce(v_unificado->'acreditacion_original','{}'::jsonb)
||jsonb_build_object('motor_unico','motor_v1',
'saldo_restante_centavos',v_unificado->'saldo_restante_centavos',
'repetida',v_unificado->'repetida');
if v_response->>'ok' is distinct from 'true' then
raise exception 'ACREDITACION_INDIVIDUAL_NO_CONFIRMADA';
end if;
insert into public.goxion_b2_comprobante_aplicaciones(
reporte_id,cargo_id,operation_id,monto_centavos
) values(p_reporte_id,v_cargo_id,v_approval_id,v_amount);
v_results=v_results||jsonb_build_array(jsonb_build_object(
'cargo_id',v_cargo_id,'monto_centavos',v_amount,'resultado',v_response));
end loop;
v_return=jsonb_build_object('ok',true,'repetido',false,
'comprobante_id',p_reporte_id,'operation_id',p_operation_id,
'monto_aprobado_centavos',v_total,'aplicaciones',v_results,
'estado','aprobado','actor',p_actor,
'excepcion_parcial',p_excepcion_parcial,'motivo',coalesce(p_motivo,''));
update public.goxion_b2_comprobantes set
estado='aprobado',aprobado_operation_id=p_operation_id,
aprobado_por=p_actor,aprobado_en=now(),resultado=v_return,
asignaciones_aprobadas=p_asignaciones
where id=p_reporte_id;
return v_return;
end;
$function$;
revoke all on function goxion_motor.aprobar_comprobante_v1(uuid, uuid, jsonb, uuid, text, boolean, text) from public,anon,authenticated,service_role;
grant execute on function goxion_motor.aprobar_comprobante_v1(uuid, uuid, jsonb, uuid, text, boolean, text) to service_role;

CREATE OR REPLACE FUNCTION public.goxion_motor_admin_mensual_v1(p_cliente_id uuid, p_periodo date, p_operation_id uuid, p_monto_centavos bigint DEFAULT NULL::bigint, p_saldo_restante_centavos bigint DEFAULT NULL::bigint, p_puntual boolean DEFAULT true, p_nota text DEFAULT 'Aprobación Admin'::text, p_actor text DEFAULT 'admin:b2-gateway'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
 v_exist record;
 v_cliente uuid;
 v_actual jsonb;
 v_total bigint;
 v_abono bigint;
 v_restante bigint;
 v_hoy date:=(now() at time zone 'America/Mexico_City')::date;
 v_resultado jsonb;
 v_parcial_json jsonb:=null;
begin
 if p_cliente_id is null or p_operation_id is null or p_periodo is null
   or p_periodo<>date_trunc('month',p_periodo)::date
   or (p_monto_centavos is null)=(p_saldo_restante_centavos is null)
   or (p_monto_centavos is not null and p_monto_centavos<=0)
   or (p_saldo_restante_centavos is not null and p_saldo_restante_centavos<=0)
   or p_puntual is null
   or length(btrim(coalesce(p_nota,'')))>300
   or length(btrim(coalesce(p_actor,'')))<3
   or length(btrim(p_actor))>120 then
    raise exception 'MOTOR_ADMIN_MENSUAL_PARAMETROS_INVALIDOS';
 end if;
 -- Fila individual de cliente SERIALIZA escrituras mensuales y B2.
 perform 1 from public.clientes where id=p_cliente_id for update;
 if not found then raise exception 'MOTOR_ADMIN_CLIENTE_INEXISTENTE';end if;

 select * into v_exist
 from goxion_motor.operaciones_contables_v1
 where operation_id=p_operation_id;
 if found then
   if v_exist.cliente_id is distinct from p_cliente_id
      or v_exist.periodo is distinct from p_periodo
      or v_exist.origen_tipo<>'mensual'
      or v_exist.origen_id is distinct from p_cliente_id
      or v_exist.puntual is distinct from p_puntual
      or v_exist.nota is distinct from p_nota
      or v_exist.actor is distinct from p_actor
      or (p_monto_centavos is not null and
          v_exist.monto_centavos is distinct from p_monto_centavos)
      or (p_saldo_restante_centavos is not null and
          v_exist.saldo_resultante_centavos
            is distinct from p_saldo_restante_centavos) then
     raise exception 'MOTOR_ADMIN_OPERATION_ID_REUTILIZADA_CON_OTRO_IMPORTE';
   end if;
   v_resultado:=goxion_motor.aprobar_con_efectos_v1(
     p_cliente_id,p_periodo,'mensual',p_cliente_id,
     p_operation_id,v_exist.monto_centavos,
     v_exist.saldo_esperado_centavos,v_exist.fecha_snapshot,
     p_puntual,p_nota,p_actor
   );
   if v_exist.saldo_resultante_centavos>0 then
     select jsonb_build_object(
       'id',pp.id,'monto_pagado',pp.monto_pagado,
       'saldo_restante',pp.saldo_restante,'operation_id',pp.operation_id)
     into v_parcial_json
     from public.pagos_parciales pp where pp.operation_id=p_operation_id;
     if v_parcial_json is null then
       raise exception 'MOTOR_ADMIN_PARCIAL_AUDITORIA_INCOMPLETA';
     end if;
   end if;
   return (v_resultado||coalesce(v_resultado->'acreditacion_original','{}'::jsonb))||jsonb_build_object(
      'contrato_admin','motor-unico-v1','repetida',true,
      'pago_parcial',v_parcial_json,'monto_pagado',
       v_exist.monto_centavos::numeric/100,
      'saldo_restante',
       v_exist.saldo_resultante_centavos::numeric/100);
 end if;
 if goxion_motor.reporte_mixto_activo_v1(p_cliente_id) is not null then raise exception 'COMPROBANTE_MIXTO_REQUIERE_ASIGNACION';end if;
 v_actual:=goxion_motor.cotizar_obligaciones_v1(p_cliente_id,v_hoy);
 if v_actual->>'ok' is distinct from 'true'
   or v_actual->>'modo'<>'mensual'
   or (v_actual->>'periodo')::date is distinct from p_periodo
 then raise exception 'MOTOR_ADMIN_MENSUAL_COTIZACION_INVALIDA';end if;
 v_total:=(v_actual->>'total_pendiente_centavos')::bigint;
 if p_monto_centavos is not null then
   if p_monto_centavos<>v_total then
     raise exception 'MOTOR_ADMIN_PAGO_FINAL_MONTO_DESACTUALIZADO';
   end if;
   v_abono:=p_monto_centavos;
   v_restante:=0;
 else
   v_restante:=p_saldo_restante_centavos;
   v_abono:=v_total-v_restante;
   if v_abono<=0 or v_restante>=v_total then
     raise exception 'MOTOR_ADMIN_PARCIAL_DESACTUALIZADO';
   end if;
 end if;
 v_resultado:=goxion_motor.aprobar_con_efectos_v1(
   p_cliente_id,p_periodo,'mensual',p_cliente_id,
   p_operation_id,v_abono,v_total,v_hoy,
   p_puntual,p_nota,p_actor
 );
 if v_resultado->>'ok' is distinct from 'true'
   or (v_resultado->>'saldo_restante_centavos')::bigint
     is distinct from v_restante then
   raise exception 'MOTOR_ADMIN_RESULTADO_MENSUAL_NO_CONCILIADO';
 end if;
 if v_restante>0 then
   select jsonb_build_object(
      'id',pp.id,'monto_pagado',pp.monto_pagado,
      'saldo_restante',pp.saldo_restante,'operation_id',pp.operation_id)
   into v_parcial_json
   from public.pagos_parciales pp where pp.operation_id=p_operation_id;
   if v_parcial_json is null then
     raise exception 'MOTOR_ADMIN_PARCIAL_AUDITORIA_INCOMPLETA';
   end if;
 end if;
 return (v_resultado||coalesce(v_resultado->'acreditacion_original','{}'::jsonb))||jsonb_build_object(
   'contrato_admin','motor-unico-v1',
   'monto_pagado',v_abono::numeric/100,
   'saldo_restante',v_restante::numeric/100,
   'pago_parcial',v_parcial_json);
end $function$;
revoke all on function public.goxion_motor_admin_mensual_v1(uuid, date, uuid, bigint, bigint, boolean, text, text) from public,anon,authenticated,service_role;
grant execute on function public.goxion_motor_admin_mensual_v1(uuid, date, uuid, bigint, bigint, boolean, text, text) to service_role;

CREATE OR REPLACE FUNCTION public.goxion_b2_previsualizar_renovaciones(p_cliente_id uuid, p_periodo date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare v_result jsonb;
begin
 if p_cliente_id is null or p_periodo is null
    or p_periodo<>date_trunc('month',p_periodo)::date then
   return jsonb_build_object('ok',false,'codigo','FIN-PERIODO-409',
     'motivo','Cliente o primer día del periodo inválidos','solo_lectura',true);
 end if;
 with lineas as (
   select a.id as acceso_id,a.cliente_servicio_id,
     cal.estado,cal.revision,cal.precio_centavos,
     cal.cobertura_hasta,cal.dia_corte,
     (cal.estado='verificado' and cal.revision>0
       and cal.precio_centavos>0 and cal.cobertura_hasta is not null
       and cal.dia_corte between 1 and 31) as verificada,
     public.goxion_b2_vencimiento_periodo(cal.cobertura_hasta,cal.dia_corte,p_periodo)
       as siguiente_vencimiento
   from public.cliente_accesos a
   join public.cliente_servicios s on s.id=a.cliente_servicio_id
      and s.cliente_id=p_cliente_id and s.activo and not goxion_motor.es_contrato_prepago_v1(s.id)
   left join public.goxion_calendario_accesos cal
      on cal.cliente_acceso_id=a.id and cal.cliente_id=p_cliente_id
   where a.cliente_id=p_cliente_id and a.activo
 ), resumen as (
   select count(*)::int as perfiles,
     count(*) filter(where verificada)::int as verificados,
     count(*) filter(where verificada and siguiente_vencimiento>=p_periodo
       and siguiente_vencimiento<(p_periodo+interval '1 month')::date)::int
        as exigibles_en_periodo,
     count(distinct siguiente_vencimiento) filter(
       where verificada and siguiente_vencimiento>=p_periodo
        and siguiente_vencimiento<(p_periodo+interval '1 month')::date)::int
        as fechas_distintas,
     count(*) filter(where verificada and siguiente_vencimiento<p_periodo)::int
        as atrasados,
     count(*) filter(where verificada and siguiente_vencimiento>=(p_periodo+interval '1 month')::date)::int
        as cubiertos_periodos_futuros,
     coalesce(jsonb_agg(jsonb_build_object(
       'acceso_id',acceso_id,
       'cliente_servicio_id',cliente_servicio_id,
       'cobertura_hasta',cobertura_hasta,
       'proxima_renovacion',siguiente_vencimiento,
       'verificada',coalesce(verificada,false),
       'exigible_en_periodo',(coalesce(verificada,false) and siguiente_vencimiento>=p_periodo
           and siguiente_vencimiento<(p_periodo+interval '1 month')::date)
     ) order by acceso_id) filter(where acceso_id is not null),'[]'::jsonb) as detalles
   from lineas
 )
 select jsonb_build_object(
   'ok',true,'solo_lectura',true,'periodo',p_periodo,
   'perfiles',perfiles,'perfiles_verificados',verificados,
   'exigibles_en_periodo',exigibles_en_periodo,
   'fechas_distintas',fechas_distintas,
   'atrasados',atrasados,'cubiertos_periodos_futuros',cubiertos_periodos_futuros,
   'todos_exigibles_en_periodo',(perfiles>=2 and perfiles=verificados
     and perfiles=exigibles_en_periodo and fechas_distintas>=2),
   'renovaciones',detalles
 ) into v_result from resumen;
 return v_result;
end
$function$;
revoke all on function public.goxion_b2_previsualizar_renovaciones(uuid, date) from public,anon,authenticated,service_role;
grant execute on function public.goxion_b2_previsualizar_renovaciones(uuid, date) to service_role;

CREATE OR REPLACE FUNCTION public.goxion_admin_pago_externo_v1(p_cliente_id uuid, p_periodo date, p_monto_centavos bigint, p_fecha_pago date, p_evidencia_nota text, p_operation_id uuid, p_confirmado boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare q jsonb; r jsonb; item jsonb; previo record; ops jsonb:='[]';
hoy date:=(now() at time zone 'America/Mexico_City')::date; op uuid;
v_mora bigint:=0; v_aplicado bigint:=0; v_saldo bigint; v_nota text:=btrim(coalesce(p_evidencia_nota,''));
begin
if p_confirmado is distinct from true or p_cliente_id is null or p_operation_id is null or p_periodo is null
or p_periodo<>date_trunc('month',p_periodo)::date or p_monto_centavos is null or p_monto_centavos<=0
or p_monto_centavos>1000000000 or p_fecha_pago is null or p_fecha_pago>hoy
or length(v_nota) not between 8 and 240 then raise exception 'FIN_PAGO_EXTERNO_DATOS_INVALIDOS'; end if;
perform 1 from public.clientes where id=p_cliente_id for update;
if not found then raise exception 'FIN_CLIENTE_NO_HABILITADO'; end if;
select * into previo from public.goxion_admin_pagos_externos_v1 where operation_id=p_operation_id;
if found then
if previo.resultado->>'origen_tipo'='prepago' or previo.resultado ? 'asignaciones' or previo.cliente_id is distinct from p_cliente_id or previo.periodo is distinct from p_periodo or previo.monto_centavos is distinct from p_monto_centavos or previo.fecha_pago is distinct from p_fecha_pago or previo.evidencia_nota is distinct from v_nota then raise exception 'FIN_CLAVE_REUTILIZADA'; end if;
return previo.resultado||jsonb_build_object('repetida',true);
end if;
q:=public.goxion_admin_cotizar_pago_externo_fecha_v1(p_cliente_id,p_fecha_pago);
if (q->>'periodo')::date is distinct from p_periodo or (q->>'total_pendiente_centavos')::bigint is distinct from p_monto_centavos then raise exception 'FIN_SALDO_O_PERIODO_DESACTUALIZADO'; end if;
if q->>'modo' not in ('mensual','multifecha') then raise exception 'FIN_REGIMEN_NO_CONCILIADO';end if;
perform set_config('goxion.pago_externo_atestacion',p_cliente_id::text||'|'||p_periodo::text||'|'||p_fecha_pago::text,true);
for item in select value from jsonb_array_elements(q->'obligaciones')
where (value->>'saldo_pendiente_centavos')::bigint>0 and (value->>'liquidado')::boolean=false
order by (value->>'vencimiento')::date, value->>'origen_id'
loop
v_saldo:=(item->>'saldo_pendiente_centavos')::bigint;
op:=gen_random_uuid();
r:=goxion_motor.aprobar_con_efectos_v1(p_cliente_id,p_periodo,item->>'origen_tipo',(item->>'origen_id')::uuid,op,
v_saldo,v_saldo,p_fecha_pago,p_fecha_pago<=((item->>'vencimiento')::date),
'Comprobante recibido por Admin: '||v_nota,'admin:pago-externo-v1');
if r->>'ok' is distinct from 'true' or (r->>'saldo_restante_centavos')::bigint is distinct from 0 then raise exception 'FIN_PAGO_NO_CONCILIADO';end if;
ops:=ops||jsonb_build_array(jsonb_build_object('operation_id',op,'origen_id',item->>'origen_id','monto_centavos',v_saldo));
v_aplicado:=v_aplicado+v_saldo; v_mora:=v_mora+least(v_saldo,greatest(0,(item->>'mora_centavos')::bigint));
end loop;
perform set_config('goxion.pago_externo_atestacion','',true);
if v_aplicado<>p_monto_centavos or jsonb_array_length(ops)=0 then raise exception 'FIN_PAGO_NO_CONCILIADO'; end if;
r:=jsonb_build_object('ok',true,'operation_id',p_operation_id,'periodo_pagado',p_periodo,'monto_centavos',v_aplicado,'mora_centavos',v_mora,'operaciones',ops,'repetida',false);
insert into public.goxion_admin_pagos_externos_v1(operation_id,cliente_id,periodo,monto_centavos,fecha_pago,evidencia_nota,resultado)
values(p_operation_id,p_cliente_id,p_periodo,p_monto_centavos,p_fecha_pago,v_nota,r);
return r;
end $function$;
revoke all on function public.goxion_admin_pago_externo_v1(uuid, date, bigint, date, text, uuid, boolean) from public,anon,authenticated,service_role;
grant execute on function public.goxion_admin_pago_externo_v1(uuid, date, bigint, date, text, uuid, boolean) to service_role;

CREATE OR REPLACE FUNCTION public.goxion_finanzas_resumen_v1(p_mes date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare hi date; lo date; apertura date:=public.goxion_finanzas_fecha_apertura_v1(); hoy date:=(now() at time zone 'America/Mexico_City')::date; ing bigint;
 mora bigint; eg bigint; inc bigint; costo numeric; previsto numeric; pend bigint:=0; venc bigint:=0; omit int:=0;
 c record; q jsonb; j jsonb; plataformas jsonb; movimientos jsonb;
begin
 if p_mes is null or p_mes<>date_trunc('month',p_mes)::date then raise exception 'FIN_MES_INVALIDO';end if;
 hi:=(p_mes+interval '1 month')::date;
 lo:=greatest(p_mes,apertura);
 with ext as (
  select e.fecha_pago,e.cliente_id,(x->>'operation_id')::uuid operation_id,
  e.resultado,e.operation_id as externo_id
  from public.goxion_admin_pagos_externos_v1 e cross join lateral jsonb_array_elements(e.resultado->'operaciones') x
 ), flujo as (
  select o.cliente_id,coalesce(e.fecha_pago,o.fecha_snapshot) fecha,o.monto_centavos monto
  from goxion_motor.operaciones_contables_v1 o left join ext e on e.operation_id=o.operation_id
  union all
  select b.cliente_id,b.fecha_aprobacion,b.monto_centavos from public.goxion_b2_abonos_aprobados b
  where not exists(select 1 from goxion_motor.operaciones_contables_v1 o where o.operation_id=b.operation_id)
  union all
  select p.cliente_id,p.fecha_pago,round(p.monto_pagado*100)::bigint from public.pagos_parciales p
  where p.monto_pagado>0 and not exists(select 1 from goxion_motor.operaciones_contables_v1 o where o.operation_id=p.operation_id)
  union all
  select p.cliente_id,p.fecha,round(p.monto*100)::bigint from public.pagos p where p.estado='pagado' and p.monto>0
  and not exists(select 1 from goxion_motor.operaciones_contables_v1 o where o.cliente_id=p.cliente_id and o.periodo=public.goxion_periodo_pago_canonico(p.periodo) and o.saldo_resultante_centavos=0 and o.origen_tipo in ('mensual','acceso'))
  and not exists(select 1 from public.goxion_b2_abonos_aprobados b join public.goxion_b2_cargos ca on ca.id=b.cargo_id
        where b.cliente_id=p.cliente_id and ca.periodo=public.goxion_periodo_pago_canonico(p.periodo))
 )
 select coalesce(sum(f.monto),0)::bigint into ing from flujo f
 where f.fecha>=lo and f.fecha<hi and not exists(select 1 from public.goxion_finanzas_exclusiones_v1 e where e.cliente_id=f.cliente_id);
 -- B2 aporta mora imputada exacta. Mensual solo cuando está identificada
 -- por la nueva atestación de Admin; no estimar la mora histórica.
 with moras as (
 select b.cliente_id,coalesce((select e.fecha_pago from public.goxion_admin_pagos_externos_v1 e where exists(select 1 from jsonb_array_elements(e.resultado->'operaciones') a where a->>'operation_id'=b.operation_id::text)),b.fecha_aprobacion) fecha,
   b.aplicado_mora_centavos::bigint monto from public.goxion_b2_abonos_aprobados b
 union all
 select e.cliente_id,e.fecha_pago,(e.resultado->>'mora_centavos')::bigint from public.goxion_admin_pagos_externos_v1 e
 where not exists(select 1 from jsonb_array_elements(e.resultado->'operaciones') a join public.goxion_b2_abonos_aprobados b on b.operation_id=(a->>'operation_id')::uuid)
 )
 select coalesce(sum(m.monto),0)::bigint into mora from moras m where m.fecha>=lo and m.fecha<hi
 and not exists(select 1 from public.goxion_finanzas_exclusiones_v1 e where e.cliente_id=m.cliente_id);
 select coalesce(sum(m.monto_centavos) filter(where tipo='egreso'),0)::bigint,coalesce(sum(m.monto_centavos) filter(where tipo='incobrable'),0)::bigint
 into eg,inc from public.goxion_finanzas_movimientos_v1 m where fecha>=lo and fecha<hi
 and not exists(select 1 from public.goxion_finanzas_exclusiones_v1 e where e.cliente_id=m.cliente_id);
 select coalesce(sum(s.costo*s.cuentas),0) into costo from public.servicios s;
 select coalesce(sum(cs.monto),0) into previsto from public.cliente_servicios cs join public.clientes cl on cl.id=cs.cliente_id
 where cs.activo and not goxion_motor.es_contrato_prepago_v1(cs.id) and cl.estado<>'suspendido' and not exists(select 1 from public.goxion_finanzas_exclusiones_v1 e where e.cliente_id=cl.id);
 select previsto+coalesce(sum(a.total_promocional_snapshot/nullif(a.periodos_totales,0)),0)
 into previsto from public.promocion_adquisiciones a
 join public.clientes cl on cl.id=a.cliente_id
 where a.estado='activa' and a.condiciones_snapshot->>'modelo_cobro'='prepago_v1'
 and cl.estado<>'suspendido'
 and not exists(select 1 from public.goxion_finanzas_exclusiones_v1 e where e.cliente_id=cl.id);

 for c in select id from public.clientes cl where estado<>'suspendido' and not exists(select 1 from public.goxion_finanzas_exclusiones_v1 e where e.cliente_id=cl.id)
 loop
  begin
   q:=goxion_motor.cotizar_obligaciones_v1(c.id,hoy);
   if q->>'ok' is distinct from 'true' then omit:=omit+1;end if;
   for j in select value from jsonb_array_elements(
      case when q->>'ok'='true' then coalesce(q->'obligaciones','[]'::jsonb) else '[]'::jsonb end
      ||goxion_motor.cotizar_prepagos_admin_v1(c.id,hoy)) loop
    if (j->>'liquidado')::boolean=false then
     pend:=pend+greatest(0,(j->>'saldo_pendiente_centavos')::bigint);
     if (j->>'vencimiento')::date<hoy then venc:=venc+greatest(0,(j->>'saldo_pendiente_centavos')::bigint);end if;
    end if;
   end loop;
  exception when others then omit:=omit+1;
  end;
 end loop;
 select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'nombre',s.nombre,'cuentas',s.cuentas,'costo_mensual_mxn',s.costo,'costo_total_mxn',s.costo*s.cuentas,
 'moneda',f.moneda,'importe_original',f.importe_original,'periodicidad_meses',f.periodicidad_meses,'vencimiento',f.vencimiento,'vencimiento_confirmado',f.vencimiento_confirmado,
 'tipo_cambio_mxn',f.tipo_cambio_mxn,'tipo_cambio_fecha',f.tipo_cambio_fecha,'mercado_mensual_mxn',f.mercado_mensual_mxn,'mercado_plan',f.mercado_plan,'mercado_fuente',f.mercado_fuente,'mercado_revisado',f.mercado_revisado) order by s.nombre),'[]') into plataformas
 from public.servicios s left join public.goxion_finanzas_costos_v1 f on f.servicio_id=s.id;
 select coalesce(jsonb_agg(to_jsonb(m) order by m.fecha desc,m.creado_en desc),'[]') into movimientos from (select operation_id,tipo,fecha,servicio_id,cliente_id,monto_centavos,concepto,creado_en from public.goxion_finanzas_movimientos_v1 mov where fecha>=lo and fecha<hi and not exists(select 1 from public.goxion_finanzas_exclusiones_v1 e where e.cliente_id=mov.cliente_id) order by fecha desc,creado_en desc limit 100) m;
 return jsonb_build_object('ok',true,'mes',p_mes,'fecha_snapshot',hoy,
 'fecha_apertura_contable',apertura,'inicio_caja',case when lo<hi then lo end,
 'estado_caja',case when hi<=apertura then 'fuera_del_historial' when hoy<apertura then 'programada' else 'activa' end,'ingresos_registrados_centavos',ing,'egresos_registrados_centavos',eg,
 'flujo_registrado_centavos',ing-eg,'mora_identificada_centavos',mora,'incobrables_registrados_centavos',inc,
 'saldo_actual_centavos',pend,'saldo_vencido_actual_centavos',venc,'clientes_no_cotizados',omit,
 'ingreso_mensual_proyectado_mxn',previsto,'costo_mensual_proyectado_mxn',costo,
 'margen_bruto_proyectado_mxn',previsto-costo,'plataformas',plataformas,'movimientos',movimientos);
end $function$;
revoke all on function public.goxion_finanzas_resumen_v1(date) from public,anon,authenticated,service_role;
grant execute on function public.goxion_finanzas_resumen_v1(date) to service_role;

CREATE OR REPLACE FUNCTION goxion_documentos.corte_ordinario(p_cliente uuid, p_periodo date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare f jsonb; d jsonb; c jsonb; b jsonb; n bigint; s bigint; ds bigint; mo bigint; rc bigint; balance bigint; items jsonb; archived jsonb;
begin
  if public.goxion_b2_periodo_abierto_v1(p_cliente,p_periodo)
   and (select count(*) from public.goxion_b2_ciclos ci where ci.cliente_id=p_cliente
     and public.goxion_b2_periodo_abierto_v1(p_cliente,ci.periodo))>1 then
   f:=public.goxion_b2_cotizar_ciclo(p_cliente,p_periodo);
   if f->>'ok' is distinct from 'true' then return null;end if;
   select coalesce(sum((o->>'base_centavos')::bigint),0),
      coalesce(sum((o->>'descuento_total_centavos')::bigint),0),
      coalesce(sum((o->>'mora_centavos')::bigint),0),
      coalesce(sum((o->>'total_centavos')::bigint),0),
      coalesce(jsonb_agg(jsonb_build_object('concepto',coalesce(cs.nombre,'Servicio')||' · vence '||(o->>'vence'),
        'centavos',(o->>'total_centavos')::bigint,'tipo','saldo_servicio') order by o->>'vence',o->>'cargo_id'),'[]'::jsonb)
   into s,ds,mo,balance,items
   from jsonb_array_elements(f->'cargos') o
   join public.goxion_b2_cargos bc on bc.id=(o->>'cargo_id')::uuid and bc.cliente_id=p_cliente and bc.periodo=p_periodo
   left join public.cliente_servicios cs on cs.id=bc.cliente_servicio_id;
   if balance is distinct from (f->>'total_pendiente_centavos')::bigint then return null;end if;
   return jsonb_build_object('alcance','corte_verificado','fecha',(now() at time zone 'America/Mexico_City')::date,
      'fuente','obligaciones_b2','subtotal',s,'descuentos',ds,'promociones',null,'mora',mo,
      'reactivacion',0,'saldo',balance,'desglose',items);
  end if;
  if exists(select 1 from public.clientes where id=p_cliente and periodo_pendiente=p_periodo) then
    select public.goxion_hibrido_contrato_unico_v1(p_cliente,(now() at time zone 'America/Mexico_City')::date) into f;
  end if;
  if f->>'ok'='true' and f->>'publicable'='true' and f->>'requiere_revision'='false'
     and left(f->>'periodo',10)=p_periodo::text and f->>'cliente_id'=p_cliente::text
     and jsonb_typeof(f->'total_pendiente_centavos')='number'
     and (f->>'total_pendiente_centavos')::numeric>=0 then
    d:=f->'descuentos'; c:=f->'cargos';
    select coalesce(jsonb_agg(jsonb_build_object('concepto',x->>'concepto','centavos',round((x->>'monto')::numeric*100)::bigint,'tipo',x->>'tipo') order by ord),'[]'::jsonb)
      into items from jsonb_array_elements(case when jsonb_typeof(f->'desglose')='array' then f->'desglose' else '[]'::jsonb end) with ordinality a(x,ord)
      where jsonb_typeof(x->'monto')='number' and x->>'concepto' is not null;
    if f->>'fuente_saldo'='obligaciones_b2' then
      select coalesce(jsonb_agg(jsonb_build_object('concepto',coalesce(cs.nombre,'Servicio')||' · vence '||(o->>'vence'),'centavos',(o->>'total_centavos')::bigint,'tipo','saldo_servicio') order by o->>'vence',o->>'cargo_id'),'[]'::jsonb)
      into items from jsonb_array_elements(f->'obligaciones') o
      join public.goxion_b2_cargos bc on bc.id=(o->>'cargo_id')::uuid and bc.cliente_id=p_cliente
      left join public.cliente_servicios cs on cs.id=bc.cliente_servicio_id;
    else
      select coalesce(jsonb_agg(jsonb_build_object('concepto',x->>'nombre','centavos',round((x->>'monto')::numeric*100)::bigint,'tipo','servicio') order by ord),'[]'::jsonb)||items
      into items from jsonb_array_elements(case when jsonb_typeof(f->'servicios')='array' then f->'servicios' else '[]'::jsonb end) with ordinality a(x,ord)
      where jsonb_typeof(x->'monto')='number' and x->>'nombre' is not null;
    end if;
    return jsonb_build_object('alcance','corte_verificado','fecha',f->>'fecha_calculo','fuente',f->>'fuente_saldo',
      'subtotal',round((f->>'subtotal')::numeric*100)::bigint,
      'descuentos',round((d->>'total')::numeric*100)::bigint,'promociones',round((d->>'promociones')::numeric*100)::bigint,
      'mora',round((c->>'mora')::numeric*100)::bigint,'reactivacion',round((c->>'reactivacion')::numeric*100)::bigint,
      'saldo',(f->>'total_pendiente_centavos')::bigint,'desglose',items);
  end if;
  -- Global close captured from its verified contract immediately before the final payment write.
  select e.corte into archived from goxion_documentos.cierres_globales e
   join public.pagos p on p.id=e.pago_id and p.cliente_id=e.cliente_id
   where e.cliente_id=p_cliente and e.periodo=p_periodo and p.estado='pagado'
     and public.goxion_periodo_pago_canonico(p.periodo)=e.periodo
     and p.monto*100=e.monto_centavos and p.fecha=e.fecha_pago
     and not exists(select 1 from public.goxion_b2_ciclos ci where ci.cliente_id=p_cliente and ci.periodo=p_periodo)
     and not exists(select 1 from public.pagos z where z.cliente_id=p_cliente and z.id<>p.id and z.estado='pagado' and public.goxion_periodo_pago_canonico(z.periodo)=p_periodo);
  if archived is not null then return archived; end if;
  -- A closed B2 cycle has permanent per-charge amounts; reconcile against its accredited ledger.
  select count(*),sum(b.base_centavos),sum(b.descuento_vigente_centavos+b.descuento_comercial_centavos),
    sum(b.mora_generada_centavos),sum(b.principal_pendiente_centavos+b.mora_pendiente_centavos)
  into n,s,ds,mo,balance
  from public.goxion_b2_cargos b join public.goxion_b2_ciclos ci on ci.id=b.ciclo_id
  where b.cliente_id=p_cliente and b.periodo=p_periodo and ci.liquidado_en is not null
    and not exists(select 1 from public.goxion_b2_cargos x where x.ciclo_id=ci.id and (not x.liquidado or x.principal_pendiente_centavos<>0 or x.mora_pendiente_centavos<>0));
  if n>0 and balance=0 and s>=ds and ds>=0 and mo>=0 and
    (select coalesce(sum(m.centavos),0) from goxion_documentos.movimientos_ordinarios(p_cliente) m where m.periodo=p_periodo)=s-ds+mo then
    select coalesce(jsonb_agg(jsonb_build_object('concepto','Cargo registrado · '||coalesce(cs.nombre,'Servicio'),'centavos',b.base_centavos,'tipo','subtotal') order by b.fecha_vencimiento,b.id),'[]'::jsonb)
      into items from public.goxion_b2_cargos b left join public.cliente_servicios cs on cs.id=b.cliente_servicio_id
      where b.cliente_id=p_cliente and b.periodo=p_periodo;
    return jsonb_build_object('alcance','cierre_b2_conciliado','fuente','obligaciones_b2','subtotal',s,'descuentos',ds,'promociones',null,'mora',mo,'reactivacion',null,'saldo',0,'desglose',items);
  end if;
  return null;
end $function$;
revoke all on function goxion_documentos.corte_ordinario(uuid, date) from public,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION public.goxion_documentos_catalogo_v1(p_cliente uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_periodo date; v_rows jsonb; v_months jsonb;
begin
 select periodo_pendiente into v_periodo from public.clientes where id=p_cliente;
 if not found then raise exception 'CUENTA_NO_DISPONIBLE'; end if;
 select coalesce(jsonb_agg(to_jsonb(m) order by m.fecha desc,m.ref),'[]'::jsonb) into v_rows from goxion_documentos.movimientos(p_cliente) m;
 select coalesce(jsonb_agg(jsonb_build_object('periodo',periodo,'actual',periodo=v_periodo) order by periodo desc),'[]'::jsonb) into v_months
 from (select distinct m.periodo from goxion_documentos.movimientos(p_cliente) m union
       select v_periodo where goxion_documentos.corte(p_cliente,v_periodo) is not null union select ci.periodo from public.goxion_b2_ciclos ci where ci.cliente_id=p_cliente and public.goxion_b2_periodo_abierto_v1(p_cliente,ci.periodo) and goxion_documentos.corte(p_cliente,ci.periodo) is not null union
       select e.periodo from goxion_documentos.emitidos e where e.cliente_id=p_cliente and e.tipo='statement' and e.pdf is not null union
       select e.periodo from goxion_documentos.cierres_globales e where e.cliente_id=p_cliente and goxion_documentos.corte(p_cliente,e.periodo)->>'alcance'='cierre_global_conciliado') q;
 return jsonb_build_object('recibos',v_rows,'periodos',v_months);
end $function$;
revoke all on function public.goxion_documentos_catalogo_v1(uuid) from public,anon,authenticated,service_role;
grant execute on function public.goxion_documentos_catalogo_v1(uuid) to service_role;

CREATE OR REPLACE FUNCTION public.goxion_documentos_preparar_v1(p_cliente uuid, p_tipo text, p_ref text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_cliente record; v_mov record; v_periodo date; v_payload jsonb; v_corte jsonb; v_movs jsonb; v_fingerprint text; v_doc goxion_documentos.emitidos%rowtype; v_id uuid; v_time timestamptz; v_key bytea; v_seal text; v_old jsonb;
begin
 select id,nombre,folio into v_cliente from public.clientes where id=p_cliente;
 if not found or p_ref is null or length(p_ref)>100 then raise exception 'DOCUMENTO_NO_DISPONIBLE'; end if;
 if p_tipo='receipt' then
   select * into v_mov from goxion_documentos.movimientos(p_cliente) where ref=p_ref;
   if not found then raise exception 'DOCUMENTO_NO_DISPONIBLE'; end if;
   v_periodo:=v_mov.periodo;
   v_payload:=jsonb_build_object('movimiento',to_jsonb(v_mov));
   if v_mov.ref like 'captura:%' then
     select jsonb_set(v_payload,'{movimiento,partidas}',c.partidas) into strict v_payload
     from goxion_documentos.capturas_paquete(p_cliente) c where c.ref=v_mov.ref;
   end if;
 elsif p_tipo='statement' then
   if p_ref !~ '^\d{4}-(0[1-9]|1[0-2])-01$' then raise exception 'PERIODO_INVALIDO'; end if;
   v_periodo:=p_ref::date;
   select coalesce(jsonb_agg(to_jsonb(m) order by m.fecha,m.ref),'[]'::jsonb) into v_movs from goxion_documentos.movimientos(p_cliente) m where m.periodo=v_periodo;
   v_corte:=goxion_documentos.corte(p_cliente,v_periodo);
   if v_corte is null then
     select e.payload->'corte' into v_old from goxion_documentos.emitidos e
       where e.cliente_id=p_cliente and e.tipo='statement' and e.periodo=v_periodo and e.pdf is not null and e.payload->'corte'->>'alcance'='corte_verificado'
       order by e.emitido_en desc limit 1;
   end if;
   if v_corte is null and v_old is null and jsonb_array_length(v_movs)=0 then raise exception 'DOCUMENTO_NO_DISPONIBLE'; end if;
   v_payload:=jsonb_build_object('alcance',coalesce(v_corte->>'alcance','historial_parcial'),'movimientos',v_movs,'corte',v_corte,
     'corte_previo',v_old,'aplicaciones',goxion_documentos.aplicaciones(p_cliente,v_periodo));
 else raise exception 'TIPO_INVALIDO'; end if;
 v_payload:=v_payload||jsonb_build_object('version',1,'tipo',p_tipo,'periodo',v_periodo,'cuenta',v_cliente.nombre,'folio_cuenta',v_cliente.folio);
 v_fingerprint:=encode(extensions.digest(v_payload::text,'sha256'),'hex');
 perform pg_advisory_xact_lock(hashtextextended(p_cliente::text||':'||p_tipo||':'||p_ref,0));
 select * into v_doc from goxion_documentos.emitidos where cliente_id=p_cliente and tipo=p_tipo and referencia=p_ref and huella_fuente=v_fingerprint;
 if not found then
   v_id:=gen_random_uuid();v_time:=transaction_timestamp();
   select secreto into strict v_key from goxion_documentos.claves where version=1;
   v_seal:=encode(extensions.hmac(convert_to(jsonb_build_object('id',v_id,'emitido_epoch',extract(epoch from v_time),'payload',v_payload)::text,'UTF8'),v_key,'sha256'),'hex');
   insert into goxion_documentos.emitidos(id,cliente_id,tipo,periodo,referencia,huella_fuente,payload,emitido_en,clave_version,sello)
    values(v_id,p_cliente,p_tipo,v_periodo,p_ref,v_fingerprint,v_payload,v_time,1,v_seal) returning * into v_doc;
 end if;
 return jsonb_build_object('id',v_doc.id,'emitido_en',v_doc.emitido_en,'sello',v_doc.sello,'payload',v_doc.payload,'pdf_base64',encode(v_doc.pdf,'base64'));
end $function$;
revoke all on function public.goxion_documentos_preparar_v1(uuid, text, text) from public,anon,authenticated,service_role;
grant execute on function public.goxion_documentos_preparar_v1(uuid, text, text) to service_role;

CREATE OR REPLACE FUNCTION goxion_documentos.capturar_cierre_global()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p date; c jsonb;
begin
 if new.estado is distinct from 'pagado' or new.fecha is null or new.monto is null or new.monto<0 or new.monto<>round(new.monto,2) then return new; end if;
 if tg_op='UPDATE' then
   if old.estado='pagado' then return new; end if;
 end if;
 p:=public.goxion_periodo_pago_canonico(new.periodo);
 if p is null or not exists(select 1 from public.clientes where id=new.cliente_id and periodo_pendiente=p)
  or exists(select 1 from public.goxion_b2_ciclos ci where ci.cliente_id=new.cliente_id and ci.periodo=p) then return new; end if;
 c:=goxion_documentos.corte_ordinario(new.cliente_id,p);
 if c->>'alcance' is distinct from 'corte_verificado' or c->>'fuente' is distinct from 'global_legacy'
    or (c->>'saldo')::numeric is distinct from new.monto*100 then return new; end if;
 -- The payment row and this capture commit or roll back together.
 insert into goxion_documentos.cierres_globales(cliente_id,periodo,pago_id,fecha_pago,monto_centavos,corte)
 values(new.cliente_id,p,new.id,new.fecha,(new.monto*100)::bigint,
   c||jsonb_build_object('alcance','cierre_global_conciliado','saldo_previo',c->'saldo','saldo',0,'fecha_pago',new.fecha))
 on conflict(cliente_id,periodo) do nothing;
 return new;
exception when others then
 raise warning 'GOXION: no se pudo capturar el cierre documental; se conserva el motor de pagos';
 return new;
end $function$;
revoke all on function goxion_documentos.capturar_cierre_global() from public,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION public.goxion_alta_servicio_admin_v1(p_operacion_id uuid, p_cliente_id uuid, p_servicio_id uuid, p_precio numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_cliente public.clientes%rowtype;
  v_catalogo public.servicios%rowtype;
  v_contrato public.cliente_servicios%rowtype;
  v_repetida boolean := false;
begin
  if p_operacion_id is null or p_cliente_id is null or p_servicio_id is null
     or p_precio is null or p_precio < 0 then
    raise exception 'ALTA_DATOS_INVALIDOS';
  end if;

  -- Serializa altas para una ficha, incluso desde dos sesiones de Admin.
  select * into v_cliente from public.clientes where id=p_cliente_id for update;
  if not found then raise exception 'ALTA_CLIENTE_NO_EXISTE'; end if;
  if v_cliente.estado='suspendido' then raise exception 'ALTA_CLIENTE_SUSPENDIDO'; end if;
  if (public.goxion_legal_estado_acceso(p_cliente_id)->>'bloquea_operaciones')::boolean is true then
    raise exception 'ALTA_TERMINOS_RECHAZADOS';
  end if;

  select * into v_contrato from public.cliente_servicios where id=p_operacion_id;
  if found then
    if not v_contrato.alta_independiente or v_contrato.cliente_id<>p_cliente_id
       or v_contrato.servicio_id is distinct from p_servicio_id
       or v_contrato.monto is distinct from p_precio or not v_contrato.activo then
      raise exception 'ALTA_CLAVE_REUTILIZADA';
    end if;
    v_repetida := true;
  else
    select * into v_catalogo from public.servicios
      where id=p_servicio_id and activo is true for share;
    if not found then raise exception 'ALTA_SERVICIO_NO_DISPONIBLE'; end if;
    if v_catalogo.precio is distinct from p_precio then raise exception 'ALTA_PRECIO_CAMBIO'; end if;
    -- Respeta el límite vigente del lector de calendarios; no crea un contrato
    -- que el flujo de Admin no pueda configurar (no es un límite por plataforma).
    if (select count(*) from public.cliente_servicios where cliente_id=p_cliente_id and activo)>=31 then
      raise exception 'ALTA_LIMITE_CALENDARIO';
    end if;

    insert into public.cliente_servicios(id,cliente_id,servicio_id,nombre,monto,activo,
       correo_login,perfil_nombre,perfil_pin,alta_independiente)
    values(p_operacion_id,p_cliente_id,p_servicio_id,v_catalogo.nombre,v_catalogo.precio,true,
       '','','',true)
    returning * into v_contrato;
    -- El trigger existente materializa los accesos reales. No se replica
    -- la asignación de cuenta madre, precio por acceso ni el motor financiero.
  end if;

  return jsonb_build_object('ok',true,'repetida',v_repetida,'servicio',
    jsonb_build_object('id',v_contrato.id,'cliente_id',v_contrato.cliente_id,
      'servicio_id',v_contrato.servicio_id,'nombre',v_contrato.nombre,'monto',v_contrato.monto));
end
$function$;
revoke all on function public.goxion_alta_servicio_admin_v1(uuid, uuid, uuid, numeric) from public,anon,authenticated,service_role;
grant execute on function public.goxion_alta_servicio_admin_v1(uuid, uuid, uuid, numeric) to service_role;

CREATE OR REPLACE FUNCTION public.goxion_alta_servicio_fecha_admin_v1(p_operacion_id uuid, p_cliente_id uuid, p_servicio_id uuid, p_precio numeric, p_fecha date, p_dia_corte smallint, p_actor text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
 v_cliente public.clientes%rowtype;
 v_ciclo public.goxion_b2_ciclos%rowtype;
 v_res jsonb; v_acceso uuid; v_n int; v_unidades jsonb;
 v_intencion_fecha date; v_intencion_dia smallint;
 v_cal public.goxion_calendario_accesos%rowtype;
 v_antes jsonb; v_despues jsonb; v_a jsonb; v_f jsonb;
 v_vence date; v_base int; v_comercial int:=0; v_lealtad int:=0;
 v_monto_previo bigint; v_delta bigint; v_lealtad_delta bigint; v_lealtad_vigente int;
 v_hoy date:=(now() at time zone 'America/Merida')::date;
 v_siguiente date; v_futuro boolean; v_cargo uuid;
begin
 if p_fecha is null or p_dia_corte is null or p_dia_corte not between 1 and 31
    or length(btrim(coalesce(p_actor,''))) not between 3 and 120 then
   raise exception 'ALTA_DATOS_INVALIDOS';end if;
 -- Mismo bloqueo y orden que aprobar_abono y preparar_ciclo.
 select * into v_cliente from public.clientes where id=p_cliente_id for update;
 if not found then raise exception 'ALTA_CLIENTE_NO_EXISTE';end if;
 -- Replay permanente de una contratación finalizada: no volver a insertar
 -- ni reescribir su fecha tras una renovación, un pago o un cambio de periodo.
 if exists(select 1 from public.cliente_servicios where id=p_operacion_id) then
   v_res:=public.goxion_alta_servicio_admin_v1(p_operacion_id,p_cliente_id,p_servicio_id,p_precio);
   select alta_fecha_solicitada,alta_dia_solicitado into v_intencion_fecha,v_intencion_dia
     from public.cliente_servicios where id=p_operacion_id;
   if v_intencion_fecha is not null then
     if v_intencion_fecha is distinct from p_fecha or v_intencion_dia is distinct from p_dia_corte then
       raise exception 'ALTA_CLAVE_REUTILIZADA';end if;
     return v_res||jsonb_build_object('fecha_confirmada',true);
   end if;
 end if;

 select * into v_ciclo from public.goxion_b2_ciclos c
 where c.cliente_id=p_cliente_id and c.periodo=v_cliente.periodo_pendiente
   and c.estado='pendiente' for update;
 if not found or not exists(select 1 from public.goxion_b2_regimen_cliente
       where cliente_id=p_cliente_id and activo and periodo_inicio<=v_ciclo.periodo) then
   -- No se altera el alta inicial ni el régimen fecha única.
   return public.goxion_alta_servicio_admin_v1(p_operacion_id,p_cliente_id,p_servicio_id,p_precio);
 end if;

 if exists(select 1 from public.pagos p where p.cliente_id=p_cliente_id and p.estado in ('pagado','revision')
         and public.goxion_periodo_pago_canonico(p.periodo)=v_ciclo.periodo)
    or exists(select 1 from public.pagos_parciales p where p.cliente_id=p_cliente_id and p.periodo=v_ciclo.periodo and p.activo)
    or exists(select 1 from public.goxion_b2_cargos b where b.cliente_id=p_cliente_id and b.periodo<>v_ciclo.periodo and not b.liquidado)
 then raise exception 'ALTA_B2_CONFLICTO_FINANCIERO';end if;
 -- Una revisión B2 se refiere a IDs concretos; no se altera ese comprobante.
 -- Una revisión global no es equivalente y mantiene el bloqueo original.
 if v_cliente.pago_en_revision and not exists(select 1 from public.goxion_b2_comprobantes
       where ciclo_id=v_ciclo.id and cliente_id=p_cliente_id and estado='reportado') then
    raise exception 'ALTA_B2_CONFLICTO_FINANCIERO';end if;

 v_siguiente:=(v_ciclo.periodo+interval '1 month')::date;
 if p_fecha<v_hoy or p_fecha<v_ciclo.periodo or p_fecha>=(v_siguiente+interval '1 month')::date then
   raise exception 'ALTA_B2_FECHA_INVALIDA';end if;
 v_futuro:=p_fecha>=v_siguiente;
 v_vence:=public.goxion_b2_vencimiento_periodo(p_fecha,p_dia_corte,
    case when v_futuro then v_siguiente else v_ciclo.periodo end);
 if v_vence is distinct from p_fecha then raise exception 'ALTA_B2_FECHA_INVALIDA';end if;

 -- No dejar sin atención un acceso anterior ausente del ciclo. Una
 -- incorporación futura ya registrada por este escritor es la excepción.
 if exists(
   select 1 from public.cliente_accesos a
   join public.cliente_servicios s on s.id=a.cliente_servicio_id and s.activo
   left join public.goxion_calendario_accesos cal on cal.cliente_acceso_id=a.id
   where a.cliente_id=p_cliente_id and a.activo
     and not exists(select 1 from public.goxion_b2_cargos b
        where b.ciclo_id=v_ciclo.id and b.cliente_acceso_id=a.id)
     and not (s.alta_independiente and s.alta_fecha_solicitada is not null
       and coalesce(cal.estado='verificado' and cal.cobertura_hasta>=v_siguiente
         and cal.cobertura_hasta<(v_siguiente+interval '1 month')::date,false))
 ) then raise exception 'ALTA_B2_ANTERIOR_REQUIERE_REVISION';end if;

 -- Fijar la situación anterior con el cotizador de beneficios existente.
 -- Una diferencia ajena a esta alta requiere revisión, sin alta parcial.
 v_antes:=public.goxion_b2_validar_atribuciones(p_cliente_id,v_ciclo.periodo);
 if v_antes->>'ok' is distinct from 'true' or v_antes->>'conciliado' is distinct from 'true' then
   raise exception 'ALTA_B2_BENEFICIOS_REQUIEREN_REVISION';end if;

 v_res:=public.goxion_alta_servicio_admin_v1(p_operacion_id,p_cliente_id,p_servicio_id,p_precio);
 if v_res->>'repetida'='true' then
   -- No inferir descuentos históricos de una alta preexistente sin snapshot.
   raise exception 'ALTA_B2_ANTERIOR_REQUIERE_REVISION';end if;
 update public.cliente_servicios set alta_fecha_solicitada=p_fecha,alta_dia_solicitado=p_dia_corte
   where id=p_operacion_id;
 -- Este flujo es una contratación individual del catálogo actual. No inventa
 -- un reparto de precios entre componentes de un combo no conciliado.
 select count(*) into v_n from public.cliente_accesos where cliente_servicio_id=p_operacion_id and activo;
 if v_n<>1 or p_precio<=0 or round(p_precio*100)<>p_precio*100 then raise exception 'ALTA_B2_ACCESOS_REQUIEREN_REVISION';end if;
 select id into v_acceso from public.cliente_accesos where cliente_servicio_id=p_operacion_id and activo;
 v_base:=round(p_precio*100)::int;
 select * into v_cal from public.goxion_calendario_accesos where cliente_acceso_id=v_acceso;
 if found and v_cal.estado='verificado' then
   if v_cal.cobertura_hasta is distinct from p_fecha or v_cal.dia_corte is distinct from p_dia_corte
      or v_cal.precio_centavos is distinct from v_base then raise exception 'ALTA_CLAVE_REUTILIZADA';end if;
 else
   v_unidades:=jsonb_build_array(jsonb_build_object('acceso_id',v_acceso,
      'cobertura_hasta',p_fecha,'dia_corte',p_dia_corte,'precio_centavos',v_base,'confirmado',true));
   perform public.goxion_guardar_calendario_contrato_borrador(p_operacion_id,v_unidades,p_actor);
   select * into strict v_cal from public.goxion_calendario_accesos where cliente_acceso_id=v_acceso;
 end if;
 v_despues:=public.goxion_b2_fuentes_comerciales(p_cliente_id,v_ciclo.periodo);
 if v_despues->>'ok' is distinct from 'true'
   or (v_despues->>'subtotal_centavos')::bigint is distinct from (v_antes->>'subtotal_centavos')::bigint+v_base
   or (v_despues->>'base_bloqueada_lealtad_centavos')::bigint is distinct from (v_antes->>'base_bloqueada_lealtad_centavos')::bigint
 then raise exception 'ALTA_B2_BENEFICIOS_REQUIEREN_REVISION';end if;

 -- Nunca retirar una asignación que ya existe, aun si el acceso está pagado.
 if exists(
   select 1 from jsonb_array_elements(v_antes->'fuentes') a
   where not exists(select 1 from jsonb_array_elements(v_despues->'fuentes') f
      where f->>'fuente'=a->>'fuente' and f->>'referencia_id'=a->>'referencia_id'
        and (f->>'monto_centavos')::bigint >=(a->>'monto_centavos')::bigint)
 ) then raise exception 'ALTA_B2_BENEFICIOS_REQUIEREN_REVISION';end if;

 -- El motor calcula el incremento de cada beneficio. Atribuir sólo esa
 -- diferencia al nuevo acceso (por ejemplo, el incremento de un cupón 10%).
 -- Los beneficios congelados y las imputaciones anteriores quedan intactos.
 for v_f in select value from jsonb_array_elements(v_despues->'fuentes') loop
   select coalesce(sum(a.monto_centavos),0) into v_monto_previo
   from public.goxion_b2_atribuciones_comerciales a
   where a.cliente_id=p_cliente_id and a.periodo=v_ciclo.periodo
     and a.fuente=v_f->>'fuente' and a.referencia_id=(v_f->>'referencia_id')::uuid;
   v_delta:=(v_f->>'monto_centavos')::bigint-v_monto_previo;
   if v_delta=0 then continue;end if;
   if v_delta<0 or v_futuro or v_f->>'fuente' not in ('especial','programado')
     or (jsonb_array_length(coalesce(v_f->'servicios_destino','[]'::jsonb))>0
       and not (v_f->'servicios_destino' ? p_operacion_id::text))
     or (v_f->>'origen'='bienvenida' and not exists(select 1 from public.servicios where id=p_servicio_id and coalesce(bienvenida_elegible,true)))
     or v_comercial+v_delta>=v_base
     or exists(select 1 from public.beneficio_aplicaciones ba where ba.beneficio_id=(v_f->>'referencia_id')::uuid
       and ba.cliente_id=p_cliente_id and ba.periodo=v_ciclo.periodo and ba.estado='consumido')
   then raise exception 'ALTA_B2_BENEFICIOS_REQUIEREN_REVISION';end if;
   insert into public.goxion_b2_atribuciones_comerciales(cliente_id,periodo,fuente,referencia_id,cliente_acceso_id,
      monto_centavos,bloqueo_lealtad_centavos,justificacion,validado_por)
   values(p_cliente_id,v_ciclo.periodo,v_f->>'fuente',(v_f->>'referencia_id')::uuid,v_acceso,
      v_delta,0,'Incremento conciliado por nueva contratación independiente',p_actor);
   v_comercial:=v_comercial+v_delta::int;
 end loop;
 v_a:=public.goxion_b2_validar_atribuciones(p_cliente_id,v_ciclo.periodo);
 if v_a->>'ok' is distinct from 'true' or v_a->>'conciliado' is distinct from 'true' then
   raise exception 'ALTA_B2_BENEFICIOS_REQUIEREN_REVISION';end if;

 if v_futuro then
   -- La fecha de renovación del siguiente mes se conserva para el escritor
   -- canónico que se ejecuta al liquidar este ciclo. No adelantar el cobro.
   return v_res||jsonb_build_object('fecha_confirmada',true,'codigo','ALTA_B2_PROXIMO_CICLO');
 end if;
 -- Incremento de lealtad exacto del motor (redondea a pesos), con el
 -- porcentaje congelado del ciclo; no repartir el residuo a cargos viejos.
 v_lealtad_delta:=(v_despues->>'lealtad_oficial_centavos')::bigint-(v_antes->>'lealtad_oficial_centavos')::bigint;
 v_lealtad:=round(v_base*v_ciclo.porcentaje_lealtad::numeric/100)::int;
 if v_ciclo.porcentaje_lealtad=0 then v_lealtad:=0;
 elsif not v_ciclo.lealtad_perdida and abs(v_lealtad_delta-v_lealtad)<100
        and v_lealtad_delta>=0 then v_lealtad:=v_lealtad_delta::int;
 end if;
 v_lealtad_vigente:=case when v_ciclo.lealtad_perdida then 0 else v_lealtad end;
 if v_lealtad_vigente+v_comercial>=v_base then raise exception 'ALTA_B2_BENEFICIOS_REQUIEREN_REVISION';end if;
 -- Inserción exclusivamente del acceso nuevo. Nada se actualiza en los
 -- otros cargos, comprobantes, pagos, prórrogas, mora o racha.
 insert into public.goxion_b2_cargos(ciclo_id,cliente_id,cliente_servicio_id,cliente_acceso_id,
    periodo,fecha_vencimiento,calendario_revision,base_centavos,descuento_comercial_centavos,
    descuento_original_centavos,descuento_vigente_centavos,principal_pendiente_centavos,mora_calculada_hasta)
 values(v_ciclo.id,p_cliente_id,p_operacion_id,v_acceso,v_ciclo.periodo,v_vence,v_cal.revision,v_base,v_comercial,
    v_lealtad,v_lealtad_vigente,v_base-v_comercial-v_lealtad_vigente,v_vence)
 returning id into v_cargo;
 return v_res||jsonb_build_object('fecha_confirmada',true,'codigo','ALTA_B2_CARGO_PREPARADO',
    'cargo_id',v_cargo,'ciclo_id',v_ciclo.id);
end $function$;
revoke all on function public.goxion_alta_servicio_fecha_admin_v1(uuid, uuid, uuid, numeric, date, smallint, text) from public,anon,authenticated,service_role;
grant execute on function public.goxion_alta_servicio_fecha_admin_v1(uuid, uuid, uuid, numeric, date, smallint, text) to service_role;

CREATE OR REPLACE FUNCTION public.goxion_b2_renovaciones_independientes_preflight_v1(p_cliente_id uuid, p_hoy date DEFAULT ((now() AT TIME ZONE 'America/Mexico_City'::text))::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_cliente record;
 v_cargos jsonb;
 v_cotizacion jsonb;
 v_periodo date;
 v_siguiente date;
 v_ciclo uuid;
 v_cotizacion_total bigint;
 v_cotizacion_vencida bigint;
begin
 if p_cliente_id is null or p_hoy is null then
  raise exception 'RENOVACION_B2_DATOS_INVALIDOS';
 end if;
 select id,periodo_pendiente,estado into v_cliente from public.clientes where id=p_cliente_id;
 if not found or v_cliente.estado='suspendido' or v_cliente.periodo_pendiente is null then
  return jsonb_build_object('ok',false,'codigo','CUENTA_NO_ELEGIBLE','solo_lectura',true,'cobrable',false);
 end if;
 v_periodo:=v_cliente.periodo_pendiente;
 v_siguiente:=(v_periodo+interval '1 month')::date;
 select c.id into v_ciclo from public.goxion_b2_ciclos c
 join public.goxion_b2_regimen_cliente r on r.cliente_id=c.cliente_id and r.activo
 where c.cliente_id=p_cliente_id and c.periodo=v_periodo and c.estado='pendiente';
 if not found then
  return jsonb_build_object('ok',false,'codigo','SIN_CICLO_B2_PENDIENTE','solo_lectura',true,'cobrable',false);
 end if;
 -- No convertir cargos históricos pendientes huérfanos en renovaciones válidas.
 if exists(select 1 from public.goxion_b2_cargos b where b.cliente_id=p_cliente_id
     and b.periodo<v_periodo and not b.liquidado) then
  return jsonb_build_object('ok',false,'codigo','B2_HISTORICO_PENDIENTE','solo_lectura',true,'cobrable',false);
 end if;
 -- Read existing authoritative ledger-derived quote; never reproduce mora math.
 v_cotizacion:=goxion_motor.cotizar_obligaciones_v1(p_cliente_id,p_hoy);
 if v_cotizacion->>'ok' is distinct from 'true' then
  return jsonb_build_object('ok',false,'codigo','B2_COTIZACION_NO_CONCILIADA','solo_lectura',true,'cobrable',false);
 end if;
 v_cotizacion_total:=(v_cotizacion->>'total_pendiente_centavos')::bigint;
 select coalesce(sum((x->>'saldo_pendiente_centavos')::bigint),0) into v_cotizacion_vencida
 from jsonb_array_elements(v_cotizacion->'obligaciones') x
 where not (x->>'liquidado')::boolean and coalesce(
  case when x->>'prorroga_estado'='aprobada' then (x->>'fecha_pactada')::date end,
  (x->>'vencimiento')::date)<=p_hoy;
 -- An eligible renewal depends on the paid obligation of THAT access,
 -- not the global account. The recurring date respects the contractual anchor.
 -- Future obligations already created, inactive/cancelled contracts, ambiguous
 -- calendars or outstanding balances on the predecessor never qualify.
 with candidatos as (
  select b.id cargo_anterior_id,b.cliente_acceso_id,b.cliente_servicio_id,
   b.fecha_vencimiento vencimiento_anterior,cal.revision calendario_revision,
   cal.precio_centavos precio_base_centavos,
   public.goxion_b2_proxima_renovacion(b.fecha_vencimiento,cal.dia_corte) vence
  from public.goxion_b2_cargos b
  join public.cliente_accesos a on a.id=b.cliente_acceso_id and a.activo
   and a.cliente_id=p_cliente_id and a.cliente_servicio_id=b.cliente_servicio_id
  join public.cliente_servicios s on s.id=b.cliente_servicio_id and s.activo and s.cliente_id=p_cliente_id
  join public.goxion_calendario_accesos cal on cal.cliente_acceso_id=a.id
   and cal.cliente_servicio_id=s.id and cal.cliente_id=p_cliente_id
   and cal.estado='verificado' and cal.revision>0 and cal.precio_centavos>0
   and cal.dia_corte between 1 and 31
  where b.cliente_id=p_cliente_id and b.ciclo_id=v_ciclo and b.periodo=v_periodo
   and b.liquidado and b.principal_pendiente_centavos=0 and b.mora_pendiente_centavos=0
   and cal.cobertura_hasta=b.fecha_vencimiento
   -- Metadata-only reconfirmations increment revision; the active-cycle
   -- freeze trigger protects the financial fields. Reconcile all of them.
   and cal.revision>=b.calendario_revision and cal.precio_centavos=b.base_centavos
   and extract(day from b.fecha_vencimiento)::int=least(cal.dia_corte,
     extract(day from (date_trunc('month',b.fecha_vencimiento)+interval '1 month - 1 day'))::int)
   and not exists(select 1 from public.goxion_b2_cargos n
    where n.cliente_id=p_cliente_id and n.cliente_acceso_id=b.cliente_acceso_id and n.periodo=v_siguiente)
 )
 select coalesce(jsonb_agg(to_jsonb(c) order by c.vence,c.cliente_acceso_id),'[]'::jsonb)
 into v_cargos from candidatos c where c.vence>=v_siguiente
 and c.vence<(v_siguiente+interval '1 month')::date and c.vence<=p_hoy
 and v_cotizacion_total>0;
 return jsonb_build_object('ok',true,'codigo','RENOVACIONES_B2_PREFLIGHT',
  'solo_lectura',true,'cobrable',false,'periodo_pendiente',v_periodo,
  'periodo_siguiente',v_siguiente,'fecha_calculo',p_hoy,
  'saldo_periodo_centavos',v_cotizacion_total,'saldo_exigible_periodo_centavos',v_cotizacion_vencida,
  'renovaciones_pendientes_preparacion',v_cargos);
end $function$;
revoke all on function public.goxion_b2_renovaciones_independientes_preflight_v1(uuid, date) from public,anon,authenticated,service_role;
grant execute on function public.goxion_b2_renovaciones_independientes_preflight_v1(uuid, date) to service_role;

CREATE OR REPLACE FUNCTION public.goxion_b2_preparar_renovacion_anticipada_v1(p_cliente uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
 on s.id=a.cliente_servicio_id and s.activo and not goxion_motor.es_contrato_prepago_v1(s.id) and s.cliente_id=p_cliente
 where a.cliente_id=p_cliente and a.activo;
 if v_count<2 or exists(select 1 from public.cliente_servicios s where s.cliente_id=p_cliente and s.activo and not goxion_motor.es_contrato_prepago_v1(s.id)
 and round(s.monto*100)::bigint is distinct from
 (select coalesce(sum(cal.precio_centavos),0) from public.goxion_calendario_accesos cal
 join public.cliente_accesos a on a.id=cal.cliente_acceso_id and a.activo
 where cal.cliente_servicio_id=s.id and cal.estado='verificado')) then
  return jsonb_build_object('ok',false,'codigo','RENOVACION_PRECIO_NO_CONCILIADO');end if;
 if (select count(*) from public.cliente_accesos a join public.cliente_servicios s
 on s.id=a.cliente_servicio_id and s.activo and not goxion_motor.es_contrato_prepago_v1(s.id) and s.cliente_id=p_cliente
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
 join public.cliente_servicios s on s.id=b.cliente_servicio_id and s.activo and not goxion_motor.es_contrato_prepago_v1(s.id)
 join public.goxion_calendario_accesos cal on cal.cliente_acceso_id=a.id
 where b.ciclo_id=v_old.id;
 get diagnostics v_created=row_count;
 if v_created<>v_count then raise exception 'RENOVACION_CANTIDAD_NO_CONCILIADA';end if;
 return jsonb_build_object('ok',true,'creado',true,'ciclo_id',v_id,'periodo',v_p);
end $function$;
revoke all on function public.goxion_b2_preparar_renovacion_anticipada_v1(uuid) from public,anon,authenticated,service_role;
grant execute on function public.goxion_b2_preparar_renovacion_anticipada_v1(uuid) to service_role;

CREATE OR REPLACE FUNCTION goxion_motor.cotizar_obligaciones_periodo_v1(p_cliente_id uuid, p_hoy date, p_periodo date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare
v_cliente record;
v_b2 boolean;
v_ciclo record;
v_mensual jsonb;
v_items jsonb:='[]'::jsonb;
v_base bigint;
v_descuento bigint;
v_mora bigint;
v_mora_generada bigint;
v_componentes_conocidos boolean;
v_mora_natural bigint;v_mora_objetivo bigint;v_mora_maxima bigint;
v_saldo bigint;
v_total bigint;
v_n integer;
v_vence date;
v_hasta date;
v_lealtad_perdida boolean;
v_historico boolean;
v_pagado boolean;
v_desc_global bigint;
v_mora_global bigint;
begin
if p_cliente_id is null or p_hoy is null then
raise exception 'COTIZADOR_UNICO_CLIENTE_FECHA_REQUERIDOS';
end if;
select c.id,c.periodo_pendiente,c.dia_pago,c.estado
into v_cliente from public.clientes c where c.id=p_cliente_id;
if not found or v_cliente.periodo_pendiente is null
or v_cliente.periodo_pendiente<>date_trunc('month',v_cliente.periodo_pendiente)::date then
return jsonb_build_object('ok',false,'codigo','PERIODO_NO_CONCILIADO',
'requiere_revision',true,'cobrable',false);
end if;
-- Historia B2 pendiente impide convertir a mensual y perder deuda.
select exists(select 1 from public.goxion_b2_cargos b
where b.cliente_id=p_cliente_id
and b.periodo<>v_cliente.periodo_pendiente
and not public.goxion_b2_periodo_abierto_v1(p_cliente_id,b.periodo)
and not b.liquidado
and (b.principal_pendiente_centavos>0 or b.mora_pendiente_centavos>0))
into v_historico;
if v_historico then
return jsonb_build_object('ok',false,'codigo','B2_HISTORICO_PENDIENTE',
'requiere_revision',true,'cobrable',false);
end if;
select coalesce(r.activo,false) into v_b2
from public.goxion_b2_regimen_cliente r where r.cliente_id=p_cliente_id;
v_b2:=coalesce(v_b2,false);
select * into v_ciclo from public.goxion_b2_ciclos ci
where ci.cliente_id=p_cliente_id and ci.periodo=coalesce(p_periodo,v_cliente.periodo_pendiente);
if p_periodo is not null and p_periodo<>v_cliente.periodo_pendiente and not public.goxion_b2_periodo_abierto_v1(p_cliente_id,p_periodo) then
return jsonb_build_object('ok',false,'codigo','PERIODO_NO_CONCILIADO','cobrable',false);end if;
if (v_b2 and v_ciclo.id is null)
or (not v_b2 and v_ciclo.id is not null) then
return jsonb_build_object('ok',false,
'codigo',case when v_b2 then 'CICLO_B2_NO_PREPARADO'
else 'CICLO_B2_SIN_REGIMEN' end,
'requiere_revision',true,'cobrable',false);
end if;
if not v_b2 then
-- Sólo componente de promociones/beneficios; no invocar el motor final V1.
v_mensual:=public.goxion_estado_cuenta_beneficios(p_cliente_id,p_hoy);
if v_mensual is null
or left(coalesce(v_mensual->>'periodo',''),7)
<>to_char(v_cliente.periodo_pendiente,'YYYY-MM')
or v_mensual->>'total_actual' is null
or v_cliente.dia_pago not between 1 and 31 then
return jsonb_build_object('ok',false,'codigo','MENSUAL_INCOMPLETO',
'requiere_revision',true,'cobrable',false);
end if;
v_base:=round((v_mensual->>'subtotal')::numeric*100)::bigint;
v_descuento:=round(coalesce((v_mensual->'descuentos'->>'total')::numeric,0)*100)::bigint;
v_mora:=round(coalesce((v_mensual->'cargos'->>'total')::numeric,0)*100)::bigint;
v_saldo:=round((v_mensual->>'total_actual')::numeric*100)::bigint;
v_componentes_conocidos:=coalesce((v_mensual->'cargos'->>'mora_componentes_conocidos')::boolean,false);
v_mora_generada:=v_mora+coalesce((v_mensual->'cargos'->>'mora_generada_previa_centavos')::bigint,0);
v_mora:=least(v_saldo,v_mora+coalesce((v_mensual->'cargos'->>'mora_pendiente_previa_centavos')::bigint,0));
v_mora_natural:=v_mora;
v_mora_maxima:=v_mora+greatest(0,round(v_base*.50)::bigint-v_mora_generada);
v_mora_objetivo:=goxion_motor.mora_admin_objetivo_v1(p_cliente_id,v_cliente.periodo_pendiente,p_hoy,'mensual',p_cliente_id,v_mora);
if v_mora_objetivo is distinct from v_mora then
if not v_componentes_conocidos or v_mora_objetivo>v_mora_maxima then raise exception 'FIN_MORA_DECISION_INVALIDA';end if;
v_saldo:=v_saldo+v_mora_objetivo-v_mora;
v_mora_generada:=v_mora_generada+greatest(0,v_mora_objetivo-v_mora);
v_mora:=v_mora_objetivo;
end if;
if v_base<0 or v_descuento<0 or v_mora<0 or v_saldo<0
or v_descuento>v_base
or v_saldo>v_base-v_descuento+v_mora then
return jsonb_build_object('ok',false,'codigo','MENSUAL_IMPORTES_INCOMPATIBLES',
'requiere_revision',true,'cobrable',false);
end if;
v_hasta:=(v_cliente.periodo_pendiente+interval '1 month - 1 day')::date;
v_vence:=make_date(extract(year from v_cliente.periodo_pendiente)::int,
extract(month from v_cliente.periodo_pendiente)::int,
least(v_cliente.dia_pago,extract(day from v_hasta)::int));
v_items:=jsonb_build_array(jsonb_build_object(
'origen_tipo','mensual','origen_id',p_cliente_id,
'vencimiento',v_vence,'fecha_pactada',
nullif(v_mensual->>'fecha_pactada','')::date,
'base_centavos',v_base,'descuento_centavos',v_descuento,
'mora_centavos',v_mora,
'mora_generada_centavos',v_mora_generada,'mora_componentes_conocidos',v_componentes_conocidos,
'admite_decision_mora',v_componentes_conocidos,'mora_maxima_centavos',v_mora_maxima,
'saldo_pendiente_centavos',v_saldo,'liquidado',v_saldo=0));
v_total:=v_saldo;
else
-- Reglas B2 sobre cargos reales. A diferencia de una lectura de snapshots,
-- esta fórmula considera el día solicitado, prórroga y pérdida de lealtad.
select v_ciclo.lealtad_perdida or exists(
select 1 from public.goxion_b2_cargos b
where b.ciclo_id=v_ciclo.id and b.fecha_vencimiento<p_hoy and not b.liquidado
and not exists (
select 1 from public.goxion_b2_prorrogas pr
where pr.ciclo_id=b.ciclo_id and pr.fecha_original=b.fecha_vencimiento
and pr.estado='aprobada' and pr.fecha_pactada>=p_hoy))
into v_lealtad_perdida;
select coalesce(jsonb_agg(jsonb_build_object(
'origen_tipo','acceso','origen_id',q.id,
'acceso_id',q.cliente_acceso_id,
'vencimiento',q.fecha_vencimiento,
'fecha_pactada',q.fecha_pactada,
'prorroga_estado',q.prorroga_estado,
'base_centavos',q.base_centavos,
'descuento_centavos',
q.descuento_efectivo+q.descuento_comercial_centavos,
'mora_centavos',m.objetivo,
'admite_decision_mora',not q.liquidado,
'mora_maxima_centavos',q.mora_efectiva+greatest(0,round(q.base_centavos*.50)::bigint-(q.mora_generada_centavos+q.mora_efectiva-q.mora_pendiente_centavos)),
'saldo_pendiente_centavos',
q.principal_efectivo+m.objetivo,
'liquidado',q.liquidado
) order by q.fecha_vencimiento,q.id),'[]'::jsonb)
into v_items
from (
select b.*,
case when v_lealtad_perdida and not b.liquidado
then 0 else b.descuento_vigente_centavos end descuento_efectivo,
(b.principal_pendiente_centavos
+case when v_lealtad_perdida and not b.liquidado
then b.descuento_vigente_centavos else 0 end) principal_efectivo,
b.mora_pendiente_centavos
+case when pr.estado='aprobada' and p_hoy<=pr.fecha_pactada
then 0 else
least(
greatest(0,round(b.base_centavos*.50)::int-b.mora_generada_centavos),
greatest(0,p_hoy-greatest(b.mora_calculada_hasta,b.fecha_vencimiento))
*round((b.principal_pendiente_centavos+
case when v_lealtad_perdida and not b.liquidado
then b.descuento_vigente_centavos else 0 end)*.05)::int)
end mora_efectiva,
pr.fecha_pactada,
pr.estado prorroga_estado
from public.goxion_b2_cargos b
left join public.goxion_b2_prorrogas pr
on pr.ciclo_id=b.ciclo_id and pr.fecha_original=b.fecha_vencimiento
where b.ciclo_id=v_ciclo.id
) q
cross join lateral (select case when q.liquidado then q.mora_efectiva::bigint else
goxion_motor.mora_admin_objetivo_v1(p_cliente_id,v_ciclo.periodo,p_hoy,'acceso',q.id,q.mora_efectiva::bigint) end objetivo) m;
select count(*)::int,
coalesce(sum((x.value->>'saldo_pendiente_centavos')::bigint),0)::bigint
into v_n,v_total
from jsonb_array_elements(v_items) x;
if v_n=0 or v_total<0
or exists(
select 1 from jsonb_array_elements(v_items) x
where (x.value->>'base_centavos')::bigint<0
or (x.value->>'descuento_centavos')::bigint<0
or (x.value->>'descuento_centavos')::bigint>
(x.value->>'base_centavos')::bigint
or (x.value->>'mora_centavos')::bigint<0
or (x.value->>'saldo_pendiente_centavos')::bigint<0
or ((x.value->>'liquidado')::boolean
and (x.value->>'saldo_pendiente_centavos')::bigint>0))
then
return jsonb_build_object('ok',false,'codigo','B2_IMPORTES_INCOMPATIBLES',
'requiere_revision',true,'cobrable',false);
end if;
end if;
return jsonb_build_object('ok',true,
'codigo','COTIZACION_UNICA_VERIFICADA',
'cliente_id',p_cliente_id,'periodo',coalesce(p_periodo,v_cliente.periodo_pendiente),
'fecha_calculo',p_hoy,
'modo',case when v_b2 then 'multifecha' else 'mensual' end,
'fuente',case when v_b2 then 'cargos_b2' else 'componentes_mensuales' end,
'lealtad_perdida',case when v_b2 then v_lealtad_perdida else false end,
'total_pendiente_centavos',v_total,
'cantidad',jsonb_array_length(v_items),
'obligaciones',v_items,
'cobrable',true,'solo_qa',false);
end $function$;
revoke all on function goxion_motor.cotizar_obligaciones_periodo_v1(uuid, date, date) from public,anon,authenticated,service_role;
grant execute on function goxion_motor.cotizar_obligaciones_periodo_v1(uuid, date, date) to service_role;

CREATE OR REPLACE FUNCTION goxion_motor.sincronizar_obligaciones_periodo_v1(p_cliente_id uuid, p_hoy date, p_periodo date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
v_periodo date;
v_q jsonb;
v_item jsonb;
v_expected int;
v_total int:=0;
v_actual int;
begin
if p_cliente_id is null or p_hoy is null then
raise exception 'MOTOR_V1_SNAPSHOT_PARAMETROS_INVALIDOS';
end if;
select periodo_pendiente into v_periodo
from public.clientes where id=p_cliente_id for update;
if not found then raise exception 'MOTOR_V1_SNAPSHOT_CLIENTE_INEXISTENTE';end if;
v_periodo:=coalesce(p_periodo,v_periodo);
v_q:=goxion_motor.cotizar_obligaciones_periodo_v1(p_cliente_id,p_hoy,v_periodo);
if v_q->>'ok' is distinct from 'true'
or v_q->>'periodo' is null
or (v_q->>'periodo')::date is distinct from v_periodo
or jsonb_typeof(v_q->'obligaciones') is distinct from 'array' then
raise exception 'MOTOR_V1_SNAPSHOT_COTIZACION_INCOMPATIBLE';
end if;
v_expected:=jsonb_array_length(v_q->'obligaciones');
if v_expected<1 or v_expected>80 then
raise exception 'MOTOR_V1_SNAPSHOT_CANTIDAD_INVALIDA';
end if;
for v_item in select value from jsonb_array_elements(v_q->'obligaciones') loop
if v_item->>'origen_tipo' not in ('mensual','acceso')
or v_item->>'origen_id' is null
or v_item->>'saldo_pendiente_centavos' is null
or (v_item->>'saldo_pendiente_centavos')::bigint<0 then
raise exception 'MOTOR_V1_SNAPSHOT_OBLIGACION_INVALIDA';
end if;
insert into goxion_motor.obligaciones_v1(
cliente_id,periodo,origen_tipo,origen_id,fecha_vencimiento,
base_centavos,descuento_centavos,mora_centavos,
saldo_pendiente_centavos,liquidado,fecha_snapshot
) values(
p_cliente_id,v_periodo,v_item->>'origen_tipo',
(v_item->>'origen_id')::uuid,(v_item->>'vencimiento')::date,
(v_item->>'base_centavos')::bigint,
(v_item->>'descuento_centavos')::bigint,
(v_item->>'mora_centavos')::bigint,
(v_item->>'saldo_pendiente_centavos')::bigint,
(v_item->>'liquidado')::boolean,p_hoy
)
on conflict(cliente_id,periodo,origen_tipo,origen_id) do update set
fecha_vencimiento=excluded.fecha_vencimiento,
base_centavos=excluded.base_centavos,
descuento_centavos=excluded.descuento_centavos,
mora_centavos=excluded.mora_centavos,
saldo_pendiente_centavos=excluded.saldo_pendiente_centavos,
liquidado=excluded.liquidado,
fecha_snapshot=excluded.fecha_snapshot,
actualizado_en=now();
v_total:=v_total+1;
end loop;
select count(*) into v_actual from goxion_motor.obligaciones_v1
where cliente_id=p_cliente_id and periodo=v_periodo and origen_tipo in ('mensual','acceso');
if v_total<>v_expected or v_actual<>v_expected then
raise exception 'MOTOR_V1_SNAPSHOT_OBLIGACIONES_NO_CONCILIADAS';
end if;
return jsonb_build_object('ok',true,'cliente_id',p_cliente_id,
'periodo',v_periodo,'snapshot',p_hoy,'obligaciones',v_total,
'total_pendiente_centavos',v_q->'total_pendiente_centavos');
end $function$;
revoke all on function goxion_motor.sincronizar_obligaciones_periodo_v1(uuid, date, date) from public,anon,authenticated,service_role;
grant execute on function goxion_motor.sincronizar_obligaciones_periodo_v1(uuid, date, date) to service_role;

CREATE OR REPLACE FUNCTION goxion_motor.cerrar_ciclo_b2_ordenado_v1(p_cliente_id uuid, p_ciclo uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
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
v_streak=case when v_lealtad_perdida then 0 else v_ciclo.racha_inicio+1 end;
update public.goxion_b2_ciclos set
estado='liquidado',liquidado_en=now(),racha_aplicada=true
where id=v_ciclo.id and estado='pendiente';
if not found then raise exception 'Ciclo ya cerrado';end if;
select coalesce(sum(monto_centavos),0) into v_sum
from public.goxion_b2_abonos_aprobados a
join public.goxion_b2_cargos b on b.id=a.cargo_id
where b.ciclo_id=v_ciclo.id;
v_label=(array['enero', 'febrero','marzo','abril','mayo','junio',
'julio','agosto','septiembre','octubre','noviembre','diciembre'])
[extract(month from v_ciclo.periodo)::integer]
|| ' de ' ||
extract(year from v_ciclo.periodo)::integer;
if exists(select 1 from public.pagos where cliente_id=p_cliente_id
and public.goxion_periodo_pago_canonico(periodo)=v_ciclo.periodo) then
raise exception 'Pago global ya existe: impedir doble acreditación';
end if;
-- Sólo ESTA transacción puede insertar el recibo global B2.
-- El trigger de guardia bloqueará cualquier aprobación mensual paralela.
perform pg_catalog.set_config('goxion.b2_recibo_autorizado',v_ciclo.id::text,true);
-- ÚNICO comprobante consolidado para historial y triggers existentes.
insert into public.pagos(cliente_id,fecha,periodo,monto,estado,notas,
puntual,lealtad_efecto,racha_resultado)
values(p_cliente_id,v_hoy,v_label, v_sum::numeric/100,'pagado',
'B2: liquidación de vencimientos por acceso',
not v_lealtad_perdida,
case when v_lealtad_perdida then 'reinicio' else 'sumo' end,v_streak);
perform pg_catalog.set_config('goxion.b2_recibo_autorizado','',true);
-- Sólo el recibo consolidado dispara el consumo existente de beneficios.
-- Comprobar el mismo monto/origen; cualquier diferencia revierte el recibo
-- y todas las aplicaciones de este comprobante.
for v_item in
select fuente,referencia_id,sum(monto_centavos) cents
from public.goxion_b2_atribuciones_comerciales
where cliente_id=p_cliente_id and periodo=v_ciclo.periodo
group by fuente,referencia_id
loop
if v_item.fuente='programado' and not exists(
select 1 from public.beneficio_aplicaciones a
where a.beneficio_id=v_item.referencia_id
and a.cliente_id=p_cliente_id and a.periodo=v_ciclo.periodo
and a.estado='consumido'
and round(a.monto_aplicado*100)::bigint=v_item.cents) then
raise exception 'B2_CONSUMO_BENEFICIO_NO_COINCIDE';end if;
if v_item.fuente='promocion' and not (
exists(select 1 from public.promocion_adquisiciones a
where a.adquisicion_id=v_item.referencia_id
and a.cliente_id=p_cliente_id and a.periodo=v_ciclo.periodo
and a.estado='consumido'
and round(a.ahorro_aplicado*100)::bigint=v_item.cents)
or exists(select 1 from public.promocion_aplicaciones a
where a.asignacion_id=v_item.referencia_id
and a.cliente_id=p_cliente_id and a.periodo=v_ciclo.periodo
and a.estado='consumido'
and round(a.ahorro_aplicado*100)::bigint=v_item.cents)) then
raise exception 'B2_CONSUMO_PROMOCION_NO_COINCIDE';end if;
if v_item.fuente='trato_justo' and exists(
select 1 from public.trato_justo_compensaciones a
where a.id=v_item.referencia_id and a.cliente_id=p_cliente_id and a.activo)
then raise exception 'B2_CONSUMO_TRATO_JUSTO_NO_COINCIDE';end if;
end loop;
update public.clientes set
pagos_puntuales=v_streak,estado='pagado',pago_en_revision=false,
periodo_pendiente=(v_ciclo.periodo+interval '1 month')::date,
pago_revision_estado='aprobado',pago_revision_mensaje=null,
pago_revision_monto_faltante=0,pago_revision_updated_at=now()
where id=p_cliente_id;
-- Siguiente vencimiento de cada acceso (29/30/31 sujeto a mes).
-- Sólo se renuevan los calendarios de accesos y servicios ACTIVOS:
-- un calendario de un servicio ya cancelado no se toca (el trigger
-- goxion_validar_calendario_acceso rechaza cualquier update de un
-- calendario inactivo y revertiría el cierre entero). Mismo patrón
-- que la regla por-cargo (Fase 2) y la conversión: de cuenta a activo.
update public.goxion_calendario_accesos cal set
cobertura_hasta=make_date(
extract(year from v_ciclo.periodo+interval '1 month')::integer,
extract(month from v_ciclo.periodo+interval '1 month')::integer,
least(cal.dia_corte,
extract(day from
date_trunc('month', v_ciclo.periodo+interval '2 months')-interval '1 day')::integer)),
verificado_en=now(),actualizado_por='b2:renovacion_acreditada'
where cal.cliente_id=p_cliente_id and cal.estado='verificado'
and exists(select 1 from public.goxion_b2_cargos b
where b.ciclo_id=v_ciclo.id and b.cliente_acceso_id=cal.cliente_acceso_id)
and exists(select 1 from public.cliente_accesos a
join public.cliente_servicios s on s.id=a.cliente_servicio_id
where a.id=cal.cliente_acceso_id and a.activo and s.activo and not goxion_motor.es_contrato_prepago_v1(s.id)
and s.cliente_id=p_cliente_id);
-- Conversión automática a fecha única (Fase 7, principio 9): si al
-- cerrar el ciclo queda UNA sola fecha de cobro entre los calendarios
-- verificados de los accesos activos, el régimen B2 se desactiva en
-- esta misma operación y el cliente pasa a fecha única desde el
-- siguiente periodo. La conversión vive dentro del propio motor
-- (en el cierre de ciclo), no en otro proceso.
-- Se mide en FECHAS, no en servicios: un cliente con un solo
-- servicio pero dos fechas (Nayeli: Vix días 6 y 30) no se convierte.
select count(distinct cal.dia_corte) into v_fechas
from public.goxion_calendario_accesos cal
join public.cliente_accesos a on a.id=cal.cliente_acceso_id
join public.cliente_servicios s on s.id=a.cliente_servicio_id
and s.activo and not goxion_motor.es_contrato_prepago_v1(s.id) and s.cliente_id=p_cliente_id
where cal.cliente_id=p_cliente_id and cal.estado='verificado'
and a.activo;
if v_fechas=1 and not exists(select 1 from public.goxion_b2_ciclos where cliente_id=p_cliente_id and periodo=(v_ciclo.periodo+interval '1 month')::date and renovacion_anticipada and estado='pendiente') then
begin
v_convertido=public.goxion_b2_desactivar_cliente(
p_cliente_id,true,'sistema:cierre-ciclo',
'una sola fecha al cerrar el ciclo');
exception when others then
get stacked diagnostics v_error_conversion=MESSAGE_TEXT;
end;
end if;
-- Si no se convirtió (más de una fecha, o la conversión falló), se
-- prepara el siguiente ciclo B2 como hoy. Si la conversión falló,
-- iniciar_ciclo fallará igual y quedará en revisión por Admin: el
-- cierre NO se revierte por eso.
if coalesce(v_convertido->>'regimen_activo','true')<>'false' then
begin
v_siguiente=public.goxion_b2_iniciar_ciclo(
p_cliente_id,(v_ciclo.periodo+interval '1 month')::date);
exception when others then
get stacked diagnostics v_error_siguiente=MESSAGE_TEXT;
end;
end if;
select id into v_next_id from public.goxion_b2_ciclos where cliente_id=p_cliente_id
and periodo=(v_ciclo.periodo+interval '1 month')::date and estado='pendiente' and renovacion_anticipada;
if v_next_id is not null and public.goxion_b2_anticipado_sin_beneficios_v1(p_cliente_id,(v_ciclo.periodo+interval '1 month')::date) and not exists(select 1 from public.goxion_b2_cargos where ciclo_id=v_next_id and not liquidado) then
perform goxion_motor.cerrar_ciclo_b2_ordenado_v1(p_cliente_id,v_next_id);
end if;
return jsonb_build_object('cerrado',true,'siguiente',v_siguiente,'error_siguiente',v_error_siguiente,
'convertido',v_convertido,'error_conversion',v_error_conversion,'fechas',v_fechas);
end $function$;
revoke all on function goxion_motor.cerrar_ciclo_b2_ordenado_v1(uuid, uuid) from public,anon,authenticated,service_role;
grant execute on function goxion_motor.cerrar_ciclo_b2_ordenado_v1(uuid, uuid) to service_role;

CREATE OR REPLACE FUNCTION public.goxion_b2_cotizar_cuenta_v1(p_cliente_id uuid, p_hoy date DEFAULT ((now() AT TIME ZONE 'America/Mexico_City'::text))::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_p date; v_ci record; v_q jsonb; v_rows jsonb:='[]'; v_hist jsonb:='[]'; v_total bigint; v_due bigint;
 v_base jsonb; v_open int:=0; v_ids uuid[]:=array[]::uuid[];
begin
 select periodo_pendiente into v_p from public.clientes where id=p_cliente_id;
 for v_ci in select id,periodo,renovacion_anticipada from public.goxion_b2_ciclos
 where cliente_id=p_cliente_id and (periodo=v_p or public.goxion_b2_periodo_abierto_v1(p_cliente_id,periodo)) order by periodo loop
  if v_ci.renovacion_anticipada and not public.goxion_b2_anticipado_sin_beneficios_v1(p_cliente_id,v_ci.periodo) then
   return jsonb_build_object('ok',false,'codigo','RENOVACION_BENEFICIO_REQUIERE_CONCILIACION','cobrable',false);
  end if;
  v_q:=public.goxion_b2_cotizar_ciclo(p_cliente_id,v_ci.periodo,p_hoy);
  if v_q->>'ok' is distinct from 'true' then return v_q;end if;
  if v_ci.periodo=v_p then v_base:=v_q;end if;
  v_open:=v_open+1; v_ids:=array_append(v_ids,v_ci.id);
  select v_rows||coalesce(jsonb_agg(x||jsonb_build_object('ciclo_id',v_ci.id,'periodo',v_ci.periodo)),'[]') into v_rows
   from jsonb_array_elements(v_q->'cargos') x;
 end loop;
 if v_base is null or v_open=0 then return jsonb_build_object('ok',false,'codigo','CICLO_NO_PREPARADO','cobrable',false);end if;
 -- Superseded PAID line moves to history; no outstanding line may be hidden.
 select coalesce(jsonb_agg(x),'[]') into v_hist from jsonb_array_elements(v_rows) x
 where (x->>'pagado')::boolean and exists(select 1 from jsonb_array_elements(v_rows) n
 where n->>'acceso_id'=x->>'acceso_id' and (n->>'periodo')::date>(x->>'periodo')::date);
 select coalesce(jsonb_agg(x order by x->>'vence',x->>'cargo_id'),'[]') into v_rows
 from jsonb_array_elements(v_rows) x where not exists(select 1 from jsonb_array_elements(v_hist) h where h->>'cargo_id'=x->>'cargo_id');
 select coalesce(sum((x->>'total_centavos')::bigint),0),
 coalesce(sum((x->>'total_centavos')::bigint) filter(where coalesce(case when x->>'prorroga_estado'='aprobada' then (x->>'fecha_pactada')::date end,(x->>'vence')::date)<=p_hoy),0)
 into v_total,v_due from jsonb_array_elements(v_rows) x where not (x->>'pagado')::boolean;
 return v_base||jsonb_build_object('ciclo_id',v_ids[1],'ciclos',to_jsonb(v_ids),'periodos_abiertos',v_open,
 'cargos',v_rows,'cargos_historicos',v_hist,'total_pendiente_centavos',v_total,
 'total_exigible_centavos',v_due,'permite_pago_total',v_open=1);
end $function$;
revoke all on function public.goxion_b2_cotizar_cuenta_v1(uuid, date) from public,anon,authenticated,service_role;
grant execute on function public.goxion_b2_cotizar_cuenta_v1(uuid, date) to service_role;

CREATE OR REPLACE FUNCTION public.goxion_admin_adquirir_promocion_v1(p_cliente_id uuid, p_promocion_id uuid, p_periodo_inicio date, p_operation_id uuid, p_revision integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare c public.clientes%rowtype; p public.promociones_catalogo%rowtype;
 a public.promocion_adquisiciones%rowtype;
 hoy date:=(now() at time zone 'America/Mexico_City')::date;
begin
 if p_cliente_id is null or p_promocion_id is null or p_operation_id is null
 or p_periodo_inicio is null or p_revision is null or p_revision<1
 or p_periodo_inicio<>date_trunc('month',p_periodo_inicio)::date then
  raise exception 'PROMO_ADMIN_DATOS_INVALIDOS';
 end if;
 select * into c from public.clientes where id=p_cliente_id for update;
 if c.id is null then raise exception 'PROMO_ADMIN_CLIENTE_NO_DISPONIBLE';end if;
 select * into a from public.promocion_adquisiciones where operation_id=p_operation_id;
 if a.id is not null then
  if a.cliente_id<>p_cliente_id or a.promocion_id<>p_promocion_id
  or a.periodo_inicio<>p_periodo_inicio or a.promocion_revision_snapshot<>p_revision
  or a.origen<>'admin-servicios-v2' then raise exception 'PROMO_ADMIN_CLAVE_REUTILIZADA';end if;
  return public.goxion_adquirir_promocion(p_cliente_id,p_promocion_id,p_periodo_inicio,p_operation_id,'admin-servicios-v2');
 end if;
 if c.estado='suspendido' or coalesce(c.pago_en_revision,false)
 or exists(select 1 from public.goxion_b2_comprobantes where cliente_id=p_cliente_id and estado='reportado')
 or coalesce((public.goxion_legal_estado_acceso(p_cliente_id)->>'bloquea_operaciones')::boolean,false)
 then raise exception 'PROMO_ADMIN_CLIENTE_NO_DISPONIBLE';end if;
 if exists(select 1 from public.goxion_b2_regimen_cliente where cliente_id=p_cliente_id and activo)
 or exists(select 1 from public.goxion_b2_ciclos where cliente_id=p_cliente_id and estado='pendiente')
 then raise exception 'PROMO_ADMIN_CALENDARIO_REQUIERE_CONCILIACION';end if;
 if c.periodo_pendiente is distinct from p_periodo_inicio or p_periodo_inicio<date_trunc('month',hoy)::date
 then raise exception 'PROMO_ADMIN_PERIODO_CAMBIO';end if;
 select * into p from public.promociones_catalogo where id=p_promocion_id for share;
 if p.id is null or p.revision is distinct from p_revision then raise exception 'PROMO_ADMIN_OFERTA_CAMBIO';end if;
 if exists(select 1 from public.promocion_items pi
   where pi.promocion_id=p_promocion_id and (
    (select count(*) from public.cliente_servicios cs where cs.cliente_id=p_cliente_id and cs.activo and cs.servicio_id=pi.servicio_id)>1
    or (select count(*) from public.cliente_accesos ac join public.cliente_servicios cs on cs.id=ac.cliente_servicio_id and cs.activo
         where ac.cliente_id=p_cliente_id and ac.activo and cs.servicio_id=pi.servicio_id)>1
   )) then raise exception 'PROMO_ADMIN_ACCESOS_AMBIGUOS';end if;
 -- The canonical acquisition owns eligibility, stock, offers, period allocation and audit.
 return public.goxion_adquirir_promocion(p_cliente_id,p_promocion_id,p_periodo_inicio,p_operation_id,'admin-servicios-v2');
end $function$;
revoke all on function public.goxion_admin_adquirir_promocion_v1(uuid, uuid, date, uuid, integer) from public,anon,authenticated,service_role;
grant execute on function public.goxion_admin_adquirir_promocion_v1(uuid, uuid, date, uuid, integer) to service_role;

CREATE OR REPLACE FUNCTION public.goxion_admin_pago_externo_seleccion_v1(p_cliente_id uuid, p_periodo date, p_fecha_pago date, p_evidencia_nota text, p_operation_id uuid, p_confirmado boolean, p_asignaciones jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
hoy date:=(now() at time zone 'America/Mexico_City')::date;
nota text:=btrim(coalesce(p_evidencia_nota,''));
a jsonb; item jsonb; q jsonb; r jsonb; previo record;
asignaciones jsonb; ops jsonb:='[]'; op uuid;
monto bigint; saldo bigint; total bigint:=0; mora bigint:=0; aplicada bigint; n int; objetivo bigint; v_natural bigint;
begin
if p_confirmado is distinct from true or p_cliente_id is null or p_operation_id is null
or p_periodo is null or p_periodo<>date_trunc('month',p_periodo)::date
or p_fecha_pago is null or p_fecha_pago>hoy or length(nota) not between 8 and 240
or jsonb_typeof(p_asignaciones) is distinct from 'array' then
raise exception 'FIN_PAGO_EXTERNO_DATOS_INVALIDOS';end if;
n:=jsonb_array_length(p_asignaciones);
if n not between 1 and 100 then raise exception 'FIN_ASIGNACIONES_INVALIDAS';end if;
-- Strictly validate and normalize before taking locks or casting user input.
for a in select value from jsonb_array_elements(p_asignaciones) loop
if jsonb_typeof(a) is distinct from 'object'
or coalesce(a->>'origen_tipo','') not in ('mensual','acceso','prepago')
or coalesce(a->>'origen_id','') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
or coalesce(a->>'monto_centavos','') !~ '^[1-9][0-9]{0,9}$'
or coalesce(a->>'saldo_esperado_centavos','') !~ '^[1-9][0-9]{0,9}$' then
raise exception 'FIN_ASIGNACIONES_INVALIDAS';end if;
monto:=(a->>'monto_centavos')::bigint;saldo:=(a->>'saldo_esperado_centavos')::bigint;
if saldo>1000000000 then raise exception 'FIN_ASIGNACIONES_INVALIDAS';end if;
if a ? 'mora_objetivo_centavos' or a ? 'mora_original_centavos' or a ? 'motivo_mora' then
if coalesce(a->>'mora_objetivo_centavos','') !~ '^(0|[1-9][0-9]{0,9})$'
or coalesce(a->>'mora_original_centavos','') !~ '^(0|[1-9][0-9]{0,9})$'
or length(btrim(coalesce(a->>'motivo_mora',''))) not between 3 and 160
or (a->>'mora_objetivo_centavos')::bigint>1000000000
or (a->>'mora_original_centavos')::bigint>saldo
then raise exception 'FIN_MORA_DECISION_INVALIDA';end if;
elsif monto>saldo then raise exception 'FIN_ASIGNACIONES_INVALIDAS';end if;
total:=total+monto;
end loop;
if total>1000000000 or (select count(distinct (value->>'origen_tipo',value->>'origen_id')) from jsonb_array_elements(p_asignaciones))<>n
then raise exception 'FIN_ASIGNACIONES_INVALIDAS';end if;
select jsonb_agg(jsonb_build_object('origen_tipo',value->>'origen_tipo','origen_id',value->>'origen_id',
'monto_centavos',(value->>'monto_centavos')::bigint,'saldo_esperado_centavos',(value->>'saldo_esperado_centavos')::bigint)
||case when value ? 'mora_objetivo_centavos' then jsonb_build_object('mora_objetivo_centavos',(value->>'mora_objetivo_centavos')::bigint,
'mora_original_centavos',(value->>'mora_original_centavos')::bigint,'motivo_mora',btrim(value->>'motivo_mora')) else '{}'::jsonb end
order by value->>'origen_tipo',value->>'origen_id') into asignaciones
from jsonb_array_elements(p_asignaciones);
perform 1 from public.clientes where id=p_cliente_id for update;
if not found then raise exception 'FIN_CLIENTE_NO_HABILITADO';end if;
select * into previo from public.goxion_admin_pagos_externos_v1 where operation_id=p_operation_id;
if found then
if previo.cliente_id is distinct from p_cliente_id or previo.periodo is distinct from p_periodo
or previo.monto_centavos is distinct from total or previo.fecha_pago is distinct from p_fecha_pago
or previo.evidencia_nota is distinct from nota or previo.resultado->'asignaciones' is distinct from asignaciones
then raise exception 'FIN_CLAVE_REUTILIZADA';end if;
return previo.resultado||jsonb_build_object('repetida',true);
end if;
q:=public.goxion_admin_cotizar_pago_externo_seleccion_v1(p_cliente_id,p_fecha_pago,p_periodo);
if (q->>'periodo')::date is distinct from p_periodo or q->>'modo' not in ('mensual','multifecha','prepago')
then raise exception 'FIN_SALDO_O_PERIODO_DESACTUALIZADO';end if;
-- Validate every selected obligation on the same snapshot before anything is applied.
for a in select value from jsonb_array_elements(asignaciones) loop
select value into item from jsonb_array_elements(q->'obligaciones')
where value->>'origen_tipo'=a->>'origen_tipo' and value->>'origen_id'=a->>'origen_id';
if item is null or item->>'liquidado' is distinct from 'false'
or (item->>'saldo_pendiente_centavos')::bigint is distinct from (a->>'saldo_esperado_centavos')::bigint then
raise exception 'FIN_SALDO_O_PERIODO_DESACTUALIZADO';end if;
saldo:=(a->>'saldo_esperado_centavos')::bigint;
if a ? 'mora_objetivo_centavos' then
v_natural:=(a->>'mora_original_centavos')::bigint;objetivo:=(a->>'mora_objetivo_centavos')::bigint;
if (item->>'mora_centavos')::bigint is distinct from v_natural then raise exception 'FIN_MORA_DESACTUALIZADA';end if;
if item->>'admite_decision_mora' is distinct from 'true' or objetivo>(item->>'mora_maxima_centavos')::bigint then raise exception 'FIN_MORA_DECISION_INVALIDA';end if;
saldo:=saldo+objetivo-v_natural;
end if;
if saldo<=0 or saldo>1000000000 or (a->>'monto_centavos')::bigint>saldo then raise exception 'FIN_ASIGNACIONES_INVALIDAS';end if;
if (a->>'monto_centavos')::bigint<saldo
and item->>'admite_abono' is distinct from 'true' then
-- The monthly engine has no explicit allocation of a partial payment to
-- accrued mora. Do not report an invented number to cash accounting.
raise exception 'FIN_ABONO_MORA_REQUIERE_CONCILIACION';end if;
end loop;
perform set_config('goxion.pago_externo_atestacion',p_cliente_id::text||'|'||p_periodo::text||'|'||p_fecha_pago::text,true);
for a,item in
select x.value,y.value from jsonb_array_elements(asignaciones) x
join jsonb_array_elements(q->'obligaciones') y on y.value->>'origen_tipo'=x.value->>'origen_tipo' and y.value->>'origen_id'=x.value->>'origen_id'
order by (y.value->>'vencimiento')::date,y.value->>'origen_id'
loop
monto:=(a->>'monto_centavos')::bigint;saldo:=(a->>'saldo_esperado_centavos')::bigint;op:=gen_random_uuid();
if a ? 'mora_objetivo_centavos' then
saldo:=saldo+(a->>'mora_objetivo_centavos')::bigint-(a->>'mora_original_centavos')::bigint;
perform set_config('goxion.mora_admin',a::text,true);
else perform set_config('goxion.mora_admin','',true);end if;
if item->>'origen_tipo'='prepago' then
 perform set_config('goxion.prepago_atestacion',p_cliente_id::text||'|'||(item->>'origen_id')||'|'||op::text||'|'||p_fecha_pago::text,true);
end if;
r:=goxion_motor.aprobar_con_efectos_v1(p_cliente_id,p_periodo,item->>'origen_tipo',(item->>'origen_id')::uuid,
op,monto,saldo,p_fecha_pago,p_fecha_pago<=(item->>'vencimiento')::date,
case when item->>'origen_tipo'='prepago' then nota else 'Comprobante recibido por Admin: '||nota end,
case when item->>'origen_tipo'='prepago' then 'admin:prepago-v1' else 'admin:pago-externo-v1' end);
perform set_config('goxion.prepago_atestacion','',true);
perform set_config('goxion.mora_admin','',true);
if r->>'ok' is distinct from 'true' or (r->>'saldo_restante_centavos')::bigint is distinct from saldo-monto then
raise exception 'FIN_PAGO_NO_CONCILIADO';end if;
aplicada:=case when item->>'origen_tipo'='prepago' then 0 when item->>'origen_tipo'='acceso' or item->>'mora_componentes_conocidos'='true' then (r->'acreditacion_original'->>'mora_aplicada_centavos')::bigint
when monto=saldo then (item->>'mora_centavos')::bigint else 0 end;
if aplicada is null or aplicada<0 or aplicada>monto then raise exception 'FIN_PAGO_NO_CONCILIADO';end if;
mora:=mora+aplicada;
ops:=ops||jsonb_build_array(jsonb_build_object('operation_id',op,'origen_id',item->>'origen_id','monto_centavos',monto));
end loop;
perform set_config('goxion.pago_externo_atestacion','',true);
if jsonb_array_length(ops)<>n then raise exception 'FIN_PAGO_NO_CONCILIADO';end if;
r:=jsonb_build_object('ok',true,'operation_id',p_operation_id,'periodo_pagado',p_periodo,
'monto_centavos',total,'mora_centavos',mora,'operaciones',ops,'asignaciones',asignaciones,'repetida',false);
insert into public.goxion_admin_pagos_externos_v1(operation_id,cliente_id,periodo,monto_centavos,fecha_pago,evidencia_nota,resultado)
values(p_operation_id,p_cliente_id,p_periodo,total,p_fecha_pago,nota,r);
return r;
end $function$;
revoke all on function public.goxion_admin_pago_externo_seleccion_v1(uuid, date, date, text, uuid, boolean, jsonb) from public,anon,authenticated,service_role;
grant execute on function public.goxion_admin_pago_externo_seleccion_v1(uuid, date, date, text, uuid, boolean, jsonb) to service_role;

CREATE OR REPLACE FUNCTION public.goxion_admin_cotizar_pago_externo_periodo_v1(p_cliente_id uuid, p_fecha_pago date, p_periodo date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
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
end $function$;
revoke all on function public.goxion_admin_cotizar_pago_externo_periodo_v1(uuid, date, date) from public,anon,authenticated,service_role;
grant execute on function public.goxion_admin_cotizar_pago_externo_periodo_v1(uuid, date, date) to service_role;

CREATE OR REPLACE FUNCTION public.goxion_admin_periodos_pago_v1(p_cliente_id uuid, p_fecha_pago date, p_periodo date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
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
end $function$;
revoke all on function public.goxion_admin_periodos_pago_v1(uuid, date, date) from public,anon,authenticated,service_role;
grant execute on function public.goxion_admin_periodos_pago_v1(uuid, date, date) to service_role;

CREATE OR REPLACE FUNCTION public.goxion_admin_cotizar_pago_externo_seleccion_v1(p_cliente_id uuid, p_fecha_pago date, p_periodo date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare q jsonb; items jsonb; prepagos jsonb; extras jsonb; opciones jsonb; actual date; total_extra bigint; otro jsonb;
begin
 if p_fecha_pago is null or p_fecha_pago>(now() at time zone 'America/Mexico_City')::date then raise exception 'FIN_FECHA_PAGO_INVALIDA';end if;
 prepagos:=goxion_motor.cotizar_prepagos_admin_v1(p_cliente_id,p_fecha_pago);
 begin
  q:=public.goxion_admin_periodos_pago_v1(p_cliente_id,p_fecha_pago,p_periodo);
 exception when others then
  if SQLERRM not in ('FIN_SIN_SALDO_COBRABLE','FIN_PERIODO_NO_DISPONIBLE') or jsonb_array_length(prepagos)=0 then raise;end if;
  actual:=p_periodo;
  if actual is null then select min((value->>'periodo')::date) into actual from jsonb_array_elements(prepagos);end if;
  if not exists(select 1 from jsonb_array_elements(prepagos) where (value->>'periodo')::date=actual) then raise;end if;
  q:=jsonb_build_object('ok',true,'cobrable',true,'cliente_id',p_cliente_id,'periodo',actual,'modo','prepago',
   'total_pendiente_centavos',0,'obligaciones','[]'::jsonb,'periodos_disponibles','[]'::jsonb,
   'fecha_pago',p_fecha_pago,'fecha_calculo',p_fecha_pago);
  -- When the package has a different due month, keep the ordinary period selectable.
  begin
   otro:=public.goxion_admin_periodos_pago_v1(p_cliente_id,p_fecha_pago,null);
   q:=q||jsonb_build_object('periodos_disponibles',otro->'periodos_disponibles');
  exception when others then
   if SQLERRM not in ('FIN_SIN_SALDO_COBRABLE','FIN_PERIODO_NO_DISPONIBLE','FIN_FECHA_ANTES_PERIODO','FIN_FECHA_REQUIERE_CONCILIACION') then raise;end if;
  end;
 end;
 select coalesce(jsonb_agg(item||jsonb_build_object(
   'admite_abono',item->>'origen_tipo'='acceso' or (item->>'mora_centavos')::bigint=0 or item->>'mora_componentes_conocidos'='true',
   'nombre',case when item->>'origen_tipo'='mensual' then 'Ciclo mensual' else cs.nombre end,
   'ordinal',ca.ordinal)
   order by ord),'[]'::jsonb) into items
 from jsonb_array_elements(q->'obligaciones') with ordinality as t(item,ord)
 left join public.goxion_b2_cargos b on item->>'origen_tipo'='acceso' and b.id::text=item->>'origen_id' and b.cliente_id=p_cliente_id
 left join public.cliente_servicios cs on cs.id=b.cliente_servicio_id and cs.cliente_id=p_cliente_id
 left join public.cliente_accesos ca on ca.id=b.cliente_acceso_id and ca.cliente_id=p_cliente_id;
 actual:=(q->>'periodo')::date;
 select coalesce(jsonb_agg(value order by value->>'vencimiento',value->>'origen_id'),'[]'::jsonb),
 coalesce(sum((value->>'saldo_pendiente_centavos')::bigint),0) into extras,total_extra
 from jsonb_array_elements(prepagos) where (value->>'periodo')::date=actual;
 select coalesce(jsonb_agg(jsonb_build_object('periodo',p,'seleccionado',p=actual) order by p),'[]'::jsonb) into opciones
 from (select (value->>'periodo')::date p from jsonb_array_elements(q->'periodos_disponibles')
       union select (value->>'periodo')::date from jsonb_array_elements(prepagos)) z;
 return q||jsonb_build_object('modo_captura','seleccion_v1','obligaciones',items||extras,
  'periodos_disponibles',opciones,'total_pendiente_centavos',(q->>'total_pendiente_centavos')::bigint+total_extra);
end $function$;
revoke all on function public.goxion_admin_cotizar_pago_externo_seleccion_v1(uuid, date, date) from public,anon,authenticated,service_role;
grant execute on function public.goxion_admin_cotizar_pago_externo_seleccion_v1(uuid, date, date) to service_role;

CREATE OR REPLACE FUNCTION goxion_motor.mora_admin_objetivo_v1(p_cliente uuid, p_periodo date, p_fecha date, p_tipo text, p_origen uuid, p_natural bigint)
 RETURNS bigint
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare x jsonb;
begin
 if coalesce(current_setting('goxion.pago_externo_atestacion',true),'')
    <>p_cliente::text||'|'||p_periodo::text||'|'||p_fecha::text then return p_natural;end if;
 x:=nullif(current_setting('goxion.mora_admin',true),'')::jsonb;
 if x is null or x->>'origen_tipo' is distinct from p_tipo or x->>'origen_id' is distinct from p_origen::text
 then return p_natural;end if;
 if (x->>'mora_original_centavos')::bigint is distinct from p_natural
 or (x->>'mora_objetivo_centavos')::bigint<0 or x->>'mora_objetivo_centavos' is null
 then raise exception 'FIN_MORA_DESACTUALIZADA';end if;
 return (x->>'mora_objetivo_centavos')::bigint;
end $function$;
revoke all on function goxion_motor.mora_admin_objetivo_v1(uuid, date, date, text, uuid, bigint) from public,anon,authenticated,service_role;
grant execute on function goxion_motor.mora_admin_objetivo_v1(uuid, date, date, text, uuid, bigint) to service_role;

CREATE OR REPLACE FUNCTION goxion_motor.cotizar_calendario_prepago_v1(p_fecha_contratacion date, p_meses integer, p_importe_centavos bigint, p_ciclos_liquidados integer, p_hoy date, p_renovacion_activa boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare v_meses_pagados bigint;v_hasta date;v_proximo date;v_fin_proximo date;v_estado text;
begin
 if p_fecha_contratacion is null or not isfinite(p_fecha_contratacion)
 or p_hoy is null or not isfinite(p_hoy)
 or p_meses is null or p_meses<=0 or p_importe_centavos is null or p_importe_centavos<=0
 or p_ciclos_liquidados is null or p_ciclos_liquidados<0 or p_renovacion_activa is null
 then raise exception 'PREPAGO_DATOS_INVALIDOS';end if;
 v_meses_pagados:=p_meses::bigint*p_ciclos_liquidados::bigint;
 if v_meses_pagados+p_meses>2147483647 then raise exception 'PREPAGO_DURACION_INVALIDA';end if;
 -- Elegir las fechas desde la misma ancla inicial evita que un febrero corto
 -- desplace definitivamente un vencimiento el día 29, 30 o 31.
 v_proximo:=(p_fecha_contratacion+make_interval(months=>v_meses_pagados::integer))::date;
 v_fin_proximo:=(p_fecha_contratacion+make_interval(months=>(v_meses_pagados+p_meses)::integer))::date;
 if p_ciclos_liquidados>0 then v_hasta:=v_proximo;end if;
 v_estado:=case
   when not p_renovacion_activa then 'sin_renovacion'
   when p_hoy<p_fecha_contratacion then 'programada'
   when p_ciclos_liquidados=0 then 'pago_inicial_pendiente'
   when p_hoy<v_hasta then 'vigente'
   when p_hoy=v_hasta then 'renovacion_pendiente'
   else 'renovacion_vencida' end;
 return jsonb_build_object(
   'fecha_contratacion',p_fecha_contratacion,'meses_por_paquete',p_meses,
   'precio_paquete_centavos',p_importe_centavos,'ciclos_liquidados',p_ciclos_liquidados,
   'cobertura_pagada_hasta',v_hasta,'estado',v_estado,
   'proximo_cobro',case when p_renovacion_activa then v_proximo end,
   'importe_proximo_centavos',case when p_renovacion_activa then p_importe_centavos end,
   'fin_cobertura_al_liquidar_proximo',case when p_renovacion_activa then v_fin_proximo end,
   'exigible_hoy_centavos',case when p_renovacion_activa and p_hoy>=v_proximo then p_importe_centavos else 0 end);
end $function$;
revoke all on function goxion_motor.cotizar_calendario_prepago_v1(date, integer, bigint, integer, date, boolean) from public,anon,authenticated,service_role;
grant execute on function goxion_motor.cotizar_calendario_prepago_v1(date, integer, bigint, integer, date, boolean) to service_role;

CREATE OR REPLACE FUNCTION goxion_motor.cotizar_prepago_adquisicion_v1(p_cliente_id uuid, p_adquisicion_id uuid, p_hoy date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare
 a public.promocion_adquisiciones%rowtype;
 b goxion_motor.obligaciones_v1%rowtype;
 op goxion_motor.operaciones_contables_v1%rowtype;
 inicio date; vence date; mes date; precio bigint; meses integer;
 pagados integer:=0; saldo bigint; pendiente bigint:=null; n integer; k integer;
 r jsonb; activo boolean;
begin
 if p_cliente_id is null or p_adquisicion_id is null or p_hoy is null
 or not isfinite(p_hoy) then raise exception 'PREPAGO_DATOS_INVALIDOS';end if;
 select * into a from public.promocion_adquisiciones
 where id=p_adquisicion_id and cliente_id=p_cliente_id;
 if not found or a.condiciones_snapshot->>'modelo_cobro' is distinct from 'prepago_v1'
 or a.mecanica_snapshot not in ('precio_fijo','combo')
 or a.condiciones_snapshot->>'fecha_contratacion' is null
 then raise exception 'PREPAGO_ADQUISICION_NO_CONCILIADA';end if;
 inicio:=(a.condiciones_snapshot->>'fecha_contratacion')::date;
 meses:=a.periodos_totales;
 precio:=(a.total_promocional_snapshot*100)::bigint;
 if not isfinite(inicio) or meses not between 1 and 24 or precio<=0
 or a.total_promocional_snapshot*100<>precio
 then raise exception 'PREPAGO_DATOS_INVALIDOS';end if;
 activo:=a.estado='activa';
 -- No confiar en periodos_consumidos, una fecha guardada ni el indicador
 -- liquidado por sí solos. Conciliar cada cargo con operaciones aprobadas.
 -- Cargos consecutivos, máximo uno abierto. Cualquier brecha o excedente
 -- se remite a conciliación; nunca se cobra el siguiente por inferencia.
 for b in select * from goxion_motor.obligaciones_v1
  where cliente_id=p_cliente_id and origen_tipo='prepago' and origen_id=a.id
  order by periodo
 loop
  vence:=(inicio+make_interval(months=>pagados*meses))::date;
  mes:=date_trunc('month',vence::timestamp)::date;
  if pendiente is not null or b.periodo<>mes or b.fecha_vencimiento<>vence
     or b.base_centavos<>precio or b.descuento_centavos<>0 or b.mora_centavos<>0
  then raise exception 'PREPAGO_CARTERA_REQUIERE_CONCILIACION';end if;
  saldo:=precio;
  select count(*) into n from goxion_motor.operaciones_contables_v1
   where cliente_id=p_cliente_id and periodo=b.periodo
    and origen_tipo='prepago' and origen_id=a.id;
  -- Orden inequívoco por saldo anterior, no por fecha de captura o UUID.
  -- Si existe una bifurcación, operación posterior o resultado inconsistente,
  -- no se declara cobertura. Cada operación debe reducir saldo.
  for op in select * from goxion_motor.operaciones_contables_v1
    where cliente_id=p_cliente_id and periodo=b.periodo
     and origen_tipo='prepago' and origen_id=a.id
    order by saldo_esperado_centavos desc, operation_id
  loop
   if op.fecha_snapshot<inicio or op.fecha_snapshot>p_hoy
    or op.saldo_esperado_centavos<>saldo
    or op.monto_centavos<=0 or op.monto_centavos>saldo
    or op.saldo_resultante_centavos<>saldo-op.monto_centavos
    or op.respuesta->>'ok' is distinct from 'true'
    or op.respuesta->>'contabilidad_real_actualizada' is distinct from 'true'
    or op.respuesta->>'solo_qa' is distinct from 'false'
   then raise exception 'PREPAGO_OPERACIONES_REQUIEREN_CONCILIACION';end if;
   saldo:=op.saldo_resultante_centavos;
  end loop;
  if b.saldo_pendiente_centavos<>saldo or b.liquidado is distinct from (saldo=0)
   or (saldo=0 and n=0)
  then raise exception 'PREPAGO_CARTERA_REQUIERE_CONCILIACION';end if;
  if saldo=0 then pagados:=pagados+1; else pendiente:=saldo;end if;
 end loop;
 r:=goxion_motor.cotizar_calendario_prepago_v1(inicio,meses,precio,pagados,p_hoy,activo);
 -- Una cancelación no borra cobertura confirmada. Un cargo previo abierto
 -- exige conciliación antes de cancelar su deuda; no lo ocultamos como $0.
 if not activo and pendiente is not null then
  raise exception 'PREPAGO_CANCELACION_SALDO_PENDIENTE';end if;
 return r||jsonb_build_object(
 'adquisicion_id',a.id,'cliente_id',p_cliente_id,
 'saldo_cargo_centavos',pendiente,
 'exigible_hoy_centavos',case when activo and p_hoy>=(r->>'proximo_cobro')::date
  then coalesce(pendiente,precio) else 0 end,
 'fuente','operaciones_contables_v1',
 'listo_para_acreditar',false); -- el escritor aún no está integrado
end $function$;
revoke all on function goxion_motor.cotizar_prepago_adquisicion_v1(uuid, uuid, date) from public,anon,authenticated,service_role;
grant execute on function goxion_motor.cotizar_prepago_adquisicion_v1(uuid, uuid, date) to service_role;

CREATE OR REPLACE FUNCTION goxion_motor.aprobar_prepago_cartera_v1(p_cliente_id uuid, p_periodo date, p_adquisicion_id uuid, p_operation_id uuid, p_monto_centavos bigint, p_saldo_esperado_centavos bigint, p_fecha_pago date, p_puntual boolean, p_nota text, p_actor text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
 c public.clientes%rowtype;
 op goxion_motor.operaciones_contables_v1%rowtype;
 q jsonb; r jsonb; saldo bigint; vence date; precio bigint;
 hoy date:=(now() at time zone 'America/Mexico_City')::date;
begin
 if p_cliente_id is null or p_periodo is null or p_adquisicion_id is null or p_operation_id is null
 or p_monto_centavos is null or p_monto_centavos<=0 or p_saldo_esperado_centavos is null
 or p_monto_centavos>p_saldo_esperado_centavos or p_fecha_pago is null or not isfinite(p_fecha_pago)
 or p_puntual is null or p_actor is distinct from 'admin:prepago-v1'
 or length(coalesce(p_nota,'')) not between 8 and 240
 or current_setting('goxion.prepago_atestacion',true) is distinct from
    p_cliente_id::text||'|'||p_adquisicion_id::text||'|'||p_operation_id::text||'|'||p_fecha_pago::text
 then raise exception 'PREPAGO_ACREDITACION_NO_ATESTADA';end if;
 select * into c from public.clientes where id=p_cliente_id for update;
 if not found then raise exception 'FIN_CLIENTE_NO_HABILITADO';end if;
 select * into op from goxion_motor.operaciones_contables_v1 where operation_id=p_operation_id;
 if found then
  if op.cliente_id is distinct from p_cliente_id or op.periodo is distinct from p_periodo
  or op.origen_tipo is distinct from 'prepago' or op.origen_id is distinct from p_adquisicion_id
  or op.monto_centavos is distinct from p_monto_centavos
  or op.saldo_esperado_centavos is distinct from p_saldo_esperado_centavos
  or op.fecha_snapshot is distinct from p_fecha_pago or op.puntual is distinct from p_puntual
  or op.nota is distinct from p_nota or op.actor is distinct from p_actor
  then raise exception 'MOTOR_V1_OPERATION_ID_REUTILIZADA';end if;
  return op.respuesta||jsonb_build_object('repetida',true);
 end if;
 if c.estado='suspendido' or coalesce(c.pago_en_revision,false)
 or exists(select 1 from public.goxion_b2_comprobantes where cliente_id=p_cliente_id and estado='reportado')
 or coalesce((public.goxion_legal_estado_acceso(p_cliente_id)->>'bloquea_operaciones')::boolean,false)
 then raise exception 'FIN_CLIENTE_NO_HABILITADO';end if;
 if p_fecha_pago>hoy then raise exception 'FIN_FECHA_PAGO_INVALIDA';end if;
 if exists(select 1 from public.pagos_parciales where operation_id=p_operation_id)
 or exists(select 1 from public.goxion_aprobaciones_pago_operaciones where operation_id=p_operation_id)
 or exists(select 1 from public.goxion_b2_abonos_aprobados where operation_id=p_operation_id)
 then raise exception 'MOTOR_V1_OPERATION_ID_YA_USADA_EN_LEGADO';end if;
 perform 1 from public.promocion_adquisiciones where cliente_id=p_cliente_id and id=p_adquisicion_id for update;
 q:=goxion_motor.cotizar_prepago_adquisicion_v1(p_cliente_id,p_adquisicion_id,p_fecha_pago);
 vence:=(q->>'proximo_cobro')::date;
 precio:=(q->>'precio_paquete_centavos')::bigint;
 saldo:=(q->>'exigible_hoy_centavos')::bigint;
 -- La mora de paquetes y anticipos aún no están certificados. No
 -- aceptarlos a cero automáticamente, ni inventar un recargo.
 if vence is null or p_fecha_pago<vence or p_puntual is distinct from (p_fecha_pago<=vence) then raise exception 'PREPAGO_FECHA_REQUIERE_CONCILIACION';end if;
 if p_periodo is distinct from date_trunc('month',vence::timestamp)::date
 or saldo<=0 or saldo is distinct from p_saldo_esperado_centavos
 then raise exception 'FIN_SALDO_O_PERIODO_DESACTUALIZADO';end if;
 -- Una obligación, una identidad. No construye ni adelanta el próximo cargo.
 insert into goxion_motor.obligaciones_v1(cliente_id,periodo,origen_tipo,origen_id,fecha_vencimiento,
  base_centavos,descuento_centavos,mora_centavos,saldo_pendiente_centavos,liquidado,fecha_snapshot)
 values(p_cliente_id,p_periodo,'prepago',p_adquisicion_id,vence,precio,0,0,precio,false,p_fecha_pago)
 on conflict(cliente_id,periodo,origen_tipo,origen_id) do nothing;
 update goxion_motor.obligaciones_v1
 set saldo_pendiente_centavos=saldo-p_monto_centavos,liquidado=(saldo=p_monto_centavos),
 fecha_snapshot=p_fecha_pago,actualizado_en=now()
 where cliente_id=p_cliente_id and periodo=p_periodo and origen_tipo='prepago'
 and origen_id=p_adquisicion_id and saldo_pendiente_centavos=saldo and not liquidado;
 if not found then raise exception 'MOTOR_V1_LEDGER_DESACTUALIZADO';end if;
 r:=jsonb_build_object('ok',true,'repetida',false,'operation_id',p_operation_id,'cliente_id',p_cliente_id,
  'origen_tipo','prepago','origen_id',p_adquisicion_id,'periodo',p_periodo,'monto_centavos',p_monto_centavos,
  'saldo_restante_centavos',saldo-p_monto_centavos,'contabilidad_real_actualizada',true,'solo_qa',false,
  'mora_centavos',0,'fecha_pago',p_fecha_pago);
 insert into goxion_motor.operaciones_contables_v1(operation_id,cliente_id,periodo,origen_tipo,origen_id,
 monto_centavos,saldo_esperado_centavos,saldo_resultante_centavos,fecha_snapshot,puntual,nota,actor,respuesta)
 values(p_operation_id,p_cliente_id,p_periodo,'prepago',p_adquisicion_id,p_monto_centavos,saldo,
 saldo-p_monto_centavos,p_fecha_pago,p_puntual,p_nota,p_actor,r);
 -- Reconciliar el saldo y la cobertura después de acreditar, en la misma
 -- transacción. Se suma sólo un paquete si quedó íntegramente liquidado.
 q:=goxion_motor.cotizar_prepago_adquisicion_v1(p_cliente_id,p_adquisicion_id,p_fecha_pago);
 r:=r||jsonb_build_object('cobertura_pagada_hasta',q->'cobertura_pagada_hasta',
  'proximo_cobro',q->'proximo_cobro','ciclos_liquidados',q->'ciclos_liquidados');
 update goxion_motor.operaciones_contables_v1 set respuesta=r where operation_id=p_operation_id;
 return r;
end $function$;
revoke all on function goxion_motor.aprobar_prepago_cartera_v1(uuid, date, uuid, uuid, bigint, bigint, date, boolean, text, text) from public,anon,authenticated,service_role;
grant execute on function goxion_motor.aprobar_prepago_cartera_v1(uuid, date, uuid, uuid, bigint, bigint, date, boolean, text, text) to service_role;

CREATE OR REPLACE FUNCTION goxion_motor.admin_adquirir_prepago_v1(p_cliente_id uuid, p_promocion_id uuid, p_fecha date, p_revision integer, p_operation_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare a public.promocion_adquisiciones%rowtype; p public.promociones_catalogo%rowtype;
 r jsonb; hoy date:=(now() at time zone 'America/Mexico_City')::date;
begin
 if not goxion_motor.prepago_habilitado_v1() then raise exception 'PREPAGO_ACTIVACION_PENDIENTE';end if;
 if p_cliente_id is null or p_promocion_id is null or p_fecha is null or not isfinite(p_fecha)
 or p_fecha>hoy or p_revision is null or p_operation_id is null then raise exception 'PREPAGO_DATOS_INVALIDOS';end if;
 perform 1 from public.clientes where id=p_cliente_id for update;
 if not found then raise exception 'FIN_CLIENTE_NO_HABILITADO';end if;
 select * into a from public.promocion_adquisiciones where operation_id=p_operation_id;
 if found then
  if a.cliente_id is distinct from p_cliente_id or a.promocion_id is distinct from p_promocion_id
  or a.promocion_revision_snapshot is distinct from p_revision
  or a.condiciones_snapshot->>'modelo_cobro' is distinct from 'prepago_v1'
  or a.condiciones_snapshot->>'fecha_contratacion' is distinct from p_fecha::text
  then raise exception 'FIN_CLAVE_REUTILIZADA';end if;
  return jsonb_build_object('ok',true,'repetida',true,'adquisicion_id',a.id,'precio_paquete_centavos',(a.total_promocional_snapshot*100)::bigint);
 end if;
 -- Restriction of the isolated experiment, NOT a new Admin rule.

 if exists(select 1 from public.clientes where id=p_cliente_id and estado='suspendido')
 or (public.goxion_legal_estado_acceso(p_cliente_id)->>'bloquea_operaciones')::boolean is true then raise exception 'FIN_CLIENTE_NO_HABILITADO';end if;
 select * into p from public.promociones_catalogo where id=p_promocion_id for share;
 if not found or p.revision is distinct from p_revision
 or p.mecanica not in ('precio_fijo','combo') or p.duracion_tipo<>'periodos'
 or p.duracion_periodos not between 1 and 24 or p.precio_promocional<=0
 then raise exception 'PREPAGO_OFERTA_DESACTUALIZADA';end if;
 perform set_config('goxion.prepago_adquisicion',p_cliente_id::text||'|'||p_promocion_id::text||'|'||p_operation_id::text||'|'||p_fecha::text,true);
 r:=public.goxion_adquirir_promocion(p_cliente_id,p_promocion_id,p_fecha,p_operation_id,'admin:prepago-qa-v1');
 perform set_config('goxion.prepago_adquisicion','',true);
 return r||jsonb_build_object('ok',true,'repetida',false,'precio_paquete_centavos',(p.precio_promocional*100)::bigint);
end $function$;
revoke all on function goxion_motor.admin_adquirir_prepago_v1(uuid, uuid, date, integer, uuid) from public,anon,authenticated,service_role;
grant execute on function goxion_motor.admin_adquirir_prepago_v1(uuid, uuid, date, integer, uuid) to service_role;

CREATE OR REPLACE FUNCTION goxion_motor.cotizar_prepagos_admin_v1(p_cliente uuid, p_fecha date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare a record; q jsonb; v jsonb:='[]'::jsonb; vence date; saldo bigint;
begin
 for a in select id,nombre_snapshot,periodos_totales,condiciones_snapshot
 from public.promocion_adquisiciones
 where cliente_id=p_cliente and estado='activa'
 and condiciones_snapshot->>'modelo_cobro'='prepago_v1'
 order by id loop
  if (a.condiciones_snapshot->>'fecha_contratacion')::date>p_fecha then continue;end if;
  q:=goxion_motor.cotizar_prepago_adquisicion_v1(p_cliente,a.id,p_fecha);
  vence:=(q->>'proximo_cobro')::date; saldo:=(q->>'exigible_hoy_centavos')::bigint;
  if vence is not null and saldo>0 then
   v:=v||jsonb_build_array(jsonb_build_object(
    'origen_tipo','prepago','origen_id',a.id,'periodo',date_trunc('month',vence::timestamp)::date,
    'nombre',a.nombre_snapshot||' · paquete de '||a.periodos_totales||' mes(es)',
    'vencimiento',vence,'base_centavos',(q->>'precio_paquete_centavos')::bigint,
    'saldo_pendiente_centavos',saldo,'mora_centavos',0,'descuento_centavos',0,'liquidado',false,
    'admite_abono',true,'admite_decision_mora',false,'cobertura_pagada_hasta',q->'cobertura_pagada_hasta'));
  end if;
 end loop;
 return v;
end $function$;
revoke all on function goxion_motor.cotizar_prepagos_admin_v1(uuid, date) from public,anon,authenticated,service_role;
grant execute on function goxion_motor.cotizar_prepagos_admin_v1(uuid, date) to service_role;

CREATE OR REPLACE FUNCTION goxion_motor.anexar_prepagos_estado_v1(p_cliente uuid, p_hoy date, p_base jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare a record; q jsonb; filas jsonb:='[]'; ids jsonb; total bigint:=0; pens bigint; i bigint;
begin
 if p_base->>'ok' is distinct from 'true' then return p_base;end if;
 for a in select id,nombre_snapshot,condiciones_snapshot
 from public.promocion_adquisiciones where cliente_id=p_cliente and estado='activa'
  and condiciones_snapshot->>'modelo_cobro'='prepago_v1' order by id loop
  q:=goxion_motor.cotizar_prepago_adquisicion_v1(p_cliente,a.id,p_hoy);
  select coalesce(jsonb_agg(cliente_servicio_id order by cliente_servicio_id),'[]') into ids
  from public.promocion_adquisicion_items where adquisicion_id=a.id and activo;
  pens:=coalesce((q->>'exigible_hoy_centavos')::bigint,0);total:=total+pens;
  filas:=filas||jsonb_build_array(q||jsonb_build_object('nombre',a.nombre_snapshot,'contratos',ids));
 end loop;
 if jsonb_array_length(filas)=0 then return p_base;end if;
 i:=coalesce((p_base->>'total_pendiente_centavos')::bigint,0);
 return p_base||jsonb_build_object('prepagos',filas,'total_prepago_pendiente_centavos',total,
  'total_con_prepagos_centavos',i+total,'total_ordinario_centavos',i);
end $function$;
revoke all on function goxion_motor.anexar_prepagos_estado_v1(uuid, date, jsonb) from public,anon,authenticated,service_role;
grant execute on function goxion_motor.anexar_prepagos_estado_v1(uuid, date, jsonb) to service_role;

CREATE OR REPLACE FUNCTION goxion_documentos.corte(p_cliente uuid, p_periodo date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare base jsonb; paquetes bigint; hoy date:=(now() at time zone 'America/Mexico_City')::date;
begin
 base:=goxion_documentos.corte_ordinario(p_cliente,p_periodo);
 if base is null then return null;end if;
 select sum((item->>'saldo_pendiente_centavos')::bigint) into paquetes
 from jsonb_array_elements(goxion_motor.cotizar_prepagos_admin_v1(p_cliente,hoy)) item
 where item->>'periodo'=p_periodo::text;
 if coalesce(paquetes,0)=0 then return base;end if;
 return base||jsonb_build_object('alcance','corte_verificado','fecha',hoy,'saldo_ordinario',base->'saldo',
    'saldo_paquetes',paquetes,'saldo',(base->>'saldo')::bigint+paquetes);
end $function$;
revoke all on function goxion_documentos.corte(uuid, date) from public,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION public.goxion_comprobante_mensual_iniciar_v1(p_cliente uuid, p_hash text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare c public.clientes%rowtype; r public.goxion_comprobantes_mensuales_envios_v1%rowtype; q jsonb; saldo bigint; alcance jsonb;
begin
 if p_cliente is null or p_hash is null or p_hash !~ '^[0-9a-f]{64}$' then raise exception 'COMPROBANTE_DATOS_INVALIDOS';end if;
 select * into c from public.clientes where id=p_cliente for update;
 if not found then raise exception 'COMPROBANTE_CLIENTE_INVALIDO';end if;
 -- Recovery on retry after an interrupted server request; do not resend.
 update public.goxion_comprobantes_mensuales_envios_v1
 set estado='incierto',codigo='ENVIO_SIN_CIERRE',actualizado_en=now()
 where cliente_id=p_cliente and estado='enviando' and actualizado_en<now()-interval '5 minutes';
 select * into r from public.goxion_comprobantes_mensuales_envios_v1 where cliente_id=p_cliente and archivo_sha256=p_hash for update;
 if found then
   if r.estado='confirmado' then
     if r.periodo is distinct from c.periodo_pendiente then raise exception 'COMPROBANTE_PERIODO_CAMBIO';end if;
     return jsonb_build_object('ok',true,'repetido',true,'estado',r.estado,'id',r.id,'periodo',r.periodo,'monto_centavos',r.monto_esperado_centavos);
   end if;
   if r.estado in ('enviando','incierto') then return jsonb_build_object('ok',false,'codigo','COMPROBANTE_ENTREGA_POR_CONCILIAR','id',r.id);end if;
   if r.periodo is distinct from c.periodo_pendiente then raise exception 'COMPROBANTE_PERIODO_CAMBIO';end if;
 end if;
 if c.periodo_pendiente is null or c.estado='suspendido' then raise exception 'COMPROBANTE_CLIENTE_INVALIDO';end if;
 if exists(select 1 from public.goxion_comprobantes_mensuales_envios_v1 e where e.cliente_id=p_cliente and e.estado in ('enviando','incierto')) then
   return jsonb_build_object('ok',false,'codigo','COMPROBANTE_ENTREGA_POR_CONCILIAR');
 end if;
 if goxion_motor.reporte_mixto_activo_v1(p_cliente) is not null then return jsonb_build_object('ok',false,'codigo','COMPROBANTE_EN_REVISION');end if;
 if c.pago_en_revision and exists(select 1 from public.goxion_comprobantes_mensuales_envios_v1 e where e.cliente_id=p_cliente and e.periodo=c.periodo_pendiente and e.estado='confirmado') then
   return jsonb_build_object('ok',false,'codigo','COMPROBANTE_EN_REVISION');
 end if;
 q:=public.goxion_hibrido_contrato_unico_v1(p_cliente,(now() at time zone 'America/Mexico_City')::date);
 if q->>'ok' is distinct from 'true' or q->>'fuente_saldo' is distinct from 'global_legacy'
 or q->>'publicable' is distinct from 'true' or (q->>'periodo')::date is distinct from c.periodo_pendiente
 or coalesce((q->>'total_prepago_pendiente_centavos')::bigint,0)>0 then raise exception 'COMPROBANTE_SALDO_REQUIERE_CONCILIACION';end if;
 saldo:=(q->>'total_pendiente_centavos')::bigint;
 if saldo is null or saldo<=0 then raise exception 'COMPROBANTE_SALDO_NO_DISPONIBLE';end if;
 -- The legacy path remains for pre-existing review/legal exceptions. Do
 -- not fabricate a scope that Admin cannot quote. New eligible ordinary
 -- reports carry the exact selection and amount of the canonical engine.
 if not coalesce(c.pago_en_revision,false) and not coalesce((public.goxion_legal_estado_acceso(p_cliente)->>'bloquea_operaciones')::boolean,false) then
   begin
    alcance:=public.goxion_cotizar_alcance_comprobante_v1(p_cliente,c.periodo_pendiente,null);
   exception when others then
    if SQLERRM not in ('FIN_SIN_SALDO_COBRABLE','FIN_PERIODO_NO_DISPONIBLE','FIN_COMPROBANTE_EN_REVISION') then raise;end if;
    alcance:=null;
   end;
   if alcance is not null and ((alcance->>'monto_centavos')::bigint is distinct from saldo
      or (alcance->>'prepago_centavos')::bigint is distinct from 0)
    then raise exception 'COMPROBANTE_ALCANCE_NO_CONCILIADO';end if;
 end if;
 if r.id is null then
   insert into public.goxion_comprobantes_mensuales_envios_v1(cliente_id,periodo,monto_esperado_centavos,archivo_sha256,estado,alcance_snapshot)
   values(p_cliente,c.periodo_pendiente,saldo,p_hash,'enviando',alcance) returning * into r;
 else
   update public.goxion_comprobantes_mensuales_envios_v1 set estado='enviando',monto_esperado_centavos=saldo,codigo=null,alcance_snapshot=alcance,actualizado_en=now() where id=r.id returning * into r;
 end if;
 return jsonb_build_object('ok',true,'repetido',false,'id',r.id,'periodo',r.periodo,'monto_centavos',r.monto_esperado_centavos);
end $function$;
revoke all on function public.goxion_comprobante_mensual_iniciar_v1(uuid, text) from public,anon,authenticated,service_role;
grant execute on function public.goxion_comprobante_mensual_iniciar_v1(uuid, text) to service_role;

CREATE OR REPLACE FUNCTION public.goxion_comprobante_mensual_resolver_v1(p_cliente uuid, p_id uuid, p_estado text, p_ref text, p_codigo text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare c public.clientes%rowtype; r public.goxion_comprobantes_mensuales_envios_v1%rowtype; vigente boolean;
begin
 if p_estado is null or p_estado not in ('confirmado','rechazado','incierto') then raise exception 'COMPROBANTE_ESTADO_INVALIDO';end if;
 select * into c from public.clientes where id=p_cliente for update;
 if not found then raise exception 'COMPROBANTE_CLIENTE_INVALIDO';end if;
 select * into r from public.goxion_comprobantes_mensuales_envios_v1 where id=p_id and cliente_id=p_cliente for update;
 if not found then raise exception 'COMPROBANTE_ENVIO_INVALIDO';end if;
 if r.estado='confirmado' then return jsonb_build_object('ok',true,'repetido',true,'id',r.id);end if;
 if r.estado not in ('enviando','incierto') then raise exception 'COMPROBANTE_ENVIO_INVALIDO';end if;
 if p_estado='confirmado' and coalesce(p_ref,'') !~ '^[0-9]{10,25}$' then raise exception 'COMPROBANTE_CONFIRMACION_INVALIDA';end if;
 update public.goxion_comprobantes_mensuales_envios_v1 set estado=p_estado,referencia_externa=case when p_estado='confirmado' then p_ref else null end,codigo=left(p_codigo,100),actualizado_en=now() where id=r.id;
 if p_estado='confirmado' then
   vigente:=(c.periodo_pendiente=r.periodo or
       (coalesce((r.alcance_snapshot->>'ordinario_centavos')::bigint,0)=0 and coalesce((r.alcance_snapshot->>'prepago_centavos')::bigint,0)>0))
       and c.estado<>'suspendido';
   if vigente then
     update public.clientes set pago_en_revision=true,pago_revision_estado='revision',pago_revision_mensaje=null,pago_revision_monto_faltante=0,pago_revision_updated_at=now() where id=c.id;
     -- Misma indexación y normalización que registrarTipo PAGO de mi-espacio.
     insert into public.cliente_misiones_progreso(cliente_id,misiones_version,mision_index,tipo,mision_key,origen)
     select c.id,greatest(1,coalesce(g.misiones_version,1)),l.idx::integer-1,'PAGO',regexp_replace(l.linea,'\s+',' ','g'),'pago_reportado'
     from public.gamificacion g cross join lateral (
       select trim(linea) linea,row_number() over(order by ord) idx
       from regexp_split_to_table(coalesce(g.tareas,''),E'\n') with ordinality t(linea,ord) where trim(linea)<>''
     ) l where g.cliente_id=c.id and g.misiones_activas and upper(trim(substring(l.linea from '\[([^\]]+)\]\s*$')))='PAGO'
     on conflict(cliente_id,misiones_version,mision_index) do nothing;
   end if;
   insert into public.notificaciones_admin(cliente_id,cliente_nombre,tipo,titulo,mensaje,referencia,leida)
   values(c.id,c.nombre,'pago_revision',case when coalesce((r.alcance_snapshot->>'prepago_centavos')::bigint,0)>0 then 'Comprobante de paquete recibido' else 'Comprobante recibido' end,
   'Comprobante del periodo '||r.periodo::text||', importe esperado $'||(r.monto_esperado_centavos::numeric/100)::text||' MXN.'||
   case when vigente then ' Requiere revisión.' else ' El periodo cambió durante el envío; requiere conciliación.' end,
   r.id::text,false);
 end if;
 return jsonb_build_object('ok',p_estado='confirmado','id',r.id,'estado',p_estado);
end $function$;
revoke all on function public.goxion_comprobante_mensual_resolver_v1(uuid, uuid, text, text, text) from public,anon,authenticated,service_role;
grant execute on function public.goxion_comprobante_mensual_resolver_v1(uuid, uuid, text, text, text) to service_role;

CREATE OR REPLACE FUNCTION public.goxion_cotizar_alcance_comprobante_v1(p_cliente uuid, p_periodo date, p_seleccion jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare q jsonb; items jsonb; seleccion jsonb; total bigint; ordinario bigint; paquetes bigint;
 hoy date:=(now() at time zone 'America/Mexico_City')::date; n integer;
begin
 if p_cliente is null or p_periodo is null or not isfinite(p_periodo)
 or p_periodo<>date_trunc('month',p_periodo)::date then raise exception 'COMPROBANTE_ALCANCE_INVALIDO';end if;
 if p_seleccion is not null then
  if jsonb_typeof(p_seleccion) is distinct from 'array' then raise exception 'COMPROBANTE_ALCANCE_INVALIDO';end if;
  n:=jsonb_array_length(p_seleccion);
  if n not between 1 and 100 or exists(
   select 1 from jsonb_array_elements(p_seleccion) x where jsonb_typeof(x) is distinct from 'object'
   or coalesce(x->>'origen_tipo','') not in ('mensual','acceso','prepago')
   or coalesce(x->>'origen_id','') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
  ) or (select count(distinct (x->>'origen_tipo',x->>'origen_id')) from jsonb_array_elements(p_seleccion) x)<>n
  then raise exception 'COMPROBANTE_ALCANCE_INVALIDO';end if;
 end if;
 q:=public.goxion_admin_cotizar_pago_externo_seleccion_v1(p_cliente,hoy,p_periodo);
 if q->>'ok' is distinct from 'true' or q->>'cobrable' is distinct from 'true'
 or (q->>'periodo')::date is distinct from p_periodo or jsonb_typeof(q->'obligaciones') is distinct from 'array'
 then raise exception 'COMPROBANTE_ALCANCE_NO_CONCILIADO';end if;
 -- Same current quote as Admin. Monthly advance remains a permissible
 -- ordinary selection; B2 future dates are never included implicitly.
 select coalesce(jsonb_agg(x order by x->>'origen_tipo',x->>'origen_id'),'[]'::jsonb) into items
 from jsonb_array_elements(q->'obligaciones') x
 where x->>'liquidado'='false' and (x->>'saldo_pendiente_centavos')::bigint>0
 and x->>'origen_tipo' in ('mensual','acceso','prepago')
 and (p_seleccion is not null or x->>'origen_tipo'='mensual' or (x->>'vencimiento')::date<=hoy)
 and (p_seleccion is null or exists(select 1 from jsonb_array_elements(p_seleccion) s
 where s->>'origen_tipo'=x->>'origen_tipo' and s->>'origen_id'=x->>'origen_id'));
 if jsonb_array_length(items)=0 or (p_seleccion is not null and jsonb_array_length(items)<>n)
 then raise exception 'COMPROBANTE_ALCANCE_NO_DISPONIBLE';end if;
 if (select count(distinct (x->>'origen_tipo',x->>'origen_id')) from jsonb_array_elements(items) x)<>jsonb_array_length(items)
 then raise exception 'COMPROBANTE_ALCANCE_NO_CONCILIADO';end if;
 select jsonb_agg(jsonb_build_object('origen_tipo',x->>'origen_tipo','origen_id',x->>'origen_id',
   'saldo_esperado_centavos',(x->>'saldo_pendiente_centavos')::bigint,
   'monto_centavos',(x->>'saldo_pendiente_centavos')::bigint)
   order by x->>'origen_tipo',x->>'origen_id'),
   sum((x->>'saldo_pendiente_centavos')::bigint),
   coalesce(sum((x->>'saldo_pendiente_centavos')::bigint) filter(where x->>'origen_tipo'<>'prepago'),0),
   coalesce(sum((x->>'saldo_pendiente_centavos')::bigint) filter(where x->>'origen_tipo'='prepago'),0)
 into seleccion,total,ordinario,paquetes from jsonb_array_elements(items) x;
 if total is null or total<=0 or total>1000000000 or total<>ordinario+paquetes
 then raise exception 'COMPROBANTE_ALCANCE_NO_CONCILIADO';end if;
 return jsonb_build_object('ok',true,'cliente_id',p_cliente,'periodo',p_periodo,'fecha_cotizacion',hoy,
   'modo',q->>'modo','obligaciones',items,'asignaciones',seleccion,'monto_centavos',total,
   'ordinario_centavos',ordinario,'prepago_centavos',paquetes,
   'alcance_version','comprobante-alcance-v1','solo_cotizacion',true);
end $function$;
revoke all on function public.goxion_cotizar_alcance_comprobante_v1(uuid, date, jsonb) from public,anon,authenticated,service_role;
grant execute on function public.goxion_cotizar_alcance_comprobante_v1(uuid, date, jsonb) to service_role;

CREATE OR REPLACE FUNCTION goxion_motor.avisar_comprobante_incierto_v1()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
 if new.estado='incierto' and old.estado is distinct from new.estado then
  insert into public.notificaciones_admin(cliente_id,cliente_nombre,tipo,titulo,mensaje,referencia,leida)
  select c.id,c.nombre,'soporte','Comprobante por conciliar',
    'No se confirmó la entrega del comprobante del periodo '||new.periodo::text||
    '. Verifica la recepción antes de solicitar otro envío. No se ha acreditado un pago por este aviso.',
    new.id::text,false from public.clientes c where c.id=new.cliente_id
  and not exists(select 1 from public.notificaciones_admin n
   where n.cliente_id=c.id and n.referencia=new.id::text and n.titulo='Comprobante por conciliar');
 end if;
 return new;
end $function$;
revoke all on function goxion_motor.avisar_comprobante_incierto_v1() from public,anon,authenticated,service_role;
grant execute on function goxion_motor.avisar_comprobante_incierto_v1() to service_role;

CREATE OR REPLACE FUNCTION public.goxion_comprobante_mensual_iniciar_mixto_v1(p_cliente uuid, p_hash text, p_periodo date, p_seleccion jsonb, p_monto_centavos bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare c public.clientes%rowtype; r public.goxion_comprobantes_mensuales_envios_v1%rowtype; q jsonb; h jsonb; ids jsonb; prev_ids jsonb;
begin
 if not goxion_motor.prepago_habilitado_v1() then raise exception 'PREPAGO_ACTIVACION_PENDIENTE';end if;
 if p_cliente is null or p_hash is null or p_hash !~ '^[0-9a-f]{64}$'
 or p_periodo is null or not isfinite(p_periodo) or p_periodo<>date_trunc('month',p_periodo)::date
 or p_monto_centavos is null or p_monto_centavos not between 1 and 1000000000
 or jsonb_typeof(p_seleccion) is distinct from 'array' then raise exception 'COMPROBANTE_ALCANCE_INVALIDO';end if;
 if jsonb_array_length(p_seleccion) not between 1 and 100
 or exists(select 1 from jsonb_array_elements(p_seleccion) x where jsonb_typeof(x) is distinct from 'object'
  or coalesce(x->>'origen_tipo','') not in ('mensual','prepago')
  or coalesce(x->>'origen_id','') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')
 or (select count(distinct (x->>'origen_tipo',x->>'origen_id')) from jsonb_array_elements(p_seleccion) x)<>jsonb_array_length(p_seleccion)
 then raise exception 'COMPROBANTE_ALCANCE_INVALIDO';end if;
 select jsonb_agg(jsonb_build_object('origen_tipo',x->>'origen_tipo','origen_id',x->>'origen_id') order by x->>'origen_tipo',x->>'origen_id')
 into ids from jsonb_array_elements(p_seleccion) x;
 select * into c from public.clientes where id=p_cliente for update;
 if not found or c.estado='suspendido' then raise exception 'COMPROBANTE_CLIENTE_INVALIDO';end if;
 update public.goxion_comprobantes_mensuales_envios_v1 set estado='incierto',codigo='ENVIO_SIN_CIERRE',actualizado_en=now()
 where cliente_id=p_cliente and estado='enviando' and actualizado_en<now()-interval '5 minutes';
 select * into r from public.goxion_comprobantes_mensuales_envios_v1 where cliente_id=p_cliente and archivo_sha256=p_hash for update;
 if found then
   select jsonb_agg(jsonb_build_object('origen_tipo',x->>'origen_tipo','origen_id',x->>'origen_id') order by x->>'origen_tipo',x->>'origen_id')
   into prev_ids from jsonb_array_elements(r.alcance_snapshot->'asignaciones') x;
   if r.periodo is distinct from p_periodo or r.monto_esperado_centavos is distinct from p_monto_centavos
   or coalesce((r.alcance_snapshot->>'prepago_centavos')::bigint,0)<=0 or ids is distinct from prev_ids
   then raise exception 'COMPROBANTE_ALCANCE_CAMBIO';end if;
   if r.estado='confirmado' then
    if r.aprobado_operation_id is not null or c.pago_en_revision is distinct from true
       or c.pago_revision_updated_at is distinct from r.actualizado_en then raise exception 'COMPROBANTE_YA_RESUELTO';end if;
    if c.periodo_pendiente is distinct from p_periodo and coalesce((r.alcance_snapshot->>'ordinario_centavos')::bigint,0)>0 then raise exception 'COMPROBANTE_PERIODO_CAMBIO';end if;
    return jsonb_build_object('ok',true,'repetido',true,'id',r.id,'periodo',r.periodo,'monto_centavos',r.monto_esperado_centavos);
   end if;
   if r.estado in ('enviando','incierto') then return jsonb_build_object('ok',false,'codigo','COMPROBANTE_ENTREGA_POR_CONCILIAR','id',r.id);end if;
 end if;
 if (c.periodo_pendiente is distinct from p_periodo and exists(select 1 from jsonb_array_elements(ids) x where x->>'origen_tipo'<>'prepago'))
 or coalesce(c.pago_en_revision,false) then raise exception 'COMPROBANTE_ALCANCE_NO_DISPONIBLE';end if;
 if exists(select 1 from public.goxion_comprobantes_mensuales_envios_v1 e where e.cliente_id=p_cliente and e.estado in ('enviando','incierto'))
 then return jsonb_build_object('ok',false,'codigo','COMPROBANTE_ENTREGA_POR_CONCILIAR');end if;
 h:=public.goxion_hibrido_contrato_unico_v1(p_cliente,(now() at time zone 'America/Mexico_City')::date);
 if h->>'ok' is distinct from 'true' or h->>'publicable' is distinct from 'true' or h->>'fuente_saldo' is distinct from 'global_legacy'
 then raise exception 'COMPROBANTE_ALCANCE_NO_CONCILIADO';end if;
 q:=public.goxion_cotizar_alcance_comprobante_v1(p_cliente,p_periodo,ids);
 if q->>'modo' not in ('mensual','prepago') or (q->>'monto_centavos')::bigint is distinct from p_monto_centavos
 or coalesce((q->>'prepago_centavos')::bigint,0)<=0 then raise exception 'COMPROBANTE_ALCANCE_CAMBIO';end if;
 if r.id is null then
  insert into public.goxion_comprobantes_mensuales_envios_v1(cliente_id,periodo,monto_esperado_centavos,archivo_sha256,estado,alcance_snapshot)
  values(p_cliente,p_periodo,p_monto_centavos,p_hash,'enviando',q) returning * into r;
 else
  if r.alcance_snapshot->'asignaciones' is distinct from q->'asignaciones' then raise exception 'COMPROBANTE_ALCANCE_CAMBIO';end if;
  update public.goxion_comprobantes_mensuales_envios_v1 set estado='enviando',codigo=null,actualizado_en=now(),alcance_snapshot=q
  where id=r.id returning * into r;
 end if;
 return jsonb_build_object('ok',true,'repetido',false,'id',r.id,'periodo',r.periodo,'monto_centavos',r.monto_esperado_centavos);
end $function$;
revoke all on function public.goxion_comprobante_mensual_iniciar_mixto_v1(uuid, text, date, jsonb, bigint) from public,anon,authenticated,service_role;
grant execute on function public.goxion_comprobante_mensual_iniciar_mixto_v1(uuid, text, date, jsonb, bigint) to service_role;

CREATE OR REPLACE FUNCTION public.goxion_admin_confirmar_entrega_comprobante_v1(p_cliente uuid, p_reporte uuid, p_ref text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare c public.clientes%rowtype; r public.goxion_comprobantes_mensuales_envios_v1%rowtype; res jsonb;
begin
 if p_cliente is null or p_reporte is null or coalesce(p_ref,'') !~ '^[0-9]{10,25}$' then raise exception 'COMPROBANTE_DATOS_INVALIDOS';end if;
 select * into c from public.clientes where id=p_cliente for update;
 if not found then raise exception 'COMPROBANTE_CLIENTE_INVALIDO';end if;
 select * into r from public.goxion_comprobantes_mensuales_envios_v1 where cliente_id=p_cliente and id=p_reporte for update;
 if not found then raise exception 'COMPROBANTE_ENVIO_INVALIDO';end if;
 if r.estado='confirmado' then
   if r.referencia_externa is distinct from p_ref then raise exception 'COMPROBANTE_CONFIRMACION_INVALIDA';end if;
   return jsonb_build_object('ok',true,'repetido',true,'id',r.id,'acreditado',false);
 end if;
 if r.estado not in ('incierto','enviando') or (r.estado='enviando' and r.actualizado_en>now()-interval '5 minutes') then raise exception 'COMPROBANTE_ENVIO_NO_CONCILIABLE';end if;
 if c.pago_en_revision and (c.periodo_pendiente=r.periodo and c.estado<>'suspendido') then raise exception 'COMPROBANTE_OTRA_REVISION_ACTIVA';end if;
 if exists(select 1 from public.goxion_b2_comprobantes where cliente_id=p_cliente and estado='reportado') then raise exception 'COMPROBANTE_OTRA_REVISION_ACTIVA';end if;
 if exists(select 1 from public.goxion_comprobantes_mensuales_envios_v1 where referencia_externa=p_ref and id<>r.id) then raise exception 'COMPROBANTE_CONFIRMACION_INVALIDA';end if;
 res:=public.goxion_comprobante_mensual_resolver_v1(p_cliente,p_reporte,'confirmado',p_ref,null);
 if res->>'ok' is distinct from 'true' then raise exception 'COMPROBANTE_NO_CONFIRMADO';end if;
 update public.notificaciones_admin set leida=true where cliente_id=p_cliente and referencia=r.id::text and titulo='Comprobante por conciliar';
 return res||jsonb_build_object('acreditado',false);
end $function$;
revoke all on function public.goxion_admin_confirmar_entrega_comprobante_v1(uuid, uuid, text) from public,anon,authenticated,service_role;
grant execute on function public.goxion_admin_confirmar_entrega_comprobante_v1(uuid, uuid, text) to service_role;

CREATE OR REPLACE FUNCTION public.goxion_admin_aprobar_comprobante_mensual_mixto_v1(p_cliente uuid, p_reporte uuid, p_operacion uuid, p_monto_centavos bigint, p_fecha_pago date, p_nota text, p_confirmado boolean, p_asignaciones jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare c public.clientes%rowtype; r public.goxion_comprobantes_mensuales_envios_v1%rowtype; res jsonb; nota text; actual jsonb; base jsonb; a jsonb; total bigint; n integer;
begin
 if p_confirmado is distinct from true or p_cliente is null or p_reporte is null or p_operacion is null
 or p_monto_centavos is null or p_monto_centavos not between 1 and 1000000000
 or p_fecha_pago is null or not isfinite(p_fecha_pago) or p_fecha_pago>(now() at time zone 'America/Mexico_City')::date
 or length(btrim(coalesce(p_nota,''))) not between 8 and 190 then raise exception 'COMPROBANTE_APROBACION_INVALIDA';end if;
 nota:='Comprobante '||p_reporte::text||': '||btrim(p_nota);
 select * into c from public.clientes where id=p_cliente for update;
 if not found then raise exception 'COMPROBANTE_CLIENTE_INVALIDO';end if;
 select * into r from public.goxion_comprobantes_mensuales_envios_v1 where id=p_reporte and cliente_id=p_cliente for update;
 if not found then raise exception 'COMPROBANTE_ENVIO_INVALIDO';end if;
 base:=r.alcance_snapshot->'asignaciones';
 if jsonb_typeof(base) is distinct from 'array' or coalesce((r.alcance_snapshot->>'prepago_centavos')::bigint,0)<=0 then raise exception 'COMPROBANTE_APROBACION_REQUIERE_CONCILIACION';end if;
 if p_asignaciones is null then actual:=base;
 else
   if jsonb_typeof(p_asignaciones) is distinct from 'array' then raise exception 'FIN_ASIGNACIONES_INVALIDAS';end if;
   n:=jsonb_array_length(p_asignaciones);
   if n not between 1 and 100 or exists(select 1 from jsonb_array_elements(p_asignaciones) x
     where jsonb_typeof(x) is distinct from 'object' or coalesce(x->>'monto_centavos','') !~ '^[1-9][0-9]{0,9}$'
     or coalesce(x->>'origen_tipo','') not in ('mensual','prepago')
     or coalesce(x->>'origen_id','') !~ '^[0-9a-f-]{36}$')
     or (select count(distinct(x->>'origen_tipo',x->>'origen_id')) from jsonb_array_elements(p_asignaciones) x)<>n
     then raise exception 'FIN_ASIGNACIONES_INVALIDAS';end if;
   select jsonb_agg(jsonb_build_object('origen_tipo',b->>'origen_tipo','origen_id',b->>'origen_id',
     'saldo_esperado_centavos',(b->>'saldo_esperado_centavos')::bigint,'monto_centavos',(x->>'monto_centavos')::bigint)
     order by b->>'origen_tipo',b->>'origen_id') into actual
   from jsonb_array_elements(p_asignaciones) x join jsonb_array_elements(base) b
    on x->>'origen_tipo'=b->>'origen_tipo' and x->>'origen_id'=b->>'origen_id'
   where (x->>'monto_centavos')::bigint<=(b->>'saldo_esperado_centavos')::bigint;
   if actual is null or jsonb_array_length(actual)<>n then raise exception 'FIN_ASIGNACIONES_INVALIDAS';end if;
 end if;
 select sum((x->>'monto_centavos')::bigint) into total from jsonb_array_elements(actual) x;
 if total is distinct from p_monto_centavos or total>r.monto_esperado_centavos then raise exception 'FIN_ASIGNACIONES_INVALIDAS';end if;
 if r.aprobado_operation_id is not null then
   if r.aprobado_operation_id is distinct from p_operacion or (r.resultado_aprobacion->>'monto_centavos')::bigint is distinct from total
   or r.resultado_aprobacion->'asignaciones' is distinct from actual
   or not exists(select 1 from public.goxion_admin_pagos_externos_v1 e where e.operation_id=p_operacion and e.cliente_id=p_cliente and e.fecha_pago=p_fecha_pago and e.evidencia_nota=nota)
   then raise exception 'FIN_CLAVE_REUTILIZADA';end if;
   return r.resultado_aprobacion||jsonb_build_object('repetida',true);
 end if;
 if not goxion_motor.prepago_habilitado_v1() then raise exception 'PREPAGO_ACTIVACION_PENDIENTE';end if;
 if r.estado is distinct from 'confirmado' or r.referencia_externa is null
 or (r.periodo is distinct from c.periodo_pendiente and coalesce((r.alcance_snapshot->>'ordinario_centavos')::bigint,0)>0)
 or c.estado='suspendido' or goxion_motor.reporte_mixto_activo_v1(p_cliente) is distinct from r.id
 or (r.alcance_snapshot->>'monto_centavos')::bigint is distinct from r.monto_esperado_centavos
 or exists(select 1 from public.goxion_b2_comprobantes where cliente_id=p_cliente and estado='reportado')
 then raise exception 'COMPROBANTE_APROBACION_REQUIERE_CONCILIACION';end if;
 if exists(select 1 from public.goxion_admin_pagos_externos_v1 where operation_id=p_operacion) then raise exception 'FIN_CLAVE_REUTILIZADA';end if;
 update public.clientes set pago_en_revision=false where id=p_cliente;
 res:=public.goxion_admin_pago_externo_seleccion_v1(p_cliente,r.periodo,p_fecha_pago,nota,p_operacion,true,actual);
 if res->>'ok' is distinct from 'true' or res->>'repetida' is distinct from 'false'
 or (res->>'monto_centavos')::bigint is distinct from total
 or res->'asignaciones' is distinct from actual then raise exception 'FIN_PAGO_NO_CONCILIADO';end if;
 res:=res||jsonb_build_object('reporte_id',r.id,'saldo_reporte_restante_centavos',r.monto_esperado_centavos-total);
 update public.goxion_comprobantes_mensuales_envios_v1 set aprobado_operation_id=p_operacion,aprobado_en=now(),resultado_aprobacion=res where id=r.id;
 if total<r.monto_esperado_centavos then
   update public.clientes set pago_en_revision=false,pago_revision_estado='incompleto',
    pago_revision_mensaje=btrim(p_nota),pago_revision_monto_faltante=(r.monto_esperado_centavos-total)::numeric/100,pago_revision_updated_at=now() where id=p_cliente;
 elsif coalesce((r.alcance_snapshot->>'ordinario_centavos')::bigint,0)=0 then
   update public.clientes set pago_en_revision=false,pago_revision_estado='aprobado',pago_revision_mensaje=null,pago_revision_monto_faltante=0,pago_revision_updated_at=now() where id=p_cliente;
 end if;
 return res;
end $function$;
revoke all on function public.goxion_admin_aprobar_comprobante_mensual_mixto_v1(uuid, uuid, uuid, bigint, date, text, boolean, jsonb) from public,anon,authenticated,service_role;
grant execute on function public.goxion_admin_aprobar_comprobante_mensual_mixto_v1(uuid, uuid, uuid, bigint, date, text, boolean, jsonb) to service_role;

CREATE OR REPLACE FUNCTION goxion_motor.cotizar_obligaciones_v1(p_cliente_id uuid, p_hoy date DEFAULT ((now() AT TIME ZONE 'America/Mexico_City'::text))::date)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select goxion_motor.cotizar_obligaciones_periodo_v1(p_cliente_id,p_hoy,null);
$function$;
revoke all on function goxion_motor.cotizar_obligaciones_v1(uuid, date) from public,anon,authenticated,service_role;
grant execute on function goxion_motor.cotizar_obligaciones_v1(uuid, date) to service_role;

CREATE OR REPLACE FUNCTION goxion_motor.sincronizar_obligaciones_cliente_v1(p_cliente_id uuid, p_hoy date)
 RETURNS jsonb
 LANGUAGE sql
 SET search_path TO ''
AS $function$
 select goxion_motor.sincronizar_obligaciones_periodo_v1(p_cliente_id,p_hoy,null);
$function$;
revoke all on function goxion_motor.sincronizar_obligaciones_cliente_v1(uuid, date) from public,anon,authenticated,service_role;
grant execute on function goxion_motor.sincronizar_obligaciones_cliente_v1(uuid, date) to service_role;

CREATE OR REPLACE FUNCTION goxion_documentos.movimientos_ordinarios(p_cliente uuid)
 RETURNS TABLE(ref text, periodo date, fecha date, centavos bigint, concepto text, principal bigint, mora bigint)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select 'pago:'||p.id,public.goxion_periodo_pago_canonico(p.periodo),p.fecha,(p.monto*100)::bigint,
    'Pago registrado',null::bigint,null::bigint
  from public.pagos p
  where p.cliente_id=p_cliente and p.estado='pagado' and p.monto>0 and p.monto=round(p.monto,2)
    and p.fecha is not null and public.goxion_periodo_pago_canonico(p.periodo) is not null
    and not exists(select 1 from public.goxion_b2_ciclos c where c.cliente_id=p_cliente and c.periodo=public.goxion_periodo_pago_canonico(p.periodo))
    and not exists(select 1 from public.pagos z where z.cliente_id=p_cliente and z.id<>p.id and z.estado='pagado' and public.goxion_periodo_pago_canonico(z.periodo)=public.goxion_periodo_pago_canonico(p.periodo))
  union all
  select 'parcial:'||p.id,p.periodo,p.fecha_pago,(p.monto_pagado*100)::bigint,
    'Abono registrado',null::bigint,null::bigint
  from public.pagos_parciales p
  where p.cliente_id=p_cliente and p.operation_id is not null and p.estado in ('pendiente','liquidado')
    and p.monto_pagado>0 and p.monto_pagado=round(p.monto_pagado,2) and p.fecha_pago is not null
    and p.saldo_anterior-p.saldo_restante=p.monto_pagado
    and not exists(select 1 from public.goxion_b2_ciclos c where c.cliente_id=p_cliente and c.periodo=p.periodo)
  union all
  select 'b2-reporte:'||r.id,r.periodo,(r.aprobado_en at time zone 'America/Mexico_City')::date,
    sum(a.monto_centavos)::bigint,'Pago acreditado',sum(a.aplicado_principal_centavos)::bigint,sum(a.aplicado_mora_centavos)::bigint
  from public.goxion_b2_comprobantes r
  join public.goxion_b2_comprobante_aplicaciones x on x.reporte_id=r.id
  join public.goxion_b2_abonos_aprobados a on a.operation_id=x.operation_id and a.cargo_id=x.cargo_id and a.cliente_id=r.cliente_id and a.monto_centavos=x.monto_centavos
  join public.goxion_b2_cargos c on c.id=a.cargo_id and c.cliente_id=r.cliente_id and c.periodo=r.periodo
  where r.cliente_id=p_cliente and r.estado='aprobado' and r.aprobado_en is not null and jsonb_typeof(r.resultado->'monto_aprobado_centavos')='number'
    and a.monto_centavos>0 and a.aplicado_principal_centavos+a.aplicado_mora_centavos=a.monto_centavos
  group by r.id,r.periodo,r.aprobado_en,r.resultado
  having sum(a.monto_centavos) = (r.resultado->>'monto_aprobado_centavos')::bigint
    and count(*)=(select count(*) from public.goxion_b2_comprobante_aplicaciones z where z.reporte_id=r.id)
  union all
  select 'b2-abono:'||a.operation_id,c.periodo,a.fecha_aprobacion,a.monto_centavos::bigint,
    'Abono acreditado',a.aplicado_principal_centavos::bigint,a.aplicado_mora_centavos::bigint
  from public.goxion_b2_abonos_aprobados a join public.goxion_b2_cargos c on c.id=a.cargo_id and c.cliente_id=a.cliente_id
  where a.cliente_id=p_cliente and a.fecha_aprobacion is not null and a.monto_centavos>0
    and a.aplicado_principal_centavos+a.aplicado_mora_centavos=a.monto_centavos
    and not exists(select 1 from public.goxion_b2_comprobante_aplicaciones x where x.operation_id=a.operation_id)
$function$;
revoke all on function goxion_documentos.movimientos_ordinarios(uuid) from public,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION public.goxion_b2_periodo_abierto_v1(p_cliente uuid, p_periodo date)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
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
$function$;
revoke all on function public.goxion_b2_periodo_abierto_v1(uuid, date) from public,anon,authenticated,service_role;
grant execute on function public.goxion_b2_periodo_abierto_v1(uuid, date) to service_role;

CREATE OR REPLACE FUNCTION public.goxion_b2_anticipado_sin_beneficios_v1(p_cliente uuid, p_periodo date)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select coalesce((public.goxion_promociones_periodo(p_cliente,p_periodo)->>'total_ahorro')::numeric,0)=0
 and not exists(select 1 from public.descuentos_especiales where cliente_id=p_cliente and activo and monto>0)
 and not exists(select 1 from public.trato_justo_compensaciones where cliente_id=p_cliente and periodo=p_periodo and activo and monto>0)
 and not exists(select 1 from public.beneficios_programados where cliente_id=p_cliente and activo
  and periodo_inicio<=p_periodo and (modo<>'periodos_fijos' or p_periodo<(periodo_inicio+make_interval(months=>periodos_total))::date))
 and not exists(select 1 from public.goxion_b2_atribuciones_comerciales where cliente_id=p_cliente and periodo=p_periodo);
$function$;
revoke all on function public.goxion_b2_anticipado_sin_beneficios_v1(uuid, date) from public,anon,authenticated,service_role;
grant execute on function public.goxion_b2_anticipado_sin_beneficios_v1(uuid, date) to service_role;

CREATE OR REPLACE FUNCTION public.goxion_admin_cotizar_pago_externo_fecha_v1(p_cliente_id uuid, p_fecha_pago date)
 RETURNS jsonb
 LANGUAGE sql
 SET search_path TO ''
AS $function$
 select public.goxion_admin_cotizar_pago_externo_periodo_v1(p_cliente_id,p_fecha_pago,null);
$function$;
revoke all on function public.goxion_admin_cotizar_pago_externo_fecha_v1(uuid, date) from public,anon,authenticated,service_role;
grant execute on function public.goxion_admin_cotizar_pago_externo_fecha_v1(uuid, date) to service_role;

CREATE OR REPLACE FUNCTION public.goxion_admin_cotizar_pago_externo_seleccion_v1(p_cliente_id uuid, p_fecha_pago date)
 RETURNS jsonb
 LANGUAGE sql
 SET search_path TO ''
AS $function$
 select public.goxion_admin_cotizar_pago_externo_seleccion_v1(p_cliente_id,p_fecha_pago,null);
$function$;
revoke all on function public.goxion_admin_cotizar_pago_externo_seleccion_v1(uuid, date) from public,anon,authenticated,service_role;
grant execute on function public.goxion_admin_cotizar_pago_externo_seleccion_v1(uuid, date) to service_role;

CREATE OR REPLACE FUNCTION goxion_motor.es_contrato_prepago_v1(p_contrato uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select exists(select 1 from public.promocion_adquisicion_items i
 join public.promocion_adquisiciones a on a.id=i.adquisicion_id
 where i.cliente_servicio_id=p_contrato
 and a.condiciones_snapshot->>'modelo_cobro'='prepago_v1');
$function$;
revoke all on function goxion_motor.es_contrato_prepago_v1(uuid) from public,anon,authenticated,service_role;
grant execute on function goxion_motor.es_contrato_prepago_v1(uuid) to service_role;

CREATE OR REPLACE FUNCTION public.goxion_admin_adquirir_prepago_v1(p_cliente_id uuid, p_promocion_id uuid, p_fecha_contratacion date, p_operation_id uuid, p_revision integer)
 RETURNS jsonb
 LANGUAGE sql
 SET search_path TO ''
AS $function$
 select goxion_motor.admin_adquirir_prepago_v1(p_cliente_id,p_promocion_id,p_fecha_contratacion,p_revision,p_operation_id)
        ||jsonb_build_object('modelo_cobro','prepago_v1');
$function$;
revoke all on function public.goxion_admin_adquirir_prepago_v1(uuid, uuid, date, uuid, integer) from public,anon,authenticated,service_role;
grant execute on function public.goxion_admin_adquirir_prepago_v1(uuid, uuid, date, uuid, integer) to service_role;

CREATE OR REPLACE FUNCTION goxion_documentos.capturas_paquete(p_cliente uuid)
 RETURNS TABLE(ref text, periodo date, fecha date, centavos bigint, mora bigint, partidas jsonb, refs_ordinarias text[])
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 with capturas as (
   select e.operation_id,e.periodo,e.fecha_pago,e.monto_centavos,e.resultado,
     case when jsonb_typeof(e.resultado->'operaciones')='array' then e.resultado->'operaciones' else '[]'::jsonb end as ops,
     case when jsonb_typeof(e.resultado->'asignaciones')='array' then e.resultado->'asignaciones' else '[]'::jsonb end as asignaciones,
     case when e.resultado->>'mora_centavos' ~ '^[0-9]{1,10}$' then (e.resultado->>'mora_centavos')::bigint end as mora
   from public.goxion_admin_pagos_externos_v1 e
   where e.cliente_id=p_cliente and e.monto_centavos>0
     and e.resultado->'asignaciones' @> '[{"origen_tipo":"prepago"}]'::jsonb
     and e.resultado @> jsonb_build_object('ok',true,'operation_id',e.operation_id,'periodo_pagado',e.periodo,'monto_centavos',e.monto_centavos)
 ), operaciones as (
   select c.*,j.value as op,count(*) over(partition by j.value->>'operation_id') as usos
   from capturas c cross join lateral jsonb_array_elements(c.ops) j
 ), ordinarios as materialized (
   select * from goxion_documentos.movimientos_ordinarios(p_cliente)
 ), lineas as (
   select c.operation_id,c.periodo,c.fecha_pago,c.monto_centavos as total,c.mora,
     jsonb_array_length(c.asignaciones) as cantidad,o.operation_id as aplicacion,o.origen_tipo,o.origen_id,o.monto_centavos,
     h.ref as ref_ordinaria,
     case o.origen_tipo when 'prepago' then case when o.saldo_resultante_centavos=0 then 'Paquete · ' else 'Abono a paquete · ' end||a.nombre_snapshot
       when 'mensual' then case when o.saldo_resultante_centavos=0 then 'Mensualidad' else 'Abono a mensualidad' end
       when 'acceso' then 'Acceso · vence '||b.fecha_vencimiento::text end as concepto
   from operaciones c
   join goxion_motor.operaciones_contables_v1 o on o.cliente_id=p_cliente and o.periodo=c.periodo
     and o.operation_id::text=c.op->>'operation_id' and o.fecha_snapshot=c.fecha_pago
     and c.op @> jsonb_build_object('origen_id',o.origen_id,'monto_centavos',o.monto_centavos)
     and o.respuesta @> jsonb_build_object('ok',true,'solo_qa',false,'contabilidad_real_actualizada',true,
           'operation_id',o.operation_id,'saldo_restante_centavos',o.saldo_resultante_centavos)
     and o.monto_centavos>0 and o.saldo_resultante_centavos=o.saldo_esperado_centavos-o.monto_centavos and o.saldo_resultante_centavos>=0
     and c.asignaciones @> jsonb_build_array(jsonb_build_object('origen_tipo',o.origen_tipo,'origen_id',o.origen_id,
           'monto_centavos',o.monto_centavos,'saldo_esperado_centavos',o.saldo_esperado_centavos))
   left join public.promocion_adquisiciones a on o.origen_tipo='prepago' and a.id=o.origen_id and a.cliente_id=p_cliente
     and a.condiciones_snapshot->>'modelo_cobro'='prepago_v1'
   left join public.goxion_b2_cargos b on o.origen_tipo='acceso' and b.id=o.origen_id and b.cliente_id=p_cliente and b.periodo=c.periodo
   left join public.pagos_parciales p on o.origen_tipo='mensual' and o.saldo_resultante_centavos>0
     and p.cliente_id=p_cliente and p.operation_id=o.operation_id
   left join ordinarios h on h.periodo=c.periodo and h.centavos=o.monto_centavos and
     case when o.origen_tipo='acceso' then h.ref='b2-abono:'||o.operation_id
       when o.origen_tipo='mensual' and o.saldo_resultante_centavos>0 then h.ref='parcial:'||p.id
       when o.origen_tipo='mensual' then h.ref like 'pago:%' and h.fecha=c.fecha_pago and o.origen_id=p_cliente
         and o.respuesta->'acreditacion_original'->>'acreditada_global'='true' else false end
   where c.usos=1 and jsonb_array_length(c.ops)=jsonb_array_length(c.asignaciones)
     and c.mora between 0 and c.monto_centavos
 )
 select 'captura:'||l.operation_id,l.periodo,l.fecha_pago,l.total,l.mora,
   jsonb_agg(jsonb_build_object('tipo',l.origen_tipo,'concepto',l.concepto,'centavos',l.monto_centavos) order by l.origen_tipo,l.origen_id),
   array_agg(l.ref_ordinaria) filter(where l.ref_ordinaria is not null)
 from lineas l
 group by l.operation_id,l.periodo,l.fecha_pago,l.total,l.mora,l.cantidad
 having count(*)=l.cantidad and count(distinct l.aplicacion)=l.cantidad
   and count(distinct (l.origen_tipo,l.origen_id))=l.cantidad and sum(l.monto_centavos)=l.total
   and bool_and(l.concepto is not null and (l.origen_tipo='prepago' or l.ref_ordinaria is not null))
   and bool_or(l.origen_tipo='prepago');
$function$;
revoke all on function goxion_documentos.capturas_paquete(uuid) from public,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION goxion_documentos.movimientos(p_cliente uuid)
 RETURNS TABLE(ref text, periodo date, fecha date, centavos bigint, concepto text, principal bigint, mora bigint)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 with capturas as materialized (select * from goxion_documentos.capturas_paquete(p_cliente))
 select o.* from goxion_documentos.movimientos_ordinarios(p_cliente) o
 where not exists(select 1 from capturas c where o.ref=any(c.refs_ordinarias))
 union all
 select c.ref,c.periodo,c.fecha,c.centavos,
   case when jsonb_array_length(c.partidas)=1 then c.partidas->0->>'concepto' else 'Pago de varios conceptos' end,
   c.centavos-c.mora,c.mora from capturas c;
$function$;
revoke all on function goxion_documentos.movimientos(uuid) from public,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION goxion_motor.prepago_habilitado_v1()
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$ select false $function$;
revoke all on function goxion_motor.prepago_habilitado_v1() from public,anon,authenticated,service_role;
grant execute on function goxion_motor.prepago_habilitado_v1() to service_role;

CREATE OR REPLACE FUNCTION public.goxion_admin_aprobar_comprobante_mensual_mixto_v1(p_cliente uuid, p_reporte uuid, p_operacion uuid, p_monto_centavos bigint, p_fecha_pago date, p_nota text, p_confirmado boolean)
 RETURNS jsonb
 LANGUAGE sql
 SET search_path TO ''
AS $function$
 select public.goxion_admin_aprobar_comprobante_mensual_mixto_v1(p_cliente,p_reporte,p_operacion,p_monto_centavos,p_fecha_pago,p_nota,p_confirmado,null)
$function$;
revoke all on function public.goxion_admin_aprobar_comprobante_mensual_mixto_v1(uuid, uuid, uuid, bigint, date, text, boolean) from public,anon,authenticated,service_role;
grant execute on function public.goxion_admin_aprobar_comprobante_mensual_mixto_v1(uuid, uuid, uuid, bigint, date, text, boolean) to service_role;

CREATE OR REPLACE FUNCTION goxion_motor.reporte_mixto_activo_v1(p_cliente uuid)
 RETURNS uuid
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select e.id from public.goxion_comprobantes_mensuales_envios_v1 e
 join public.clientes c on c.id=e.cliente_id
 where e.cliente_id=p_cliente and e.estado='confirmado' and e.aprobado_operation_id is null
 and c.pago_en_revision and c.pago_revision_estado='revision'
 and c.pago_revision_updated_at=e.actualizado_en
 and coalesce((e.alcance_snapshot->>'prepago_centavos')::bigint,0)>0
 order by e.creado_en desc limit 1
$function$;
revoke all on function goxion_motor.reporte_mixto_activo_v1(uuid) from public,anon,authenticated,service_role;
grant execute on function goxion_motor.reporte_mixto_activo_v1(uuid) to service_role;


create trigger goxion_comprobante_mensual_incierto_v1 after update of estado on public.goxion_comprobantes_mensuales_envios_v1 for each row when (new.estado='incierto' and old.estado is distinct from new.estado) execute function goxion_motor.avisar_comprobante_incierto_v1();
do $qa_postflight$ begin
 if goxion_motor.prepago_habilitado_v1() is distinct from false then raise exception 'QA_GATE_INVALID';end if;
 if has_function_privilege('anon','public.goxion_admin_pago_externo_seleccion_v1(uuid,date,date,text,uuid,boolean,jsonb)','EXECUTE') or has_function_privilege('authenticated','public.goxion_admin_pago_externo_seleccion_v1(uuid,date,date,text,uuid,boolean,jsonb)','EXECUTE') or not has_function_privilege('service_role','public.goxion_admin_pago_externo_seleccion_v1(uuid,date,date,text,uuid,boolean,jsonb)','EXECUTE') then raise exception 'QA_ACL_INVALID';end if;
 if not (select relrowsecurity from pg_class where oid='public.goxion_comprobantes_mensuales_envios_v1'::regclass) then raise exception 'QA_RLS_INVALID';end if;
end $qa_postflight$;
