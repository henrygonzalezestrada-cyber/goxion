-- Single account view over authorized cycles. No new monetary formula.
create or replace function public.goxion_b2_cotizar_cuenta_v1(p_cliente_id uuid,p_hoy date default (now() at time zone 'America/Mexico_City')::date)
returns jsonb language plpgsql stable security definer set search_path='' as $f$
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
end $f$;
revoke all on function public.goxion_b2_cotizar_cuenta_v1(uuid,date) from public,anon,authenticated;
grant execute on function public.goxion_b2_cotizar_cuenta_v1(uuid,date) to service_role;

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
    and s.activo and s.cliente_id=p_cliente_id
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
   return v_global || jsonb_build_object(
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
   );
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
 return v_res;
end $function$;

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

-- A monthly PDF must never include obligations belonging to a different month.
-- Preserve the original single-period / closed document path.
do $patch$
declare s text; anchor text:=$a$begin
  if exists(select 1 from public.clientes where id=p_cliente and periodo_pendiente=p_periodo) then$a$;
 replacement text:=$r$begin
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
  if exists(select 1 from public.clientes where id=p_cliente and periodo_pendiente=p_periodo) then$r$;
begin
 select pg_get_functiondef('goxion_documentos.corte(uuid,date)'::regprocedure) into s;
 if strpos(s,anchor)=0 then raise exception 'DOCUMENTOS_FUENTE_NO_CONCILIADA';end if;
 execute replace(s,anchor,replacement);
end $patch$;

do $patch$
declare s text; anchor text:='select v_periodo where goxion_documentos.corte(p_cliente,v_periodo) is not null union';
begin
 select pg_get_functiondef('public.goxion_documentos_catalogo_v1(uuid)'::regprocedure) into s;
 if strpos(s,anchor)=0 then raise exception 'DOCUMENTOS_CATALOGO_NO_CONCILIADO';end if;
 execute replace(s,anchor,anchor||' select ci.periodo from public.goxion_b2_ciclos ci where ci.cliente_id=p_cliente and public.goxion_b2_periodo_abierto_v1(p_cliente,ci.periodo) and goxion_documentos.corte(p_cliente,ci.periodo) is not null union');
end $patch$;
