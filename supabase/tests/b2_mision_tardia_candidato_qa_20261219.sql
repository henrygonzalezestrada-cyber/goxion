-- SOLO GOXION B2 F3 Aceptacion Aislada. DDL y movimientos se revierten en subtransacción, no ejecutar en oficial.
create temporary table gx_fix_results(resultado jsonb) on commit drop;
do $outer$
declare results jsonb:='[]'::jsonb; item jsonb;
begin
 begin
  execute $ddl$
ALTER TABLE public.beneficios_programados ADD COLUMN IF NOT EXISTS b2_tope_mision_centavos integer CHECK (b2_tope_mision_centavos is null or (origen='misiones' and b2_tope_mision_centavos>=0));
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

    if b.origen='misiones' and b.b2_tope_mision_centavos is not null and p_periodo=b.periodo_inicio then
      v_calc:=least(v_calc,b.b2_tope_mision_centavos::numeric/100);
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
$function$
;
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
   if tg_op<>'INSERT' or not (exists(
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
   ) or exists(
      select 1 from public.goxion_b2_ciclos c
      join public.goxion_b2_cargos b on b.ciclo_id=c.id and b.cliente_acceso_id=new.cliente_acceso_id and not b.liquidado
      join public.beneficios_programados bp on bp.id=new.referencia_id and bp.cliente_id=c.cliente_id and bp.origen='misiones' and bp.activo
      where c.cliente_id=v_id and c.periodo=v_periodo and c.estado='pendiente'
       and new.fuente='programado' and new.bloqueo_lealtad_centavos=0
       and new.validado_por='sistema:b2-mision'
       and nullif(pg_catalog.current_setting('goxion.b2_mision_atribucion',true),'')=bp.id::text
       and new.monto_centavos<=b.principal_pendiente_centavos
       and not exists(select 1 from public.beneficio_aplicaciones ba where ba.beneficio_id=bp.id and ba.estado='consumido')
   )) then raise exception 'ATRIBUCION_CICLO_INMUTABLE';end if;
 end if;
 if tg_op='UPDATE' and (new.cliente_id is distinct from old.cliente_id or new.periodo is distinct from old.periodo) then
   raise exception 'ATRIBUCION_NO_TRANSFERIBLE';end if;
 if tg_op='DELETE' then return old; end if;
 return new;
end $function$
;
CREATE OR REPLACE FUNCTION goxion_motor.aplicar_mision_b2_v1(p_beneficio uuid)
RETURNS jsonb LANGUAGE plpgsql SET search_path TO '' AS $fn$
declare bp record; cl record; ci record; v jsonb; q jsonb; x jsonb; 
 total bigint; cup bigint; applied bigint; excess bigint; before_total bigint; after_total bigint; free_capacity bigint;
 today date:=(now() at time zone 'America/Merida')::date; z record; old_scope text;
begin
 select * into bp from public.beneficios_programados where id=p_beneficio and origen='misiones' and activo;
 if not found then return jsonb_build_object('aplicado',false);end if;
 select * into cl from public.clientes where id=bp.cliente_id for update;
 if not found or cl.periodo_pendiente is distinct from bp.periodo_inicio then return jsonb_build_object('aplicado',false);end if;
 select * into ci from public.goxion_b2_ciclos where cliente_id=cl.id and periodo=cl.periodo_pendiente and estado='pendiente' for update;
 if not found or not exists(select 1 from public.goxion_b2_regimen_cliente where cliente_id=cl.id and activo) then return jsonb_build_object('aplicado',false);end if;
 if cl.pago_en_revision or exists(select 1 from public.goxion_b2_comprobantes where cliente_id=cl.id and estado='reportado') then raise exception 'B2_CUPON_COMPROBANTE_EN_REVISION';end if;
 perform 1 from public.goxion_b2_cargos where ciclo_id=ci.id order by id for update;
 v:=public.goxion_b2_validar_atribuciones(cl.id,ci.periodo);
 if v->>'ok' is distinct from 'true' then raise exception 'B2_CUPON_FUENTES_NO_CONCILIADAS';end if;
 select value into x from jsonb_array_elements(v->'fuentes') where value->>'fuente'='programado' and value->>'referencia_id'=bp.id::text;
 if x is null then
   if v->>'conciliado'='true' then return jsonb_build_object('aplicado',false);end if;
   raise exception 'B2_CUPON_FUENTES_NO_CONCILIADAS';
 end if;
 if exists(select 1 from public.goxion_b2_atribuciones_comerciales where cliente_id=cl.id and periodo=ci.periodo and referencia_id=bp.id) then return jsonb_build_object('aplicado',false);end if;
 cup:=(x->>'monto_centavos')::bigint;
 -- Restablecer el escenario previo al cupón para proteger beneficios ya asignados.
 update public.beneficios_programados set b2_tope_mision_centavos=0 where id=bp.id;
 v:=public.goxion_b2_validar_atribuciones(cl.id,ci.periodo);
 if v->>'ok' is distinct from 'true' or v->>'conciliado' is distinct from 'true' then raise exception 'B2_CUPON_FUENTES_NO_CONCILIADAS';end if;
 free_capacity:=greatest(0,(v->>'subtotal_centavos')::bigint-(v->>'lealtad_oficial_centavos')::bigint-(v->>'total_centavos')::bigint);
 q:=public.goxion_b2_cotizar_ciclo(cl.id,ci.periodo,today);
 if q->>'ok' is distinct from 'true' then raise exception 'B2_CUPON_SIN_COTIZACION';end if;
 before_total:=(q->>'total_pendiente_centavos')::bigint;
 -- Materializar exactamente la mora/lealtad ya cotizadas a la fecha del canje,
 -- antes de reducir principal. No alterar comprobantes ni obligaciones liquidadas.
 if q->>'lealtad_global_perdida'='true' then update public.goxion_b2_ciclos set lealtad_perdida=true where id=ci.id;end if;
 for z in select b.id,b.mora_pendiente_centavos,b.mora_generada_centavos,b.fecha_vencimiento,j.value datos
   from public.goxion_b2_cargos b join jsonb_array_elements(q->'cargos') j on j.value->>'cargo_id'=b.id::text
   where b.ciclo_id=ci.id and not b.liquidado
 loop
  update public.goxion_b2_cargos set
   principal_pendiente_centavos=(z.datos->>'principal_centavos')::integer,
   descuento_vigente_centavos=(z.datos->>'descuento_centavos')::integer,
   mora_generada_centavos=mora_generada_centavos+greatest(0,(z.datos->>'mora_centavos')::int-mora_pendiente_centavos),
   mora_pendiente_centavos=greatest(mora_pendiente_centavos,(z.datos->>'mora_centavos')::int),
   mora_calculada_hasta=case when z.datos->>'prorroga_estado'='aprobada' and today<=(z.datos->>'fecha_pactada')::date then mora_calculada_hasta else greatest(mora_calculada_hasta,today) end
   where id=z.id;
 end loop;
 select coalesce(sum(principal_pendiente_centavos),0) into total from public.goxion_b2_cargos where ciclo_id=ci.id and not liquidado;
 applied:=least(total,cup,free_capacity);
 update public.beneficios_programados set b2_tope_mision_centavos=applied where id=bp.id;
 v:=public.goxion_b2_validar_atribuciones(cl.id,ci.periodo);
 if applied>0 and (v->>'ok' is distinct from 'true' or jsonb_array_length(v->'errores')<>0 or jsonb_array_length(v->'faltantes')<>1 or not exists(select 1 from jsonb_array_elements(v->'faltantes') j where j->>'referencia_id'=bp.id::text and (j->>'esperado')::bigint=applied and (j->>'asignado')::bigint=0)) then
   applied:=0;
   update public.beneficios_programados set b2_tope_mision_centavos=0 where id=bp.id;
 end if;
 excess:=cup-applied;
 if excess>0 then
  -- El crédito es un beneficio comercial, no una entrada de caja.
  insert into public.beneficios_programados(cliente_id,origen,origen_ref,concepto,tipo,valor,modo,periodo_inicio,prioridad,estado,activo)
  values(cl.id,'otro','b2-saldo-mision:'||bp.id::text,'Saldo a favor de Misiones','monto',excess::numeric/100,'una_vez_elegible',(ci.periodo+interval '1 month')::date,51,'programado',true)
  on conflict (origen,origen_ref) where origen_ref is not null do nothing;
 end if;
 if applied=0 then
  insert into public.beneficio_aplicaciones(beneficio_id,cliente_id,periodo,monto_aplicado,estado) values(bp.id,cl.id,ci.periodo,0,'consumido') on conflict(beneficio_id,periodo) do nothing;
  update public.beneficios_programados set periodos_consumidos=1,estado='consumido',activo=false,consumido_at=coalesce(consumido_at,now()),updated_at=now() where id=bp.id;
 end if;
 old_scope:=coalesce(pg_catalog.current_setting('goxion.b2_mision_atribucion',true),'');
 perform pg_catalog.set_config('goxion.b2_mision_atribucion',bp.id::text,true);
 for z in
  with weights as (select id,cliente_acceso_id,principal_pendiente_centavos,
    floor(principal_pendiente_centavos::numeric*applied/nullif(total,0))::bigint base,
    principal_pendiente_centavos::numeric*applied/nullif(total,0)-floor(principal_pendiente_centavos::numeric*applied/nullif(total,0)) frac
    from public.goxion_b2_cargos where ciclo_id=ci.id and not liquidado and principal_pendiente_centavos>0),
  ranked as (select *,row_number() over(order by frac desc,id) rn,sum(base) over() sb from weights)
  select id,cliente_acceso_id,(base+case when rn<=applied-sb then 1 else 0 end)::integer cents from ranked
 loop
  if z.cents=0 then continue;end if;
  insert into public.goxion_b2_atribuciones_comerciales(cliente_id,periodo,fuente,referencia_id,cliente_acceso_id,monto_centavos,bloqueo_lealtad_centavos,justificacion,validado_por)
  values(cl.id,ci.periodo,'programado',bp.id,z.cliente_acceso_id,z.cents,0,'Cupón de misión aplicado al principal pendiente','sistema:b2-mision');
  update public.goxion_b2_cargos set descuento_comercial_centavos=descuento_comercial_centavos+z.cents,
   principal_pendiente_centavos=principal_pendiente_centavos-z.cents,
   liquidado=(principal_pendiente_centavos=z.cents and mora_pendiente_centavos=0)
   where id=z.id;
 end loop;
 perform pg_catalog.set_config('goxion.b2_mision_atribucion',old_scope,true);
 v:=public.goxion_b2_validar_atribuciones(cl.id,ci.periodo);
 if v->>'ok' is distinct from 'true' or v->>'conciliado' is distinct from 'true' then raise exception 'B2_CUPON_NO_CONCILIADO';end if;
 q:=public.goxion_b2_cotizar_ciclo(cl.id,ci.periodo,today);
 after_total:=(q->>'total_pendiente_centavos')::bigint;
 if after_total is distinct from before_total-applied then raise exception 'B2_CUPON_SALDO_NO_CONCILIADO';end if;
 if not exists(select 1 from public.goxion_b2_cargos where ciclo_id=ci.id and not liquidado) then
   perform goxion_motor.cerrar_ciclo_b2_ordenado_v1(cl.id,ci.id);
 end if;
 return jsonb_build_object('aplicado',true,'principal_centavos',applied,'saldo_favor_centavos',excess);
end $fn$;
REVOKE ALL ON FUNCTION goxion_motor.aplicar_mision_b2_v1(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION goxion_motor.aplicar_mision_b2_v1(uuid) TO service_role;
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
    into c from public.clientes where id=new.cliente_id for update;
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
    perform goxion_motor.aplicar_mision_b2_v1(v_beneficio_id);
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
CREATE OR REPLACE FUNCTION goxion_motor.preparar_saldo_mision_b2_v1(p_cliente uuid,p_periodo date)
RETURNS void LANGUAGE plpgsql SET search_path TO '' AS $fn$
declare f jsonb; fin jsonb; x jsonb; total bigint; credit bigint; z record; bid uuid; v_pct numeric; v_loyal bigint; assigned bigint;
begin
 if exists(select 1 from public.goxion_b2_ciclos where cliente_id=p_cliente and periodo=p_periodo) then return;end if;
 f:=public.goxion_b2_fuentes_comerciales(p_cliente,p_periodo);
 if f->>'ok' is distinct from 'true' then return;end if;
 fin:=public.goxion_estado_financiero(p_cliente);
 v_pct:=coalesce((fin->'lealtad'->>'porcentaje')::numeric,0);
 v_loyal:=coalesce((f->>'lealtad_oficial_centavos')::bigint,0);
 for x in select s.value from jsonb_array_elements(f->'fuentes') s
   join public.beneficios_programados bp on bp.id=(s.value->>'referencia_id')::uuid
   where s.value->>'fuente'='programado' and bp.cliente_id=p_cliente and bp.origen='otro' and bp.origen_ref like 'b2-saldo-mision:%'
 loop
   bid:=(x->>'referencia_id')::uuid;credit:=(x->>'monto_centavos')::bigint;
   if exists(select 1 from public.goxion_b2_atribuciones_comerciales where cliente_id=p_cliente and periodo=p_periodo and referencia_id=bid) then continue;end if;
   assigned:=0;
   -- Distribuir el total oficial de lealtad exactamente como iniciar_ciclo,
   -- antes de repartir el crédito. La base neta evita dejar cargos negativos.
   for z in
   with bases as (
     select cal.cliente_acceso_id,cal.precio_centavos,coalesce(a.cents,0) comercial,
       round(greatest(0,cal.precio_centavos-coalesce(a.promo,0)-coalesce(a.bloqueo,0))*v_pct/100)::bigint peso
     from public.goxion_calendario_accesos cal join public.cliente_accesos ac on ac.id=cal.cliente_acceso_id and ac.activo
     join public.cliente_servicios cs on cs.id=ac.cliente_servicio_id and cs.activo and not goxion_motor.es_contrato_prepago_v1(cs.id)
     left join lateral (select sum(monto_centavos) cents,sum(monto_centavos) filter(where fuente='promocion') promo,sum(bloqueo_lealtad_centavos) bloqueo from public.goxion_b2_atribuciones_comerciales where cliente_id=p_cliente and periodo=p_periodo and cliente_acceso_id=cal.cliente_acceso_id) a on true
     where cal.cliente_id=p_cliente and cal.estado='verificado'
   ), lw as (select *,coalesce(peso::numeric*v_loyal/nullif(sum(peso) over(),0),0) exacto from bases),
   lr as (select *,floor(exacto)::bigint base_ley,row_number() over(order by exacto-floor(exacto) desc,cliente_acceso_id) rn,sum(floor(exacto)) over() sum_base from lw),
   capacity as (select cliente_acceso_id,greatest(0,precio_centavos-comercial-base_ley-case when rn<=v_loyal-sum_base then 1 else 0 end) capacity from lr),
   w as (select *,sum(capacity) over() cap_total from capacity where capacity>0),
   r as (select *,floor(capacity::numeric*credit/nullif(cap_total,0))::bigint base,
      capacity::numeric*credit/nullif(cap_total,0)-floor(capacity::numeric*credit/nullif(cap_total,0)) frac from w),
   rank as (select *,sum(base) over() sb,row_number() over(order by frac desc,cliente_acceso_id) rn from r)
   select cliente_acceso_id,cap_total,(base+case when rn<=credit-sb then 1 else 0 end)::int cents from rank
   loop
    if z.cap_total<credit then raise exception 'B2_SALDO_FAVOR_BASE_INSUFICIENTE';end if;
    if z.cents>0 then 
     insert into public.goxion_b2_atribuciones_comerciales(cliente_id,periodo,fuente,referencia_id,cliente_acceso_id,monto_centavos,bloqueo_lealtad_centavos,justificacion,validado_por)
     values(p_cliente,p_periodo,'programado',bid,z.cliente_acceso_id,z.cents,0,'Saldo a favor de misión aplicado al nuevo ciclo','sistema:b2-mision');
     assigned:=assigned+z.cents;
    end if;
   end loop;
   if assigned<>credit then raise exception 'B2_SALDO_FAVOR_NO_DISTRIBUIDO';end if;
 end loop;
end $fn$;
REVOKE ALL ON FUNCTION goxion_motor.preparar_saldo_mision_b2_v1(uuid,date) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION goxion_motor.preparar_saldo_mision_b2_v1(uuid,date) TO service_role;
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
 perform goxion_motor.preparar_saldo_mision_b2_v1(p_cliente_id,p_periodo);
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
     select id,cliente_acceso_id,descuento_vigente_centavos,
       floor(descuento_vigente_centavos::numeric*v_loyalty_target/
         nullif(v_loyalty_current,0))::bigint base,
       (descuento_vigente_centavos::numeric*v_loyalty_target/
         nullif(v_loyalty_current,0)) -
       floor(descuento_vigente_centavos::numeric*v_loyalty_target/
         nullif(v_loyalty_current,0)) fraction
     from public.goxion_b2_cargos where ciclo_id=v_ciclo.id
   ), ranked as (
     select id,base,
       row_number() over(order by fraction desc,cliente_acceso_id) rn,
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

 -- Un cargo íntegramente cubierto por saldo a favor no exige pago ficticio.
 if exists(select 1 from public.goxion_b2_cargos b
  where b.ciclo_id=v_ciclo.id and (b.principal_pendiente_centavos<0 or (b.principal_pendiente_centavos=0 and not exists(
    select 1 from public.goxion_b2_atribuciones_comerciales a
    join public.beneficios_programados bp on bp.id=a.referencia_id and bp.origen='otro' and bp.origen_ref like 'b2-saldo-mision:%'
    where a.cliente_id=p_cliente_id and a.periodo=p_periodo and a.cliente_acceso_id=b.cliente_acceso_id and a.fuente='programado'))))
 then raise exception 'B2_CARGO_CUBIERTO_POR_BENEFICIO_REQUIERE_REVISION';end if;
 update public.goxion_b2_cargos set liquidado=true where ciclo_id=v_ciclo.id and principal_pendiente_centavos=0 and mora_pendiente_centavos=0;
 if not exists(select 1 from public.goxion_b2_cargos where ciclo_id=v_ciclo.id and not liquidado) then
   perform goxion_motor.cerrar_ciclo_b2_ordenado_v1(p_cliente_id,v_ciclo.id);
 end if;
 return jsonb_build_object('ok',true,'ciclo_id',v_ciclo.id,'accesos',v_creados,
  'porcentaje_lealtad',v_pct,'repetida',false,'modo','b2_por_acceso',
  'cobrable',false,'advertencia','Ciclo creado, aún no hay pagos aprobados');
end $function$
;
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
  v_credit record;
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
      select origen,origen_ref,valor into v_credit from public.beneficios_programados where id=v_id;
      if v_credit.origen='otro' and v_credit.origen_ref like 'b2-saldo-mision:%' and v_credit.valor>v_amount then
        insert into public.beneficios_programados(cliente_id,origen,origen_ref,concepto,tipo,valor,modo,periodo_inicio,prioridad,estado,activo)
        values(new.cliente_id,'otro','b2-saldo-mision:'||v_id::text,'Saldo a favor de Misiones','monto',v_credit.valor-v_amount,'una_vez_elegible',(v_period+interval '1 month')::date,51,'programado',true)
        on conflict (origen,origen_ref) where origen_ref is not null do nothing;
      end if;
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
$function$
;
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
if v_sum=0 then
 if not exists(select 1 from public.goxion_b2_atribuciones_comerciales a join public.beneficios_programados bp on bp.id=a.referencia_id and ((bp.origen='otro' and bp.origen_ref like 'b2-saldo-mision:%') or (bp.origen='misiones' and a.validado_por='sistema:b2-mision'))
 where a.cliente_id=p_cliente_id and a.periodo=v_ciclo.periodo and a.fuente='programado') then raise exception 'B2_CIERRE_SIN_INGRESO_NO_AUTORIZADO';end if;
 v_streak=case when v_lealtad_perdida then 0 else v_ciclo.racha_inicio end;
end if;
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
case when v_sum=0 then 'B2: mensualidad cubierta con beneficios (sin ingreso)' else 'B2: liquidación de vencimientos por acceso' end,
not v_lealtad_perdida,
case when v_lealtad_perdida then 'reinicio' when v_sum=0 then 'sin_cambio' else 'sumo' end,v_streak);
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
end $function$
;

CREATE OR REPLACE FUNCTION public.goxion_notify_pago_cliente()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_should_notify boolean := false;
  v_periodo text;
begin
  if TG_OP = 'INSERT' then
    v_should_notify := lower(coalesce(new.estado,'')) = 'pagado';
  elsif TG_OP = 'UPDATE' then
    v_should_notify := lower(coalesce(new.estado,'')) = 'pagado'
      and lower(coalesce(old.estado,'')) <> 'pagado';
  end if;

  if not v_should_notify then
    return new;
  end if;

  v_periodo := nullif(trim(coalesce(new.periodo,'')), '');

  insert into public.cliente_notificaciones(
    cliente_id,tipo,titulo,mensaje,referencia,prioridad,dedupe_key
  )
  select
    new.cliente_id,
    'pago_acreditado',
    case when new.monto=0 and new.notas='B2: mensualidad cubierta con beneficios (sin ingreso)' then 'Periodo cubierto' else 'Pago acreditado' end,
    case when new.monto=0 and new.notas='B2: mensualidad cubierta con beneficios (sin ingreso)' then 'Tu mensualidad' || case when v_periodo is not null then ' de ' || v_periodo else '' end || ' quedó cubierta con tus beneficios.' else 'Tu pago de $' || trim(to_char(new.monto,'FM999999990.00')) ||
      case when v_periodo is not null then ' para ' || v_periodo else '' end ||
      ' quedó registrado correctamente.' end,
    new.id::text,
    2,
    'pago:' || new.id::text
  where not exists (
    select 1 from public.cliente_notificaciones
    where cliente_id=new.cliente_id and dedupe_key='pago:' || new.id::text
  );

  return new;
end;
$function$
;

$ddl$;
  begin execute $test0$create temporary table gx_benef_qa_result (resultado jsonb) on commit drop;
do $qa$
declare
 cid uuid:=gen_random_uuid(); ca uuid:=gen_random_uuid(); cb uuid:=gen_random_uuid(); g uuid:=gen_random_uuid();
 a uuid; b uuid; benef uuid; p date:=date '2026-12-01'; hoy date:=(now() at time zone 'America/Merida')::date;
 f jsonb; z jsonb; r jsonb; op1 uuid:=gen_random_uuid(); op2 uuid:=gen_random_uuid();
 c1 record; c2 record; result jsonb; remain bigint; m numeric; n int; st text; check_total bigint;
begin
 if hoy<>date '2026-12-19' then raise exception 'QA_FECHA_CAMBIO'; end if;
 begin
  insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,pagos_puntuales,periodo_pendiente,promo_nuevo_elegible)
  values(cid,'QA-BENEF-B2-'||cid,'QA-BENEF-B2-'||cid,'QA-BENEF-B2-'||cid,25,'pendiente',10,p,false);
  insert into public.cliente_servicios(id,cliente_id,servicio_id,nombre,monto,activo)
   select ca,cid,id,nombre,precio,true from public.servicios where id='73153fff-3c21-474a-8d77-5cd578128ae3';
  insert into public.cliente_servicios(id,cliente_id,servicio_id,nombre,monto,activo)
   select cb,cid,id,nombre,precio,true from public.servicios where id='5283c4de-dbb4-4062-a813-ed3b51cd094f';
  select id into strict a from public.cliente_accesos where cliente_servicio_id=ca and activo;
  select id into strict b from public.cliente_accesos where cliente_servicio_id=cb and activo;
  insert into public.goxion_calendario_accesos(cliente_acceso_id,cliente_servicio_id,cliente_id,cobertura_hasta,dia_corte,precio_centavos,estado,verificado_en)
  values (a,ca,cid,p+3+18,22,4900,'verificado',now()),(b,cb,cid,p+26,27,4500,'verificado',now())
  on conflict(cliente_acceso_id) do update set cobertura_hasta=excluded.cobertura_hasta,dia_corte=excluded.dia_corte,precio_centavos=excluded.precio_centavos,estado='verificado',verificado_en=now();
  r:=public.goxion_b2_activar_cliente(cid,p,true,'QA beneficios aislados');
  select * into strict c1 from public.goxion_b2_cargos where cliente_id=cid and periodo=p and cliente_acceso_id=a;
  select * into strict c2 from public.goxion_b2_cargos where cliente_id=cid and periodo=p and cliente_acceso_id=b;
  if c1.principal_pendiente_centavos+c2.principal_pendiente_centavos<>8800 then raise exception 'QA_BASE_SIN_CUPON';end if;
  insert into public.gamificacion(id,cliente_id,descuento,cupon_reclamado,cupon_reclamado_ciclo,cupon_reclamado_at)
  values(g,cid,10,true,1,now()) on conflict(cliente_id) do update set descuento=10,cupon_reclamado=true,cupon_reclamado_ciclo=1,cupon_reclamado_at=now();
  select id into strict benef from public.beneficios_programados where cliente_id=cid and origen='misiones';
  z:=public.goxion_b2_validar_atribuciones(cid,p);
  f:=public.goxion_hibrido_contrato_unico_v1(cid,hoy);
  result:=jsonb_build_object('caso','sin pagos','atribucion',z->'conciliado','saldo',f->'total_pendiente_centavos','credito',(select sum(valor) from public.beneficios_programados where cliente_id=cid and origen_ref='b2-saldo-mision:'||benef::text),'periodo',(select periodo_pendiente from public.clientes where id=cid),'recibo',(select sum(monto) from public.pagos where cliente_id=cid and public.goxion_periodo_pago_canonico(periodo)=p),'consumo',(select sum(monto_aplicado) from public.beneficio_aplicaciones where beneficio_id=benef),'cargos',(select jsonb_agg(jsonb_build_object('principal',principal_pendiente_centavos,'comercial',descuento_comercial_centavos,'liquidado',liquidado) order by fecha_vencimiento) from public.goxion_b2_cargos where cliente_id=cid and periodo=p));
  if z->>'conciliado' is distinct from 'true' then raise exception 'QA_NO_CONCILIADO';end if;
  remain:=(f->>'total_pendiente_centavos')::bigint;
  select coalesce(sum((x->>'total_centavos')::bigint),0) into check_total from jsonb_array_elements(public.goxion_b2_cotizar_ciclo(cid,p,hoy)->'cargos') x where x->>'pagado'='false';
  if check_total is distinct from remain then raise exception 'QA_COTIZACION';end if;
  select (x->>'total_pendiente_centavos')::bigint into check_total from jsonb_array_elements(public.goxion_hibrido_admin_estados_v1(hoy)->'estados') x where x->>'cliente_id'=cid::text;
  if check_total is distinct from remain then raise exception 'QA_PARIDAD_ADMIN';end if;
  result:=result||jsonb_build_object('paridad',true);

  for c2 in select * from public.goxion_b2_cargos where cliente_id=cid and periodo=p and not liquidado order by fecha_vencimiento loop
    r:=public.goxion_b2_aprobar_abono(cid,c2.id,c2.principal_pendiente_centavos,c2.principal_pendiente_centavos,gen_random_uuid(),'QA pago con cupon tardio');
    if r->>'ok' is distinct from 'true' then raise exception 'QA_PAGO';end if;
  end loop;
  select count(*),sum(monto) into n,m from public.pagos where cliente_id=cid and estado='pagado' and public.goxion_periodo_pago_canonico(periodo)=p;
  if n<>1 or m<>78.6 then raise exception 'QA_RECIBO % %',n,m;end if;
  if (select count(*) from public.beneficio_aplicaciones where beneficio_id=benef and estado='consumido' and monto_aplicado=9.4)<>1 then raise exception 'QA_CONSUMO';end if;
  result:=result||jsonb_build_object('recibo',m,'consumo',9.4,'ok',true);
  raise exception 'QA_ROLLBACK' using errcode='GX901';
 exception when sqlstate 'GX901' then if sqlerrm<>'QA_ROLLBACK' then raise;end if;
 end;
 if exists(select 1 from public.clientes where id=cid) or exists(select 1 from public.pagos where cliente_id=cid) or exists(select 1 from public.beneficio_aplicaciones where cliente_id=cid) then raise exception 'QA_NO_REVERTIDO';end if;
 insert into gx_benef_qa_result values(result||jsonb_build_object('rollback',true));
end $qa$;
select resultado from gx_benef_qa_result;$test0$; select resultado into item from gx_benef_qa_result; results:=results||jsonb_build_array(item); drop table gx_benef_qa_result; exception when others then results:=results||jsonb_build_array(jsonb_build_object('case',1,'error',sqlerrm));end;
begin execute $test1$create temporary table gx_benef_qa_result (resultado jsonb) on commit drop;
do $qa$
declare
 cid uuid:=gen_random_uuid(); ca uuid:=gen_random_uuid(); cb uuid:=gen_random_uuid(); g uuid:=gen_random_uuid();
 a uuid; b uuid; benef uuid; p date:=date '2026-12-01'; hoy date:=(now() at time zone 'America/Merida')::date;
 f jsonb; z jsonb; r jsonb; op1 uuid:=gen_random_uuid(); op2 uuid:=gen_random_uuid();
 c1 record; c2 record; result jsonb; remain bigint; m numeric; n int; st text; check_total bigint;
begin
 if hoy<>date '2026-12-19' then raise exception 'QA_FECHA_CAMBIO'; end if;
 begin
  insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,pagos_puntuales,periodo_pendiente,promo_nuevo_elegible)
  values(cid,'QA-BENEF-B2-'||cid,'QA-BENEF-B2-'||cid,'QA-BENEF-B2-'||cid,25,'pendiente',10,p,false);
  insert into public.cliente_servicios(id,cliente_id,servicio_id,nombre,monto,activo)
   select ca,cid,id,nombre,precio,true from public.servicios where id='73153fff-3c21-474a-8d77-5cd578128ae3';
  insert into public.cliente_servicios(id,cliente_id,servicio_id,nombre,monto,activo)
   select cb,cid,id,nombre,precio,true from public.servicios where id='5283c4de-dbb4-4062-a813-ed3b51cd094f';
  select id into strict a from public.cliente_accesos where cliente_servicio_id=ca and activo;
  select id into strict b from public.cliente_accesos where cliente_servicio_id=cb and activo;
  insert into public.goxion_calendario_accesos(cliente_acceso_id,cliente_servicio_id,cliente_id,cobertura_hasta,dia_corte,precio_centavos,estado,verificado_en)
  values (a,ca,cid,p+3+18,22,4900,'verificado',now()),(b,cb,cid,p+26,27,4500,'verificado',now())
  on conflict(cliente_acceso_id) do update set cobertura_hasta=excluded.cobertura_hasta,dia_corte=excluded.dia_corte,precio_centavos=excluded.precio_centavos,estado='verificado',verificado_en=now();
  r:=public.goxion_b2_activar_cliente(cid,p,true,'QA beneficios aislados');
  select * into strict c1 from public.goxion_b2_cargos where cliente_id=cid and periodo=p and cliente_acceso_id=a;
  select * into strict c2 from public.goxion_b2_cargos where cliente_id=cid and periodo=p and cliente_acceso_id=b;
  if c1.principal_pendiente_centavos+c2.principal_pendiente_centavos<>8800 then raise exception 'QA_BASE_SIN_CUPON';end if;
  r:=public.goxion_b2_aprobar_abono(cid,c1.id,c1.principal_pendiente_centavos,c1.principal_pendiente_centavos,op1,'QA primer pago sin cupon');
  if r->>'ok' is distinct from 'true' then raise exception 'QA_PRIMER_PAGO';end if;
  insert into public.gamificacion(id,cliente_id,descuento,cupon_reclamado,cupon_reclamado_ciclo,cupon_reclamado_at)
  values(g,cid,10,true,1,now()) on conflict(cliente_id) do update set descuento=10,cupon_reclamado=true,cupon_reclamado_ciclo=1,cupon_reclamado_at=now();
  select id into strict benef from public.beneficios_programados where cliente_id=cid and origen='misiones';
  z:=public.goxion_b2_validar_atribuciones(cid,p);
  f:=public.goxion_hibrido_contrato_unico_v1(cid,hoy);
  result:=jsonb_build_object('caso','pago anterior','atribucion',z->'conciliado','saldo',f->'total_pendiente_centavos','credito',(select sum(valor) from public.beneficios_programados where cliente_id=cid and origen_ref='b2-saldo-mision:'||benef::text),'periodo',(select periodo_pendiente from public.clientes where id=cid),'recibo',(select sum(monto) from public.pagos where cliente_id=cid and public.goxion_periodo_pago_canonico(periodo)=p),'consumo',(select sum(monto_aplicado) from public.beneficio_aplicaciones where beneficio_id=benef),'cargos',(select jsonb_agg(jsonb_build_object('principal',principal_pendiente_centavos,'comercial',descuento_comercial_centavos,'liquidado',liquidado) order by fecha_vencimiento) from public.goxion_b2_cargos where cliente_id=cid and periodo=p));
  if z->>'conciliado' is distinct from 'true' then raise exception 'QA_NO_CONCILIADO';end if;
  remain:=(f->>'total_pendiente_centavos')::bigint;
  select coalesce(sum((x->>'total_centavos')::bigint),0) into check_total from jsonb_array_elements(public.goxion_b2_cotizar_ciclo(cid,p,hoy)->'cargos') x where x->>'pagado'='false';
  if check_total is distinct from remain then raise exception 'QA_COTIZACION';end if;
  select (x->>'total_pendiente_centavos')::bigint into check_total from jsonb_array_elements(public.goxion_hibrido_admin_estados_v1(hoy)->'estados') x where x->>'cliente_id'=cid::text;
  if check_total is distinct from remain then raise exception 'QA_PARIDAD_ADMIN';end if;
  result:=result||jsonb_build_object('paridad',true);

  for c2 in select * from public.goxion_b2_cargos where cliente_id=cid and periodo=p and not liquidado order by fecha_vencimiento loop
    r:=public.goxion_b2_aprobar_abono(cid,c2.id,c2.principal_pendiente_centavos,c2.principal_pendiente_centavos,gen_random_uuid(),'QA pago con cupon tardio');
    if r->>'ok' is distinct from 'true' then raise exception 'QA_PAGO';end if;
  end loop;
  select count(*),sum(monto) into n,m from public.pagos where cliente_id=cid and estado='pagado' and public.goxion_periodo_pago_canonico(periodo)=p;
  if n<>1 or m<>78.6 then raise exception 'QA_RECIBO % %',n,m;end if;
  if (select count(*) from public.beneficio_aplicaciones where beneficio_id=benef and estado='consumido' and monto_aplicado=9.4)<>1 then raise exception 'QA_CONSUMO';end if;
  result:=result||jsonb_build_object('recibo',m,'consumo',9.4,'ok',true);
  raise exception 'QA_ROLLBACK' using errcode='GX901';
 exception when sqlstate 'GX901' then if sqlerrm<>'QA_ROLLBACK' then raise;end if;
 end;
 if exists(select 1 from public.clientes where id=cid) or exists(select 1 from public.pagos where cliente_id=cid) or exists(select 1 from public.beneficio_aplicaciones where cliente_id=cid) then raise exception 'QA_NO_REVERTIDO';end if;
 insert into gx_benef_qa_result values(result||jsonb_build_object('rollback',true));
end $qa$;
select resultado from gx_benef_qa_result;$test1$; select resultado into item from gx_benef_qa_result; results:=results||jsonb_build_array(item); drop table gx_benef_qa_result; exception when others then results:=results||jsonb_build_array(jsonb_build_object('case',2,'error',sqlerrm));end;
begin execute $test2$create temporary table gx_benef_qa_result (resultado jsonb) on commit drop;
do $qa$
declare
 cid uuid:=gen_random_uuid(); ca uuid:=gen_random_uuid(); cb uuid:=gen_random_uuid(); g uuid:=gen_random_uuid();
 a uuid; b uuid; benef uuid; p date:=date '2026-12-01'; hoy date:=(now() at time zone 'America/Merida')::date;
 f jsonb; z jsonb; r jsonb; op1 uuid:=gen_random_uuid(); op2 uuid:=gen_random_uuid();
 c1 record; c2 record; result jsonb; remain bigint; m numeric; n int; st text; check_total bigint;
begin
 if hoy<>date '2026-12-19' then raise exception 'QA_FECHA_CAMBIO'; end if;
 begin
  insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,pagos_puntuales,periodo_pendiente,promo_nuevo_elegible)
  values(cid,'QA-BENEF-B2-'||cid,'QA-BENEF-B2-'||cid,'QA-BENEF-B2-'||cid,25,'pendiente',10,p,false);
  insert into public.cliente_servicios(id,cliente_id,servicio_id,nombre,monto,activo)
   select ca,cid,id,nombre,precio,true from public.servicios where id='73153fff-3c21-474a-8d77-5cd578128ae3';
  insert into public.cliente_servicios(id,cliente_id,servicio_id,nombre,monto,activo)
   select cb,cid,id,nombre,precio,true from public.servicios where id='5283c4de-dbb4-4062-a813-ed3b51cd094f';
  select id into strict a from public.cliente_accesos where cliente_servicio_id=ca and activo;
  select id into strict b from public.cliente_accesos where cliente_servicio_id=cb and activo;
  insert into public.goxion_calendario_accesos(cliente_acceso_id,cliente_servicio_id,cliente_id,cobertura_hasta,dia_corte,precio_centavos,estado,verificado_en)
  values (a,ca,cid,p+3+18,22,4900,'verificado',now()),(b,cb,cid,p+26,27,4500,'verificado',now())
  on conflict(cliente_acceso_id) do update set cobertura_hasta=excluded.cobertura_hasta,dia_corte=excluded.dia_corte,precio_centavos=excluded.precio_centavos,estado='verificado',verificado_en=now();
  r:=public.goxion_b2_activar_cliente(cid,p,true,'QA beneficios aislados');
  select * into strict c1 from public.goxion_b2_cargos where cliente_id=cid and periodo=p and cliente_acceso_id=a;
  select * into strict c2 from public.goxion_b2_cargos where cliente_id=cid and periodo=p and cliente_acceso_id=b;
  if c1.principal_pendiente_centavos+c2.principal_pendiente_centavos<>8800 then raise exception 'QA_BASE_SIN_CUPON';end if;
  r:=public.goxion_b2_aprobar_abono(cid,c1.id,c1.principal_pendiente_centavos,c1.principal_pendiente_centavos,op1,'QA primer pago sin cupon');
  if r->>'ok' is distinct from 'true' then raise exception 'QA_PRIMER_PAGO';end if;
  r:=public.goxion_b2_aprobar_abono(cid,c2.id,c2.principal_pendiente_centavos-500,c2.principal_pendiente_centavos,gen_random_uuid(),'QA casi liquidado');
  insert into public.gamificacion(id,cliente_id,descuento,cupon_reclamado,cupon_reclamado_ciclo,cupon_reclamado_at)
  values(g,cid,10,true,1,now()) on conflict(cliente_id) do update set descuento=10,cupon_reclamado=true,cupon_reclamado_ciclo=1,cupon_reclamado_at=now();
  select id into strict benef from public.beneficios_programados where cliente_id=cid and origen='misiones';
  z:=public.goxion_b2_validar_atribuciones(cid,p);
  f:=public.goxion_hibrido_contrato_unico_v1(cid,hoy);
  result:=jsonb_build_object('caso','exceso','atribucion',z->'conciliado','saldo',f->'total_pendiente_centavos','credito',(select sum(valor) from public.beneficios_programados where cliente_id=cid and origen_ref='b2-saldo-mision:'||benef::text),'periodo',(select periodo_pendiente from public.clientes where id=cid),'recibo',(select sum(monto) from public.pagos where cliente_id=cid and public.goxion_periodo_pago_canonico(periodo)=p),'consumo',(select sum(monto_aplicado) from public.beneficio_aplicaciones where beneficio_id=benef),'cargos',(select jsonb_agg(jsonb_build_object('principal',principal_pendiente_centavos,'comercial',descuento_comercial_centavos,'liquidado',liquidado) order by fecha_vencimiento) from public.goxion_b2_cargos where cliente_id=cid and periodo=p));
  if (select sum(valor) from public.beneficios_programados where cliente_id=cid and origen_ref='b2-saldo-mision:'||benef::text) is distinct from 4.4::numeric then raise exception 'QA_CREDITO';end if;
  if (select sum(monto_aplicado) from public.beneficio_aplicaciones where beneficio_id=benef and estado='consumido') is distinct from 5::numeric then raise exception 'QA_CONSUMO';end if;
  if (select sum(monto) from public.pagos where cliente_id=cid and public.goxion_periodo_pago_canonico(periodo)=p) is distinct from 83::numeric then raise exception 'QA_RECIBO';end if;
  if (select sum(monto_centavos) from public.goxion_b2_atribuciones_comerciales where cliente_id=cid and periodo=(p+interval '1 month')::date and referencia_id=(select id from public.beneficios_programados where cliente_id=cid and origen_ref='b2-saldo-mision:'||benef::text)) is distinct from 440::bigint then raise exception 'QA_CREDITO_NO_ATRIBUIDO';end if;
  if (select sum(principal_pendiente_centavos) from public.goxion_b2_cargos where cliente_id=cid and periodo=(p+interval '1 month')::date) is distinct from 8360::bigint then raise exception 'QA_CREDITO_SALDO_SIGUIENTE';end if;
  -- Reprocesar el mismo reclamo: no generar otro saldo a favor.
  update public.gamificacion set cupon_reclamado=true,cupon_reclamado_ciclo=1 where cliente_id=cid;
  if (select count(*) from public.beneficios_programados where cliente_id=cid and origen_ref='b2-saldo-mision:'||benef::text)<>1 then raise exception 'QA_CREDITO_DUPLICADO';end if;
  for c2 in select * from public.goxion_b2_cargos where cliente_id=cid and periodo=(p+interval '1 month')::date and not liquidado order by fecha_vencimiento loop
    op2:=gen_random_uuid();
    r:=public.goxion_b2_aprobar_abono(cid,c2.id,c2.principal_pendiente_centavos,c2.principal_pendiente_centavos,op2,'QA consume saldo a favor');
    if r->>'ok' is distinct from 'true' then raise exception 'QA_PAGO_SIGUIENTE';end if;
    r:=public.goxion_b2_aprobar_abono(cid,c2.id,c2.principal_pendiente_centavos,c2.principal_pendiente_centavos,op2,'QA consume saldo a favor');
    if r->>'repetida' is distinct from 'true' then raise exception 'QA_REINTENTO_CREDITO';end if;
  end loop;
  select count(*),sum(monto_aplicado) into n,m from public.beneficio_aplicaciones where beneficio_id=(select id from public.beneficios_programados where cliente_id=cid and origen_ref='b2-saldo-mision:'||benef::text) and estado='consumido';
  if n<>1 or m<>4.4 then raise exception 'QA_CREDITO_CONSUMO % %',n,m;end if;
  select count(*),sum(monto) into n,m from public.pagos where cliente_id=cid and estado='pagado' and public.goxion_periodo_pago_canonico(periodo)=(p+interval '1 month')::date;
  if n<>1 or m<>83.6 then raise exception 'QA_RECIBO_SIGUIENTE % %',n,m;end if;
  result:=result||jsonb_build_object('ok',true,'credito_siguiente_atribuido',true,'credito_consumo_unico',4.4,'recibo_siguiente',m);

  raise exception 'QA_ROLLBACK' using errcode='GX901';
 exception when sqlstate 'GX901' then if sqlerrm<>'QA_ROLLBACK' then raise;end if;
 end;
 if exists(select 1 from public.clientes where id=cid) or exists(select 1 from public.pagos where cliente_id=cid) or exists(select 1 from public.beneficio_aplicaciones where cliente_id=cid) then raise exception 'QA_NO_REVERTIDO';end if;
 insert into gx_benef_qa_result values(result||jsonb_build_object('rollback',true));
end $qa$;
select resultado from gx_benef_qa_result;$test2$; select resultado into item from gx_benef_qa_result; results:=results||jsonb_build_array(item); drop table gx_benef_qa_result; exception when others then results:=results||jsonb_build_array(jsonb_build_object('case',3,'error',sqlerrm));end;
begin execute $test3$create temporary table gx_benef_qa_result (resultado jsonb) on commit drop;
do $qa$
declare
 cid uuid:=gen_random_uuid(); ca uuid:=gen_random_uuid(); cb uuid:=gen_random_uuid(); g uuid:=gen_random_uuid();
 a uuid; b uuid; benef uuid; p date:=date '2026-12-01'; hoy date:=(now() at time zone 'America/Merida')::date;
 f jsonb; z jsonb; r jsonb; op1 uuid:=gen_random_uuid(); op2 uuid:=gen_random_uuid();
 c1 record; c2 record; result jsonb; remain bigint; m numeric; n int; st text; check_total bigint;
begin
 if hoy<>date '2026-12-19' then raise exception 'QA_FECHA_CAMBIO'; end if;
 begin
  insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,pagos_puntuales,periodo_pendiente,promo_nuevo_elegible)
  values(cid,'QA-BENEF-B2-'||cid,'QA-BENEF-B2-'||cid,'QA-BENEF-B2-'||cid,25,'pendiente',10,p,false);
  insert into public.cliente_servicios(id,cliente_id,servicio_id,nombre,monto,activo)
   select ca,cid,id,nombre,precio,true from public.servicios where id='73153fff-3c21-474a-8d77-5cd578128ae3';
  insert into public.cliente_servicios(id,cliente_id,servicio_id,nombre,monto,activo)
   select cb,cid,id,nombre,precio,true from public.servicios where id='5283c4de-dbb4-4062-a813-ed3b51cd094f';
  select id into strict a from public.cliente_accesos where cliente_servicio_id=ca and activo;
  select id into strict b from public.cliente_accesos where cliente_servicio_id=cb and activo;
  insert into public.goxion_calendario_accesos(cliente_acceso_id,cliente_servicio_id,cliente_id,cobertura_hasta,dia_corte,precio_centavos,estado,verificado_en)
  values (a,ca,cid,p+16,17,4900,'verificado',now()),(b,cb,cid,p+26,27,4500,'verificado',now())
  on conflict(cliente_acceso_id) do update set cobertura_hasta=excluded.cobertura_hasta,dia_corte=excluded.dia_corte,precio_centavos=excluded.precio_centavos,estado='verificado',verificado_en=now();
  r:=public.goxion_b2_activar_cliente(cid,p,true,'QA beneficios aislados');
  select * into strict c1 from public.goxion_b2_cargos where cliente_id=cid and periodo=p and cliente_acceso_id=a;
  select * into strict c2 from public.goxion_b2_cargos where cliente_id=cid and periodo=p and cliente_acceso_id=b;
  if c1.principal_pendiente_centavos+c2.principal_pendiente_centavos<>8800 then raise exception 'QA_BASE_SIN_CUPON';end if;
  f:=public.goxion_b2_cotizar_ciclo(cid,p,hoy);
  check_total:=(f->>'total_pendiente_centavos')::bigint;
  select (x->>'mora_centavos')::bigint into remain from jsonb_array_elements(f->'cargos') x where x->>'cargo_id'=c1.id::text;
  if remain<>490 then raise exception 'QA_MORA_INICIAL %',remain;end if;
  insert into public.gamificacion(id,cliente_id,descuento,cupon_reclamado,cupon_reclamado_ciclo,cupon_reclamado_at)
  values(g,cid,10,true,1,now()) on conflict(cliente_id) do update set descuento=10,cupon_reclamado=true,cupon_reclamado_ciclo=1,cupon_reclamado_at=now();
  select id into strict benef from public.beneficios_programados where cliente_id=cid and origen='misiones';
  z:=public.goxion_b2_cotizar_ciclo(cid,p,hoy);
  if (z->>'total_pendiente_centavos')::bigint is distinct from check_total-940 then raise exception 'QA_MORA_SALDO_CAMBIADO';end if;
  if (select mora_pendiente_centavos from public.goxion_b2_cargos where id=c1.id) is distinct from 490 then raise exception 'QA_MORA_MODIFICADA';end if;
  if not (select lealtad_perdida from public.goxion_b2_ciclos where id=c1.ciclo_id) then raise exception 'QA_LEALTAD_NO_RESPETADA';end if;
  begin
    update public.goxion_b2_atribuciones_comerciales set monto_centavos=monto_centavos+1 where cliente_id=cid and periodo=p;
    raise exception 'QA_ATRIBUCION_MODIFICABLE';
  exception when others then
    if sqlerrm<>'ATRIBUCION_CICLO_INMUTABLE' then raise;end if;
  end;
  result:=jsonb_build_object('ok',true,'caso','mora previa','mora_centavos',remain,'antes',check_total,'despues',z->'total_pendiente_centavos','guarda',true);
  raise exception 'QA_ROLLBACK' using errcode='GX901';
 exception when sqlstate 'GX901' then if sqlerrm<>'QA_ROLLBACK' then raise;end if;
 end;
 if exists(select 1 from public.clientes where id=cid) or exists(select 1 from public.pagos where cliente_id=cid) or exists(select 1 from public.beneficio_aplicaciones where cliente_id=cid) then raise exception 'QA_NO_REVERTIDO';end if;
 insert into gx_benef_qa_result values(result||jsonb_build_object('rollback',true));
end $qa$;
select resultado from gx_benef_qa_result;$test3$; select resultado into item from gx_benef_qa_result; results:=results||jsonb_build_array(item); drop table gx_benef_qa_result; exception when others then results:=results||jsonb_build_array(jsonb_build_object('case',4,'error',sqlerrm));end;
  results:=results||jsonb_build_array(jsonb_build_object('acl_service_role',has_function_privilege('service_role','goxion_motor.aplicar_mision_b2_v1(uuid)','EXECUTE'),'acl_auth_denegado',not has_function_privilege('authenticated','goxion_motor.aplicar_mision_b2_v1(uuid)','EXECUTE'),'acl_anon_denegado',not has_function_privilege('anon','goxion_motor.aplicar_mision_b2_v1(uuid)','EXECUTE')));
begin execute $extra0$create temporary table gx_benef_qa_result (resultado jsonb) on commit drop;
do $qa$
declare
 cid uuid:=gen_random_uuid(); ca uuid:=gen_random_uuid(); cb uuid:=gen_random_uuid(); g uuid:=gen_random_uuid();
 a uuid; b uuid; benef uuid; p date:=date '2026-12-01'; hoy date:=(now() at time zone 'America/Merida')::date;
 f jsonb; z jsonb; r jsonb; op1 uuid:=gen_random_uuid(); op2 uuid:=gen_random_uuid();
 c1 record; c2 record; result jsonb; remain bigint; m numeric; n int; st text; check_total bigint;
begin
 if hoy<>date '2026-12-19' then raise exception 'QA_FECHA_CAMBIO'; end if;
 begin
  insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,pagos_puntuales,periodo_pendiente,promo_nuevo_elegible)
  values(cid,'QA-BENEF-B2-'||cid,'QA-BENEF-B2-'||cid,'QA-BENEF-B2-'||cid,25,'pendiente',10,p,false);
  insert into public.cliente_servicios(id,cliente_id,servicio_id,nombre,monto,activo)
   select ca,cid,id,nombre,precio,true from public.servicios where id='73153fff-3c21-474a-8d77-5cd578128ae3';
  insert into public.cliente_servicios(id,cliente_id,servicio_id,nombre,monto,activo)
   select cb,cid,id,nombre,precio,true from public.servicios where id='5283c4de-dbb4-4062-a813-ed3b51cd094f';
  select id into strict a from public.cliente_accesos where cliente_servicio_id=ca and activo;
  select id into strict b from public.cliente_accesos where cliente_servicio_id=cb and activo;
  insert into public.goxion_calendario_accesos(cliente_acceso_id,cliente_servicio_id,cliente_id,cobertura_hasta,dia_corte,precio_centavos,estado,verificado_en)
  values (a,ca,cid,p+3+18,22,4900,'verificado',now()),(b,cb,cid,p+26,27,4500,'verificado',now())
  on conflict(cliente_acceso_id) do update set cobertura_hasta=excluded.cobertura_hasta,dia_corte=excluded.dia_corte,precio_centavos=excluded.precio_centavos,estado='verificado',verificado_en=now();
  insert into public.beneficios_programados(cliente_id,origen,origen_ref,concepto,tipo,valor,modo,periodo_inicio,prioridad,estado,activo)
  values(cid,'otro','b2-saldo-mision:'||g::text,'Saldo a favor de Misiones','monto',100,'una_vez_elegible',p,51,'programado',true) returning id into benef;
  r:=public.goxion_b2_activar_cliente(cid,p,true,'QA cobertura con saldo');
  result:=jsonb_build_object('caso','cobertura_total','activacion',r,'estado',(select estado from public.goxion_b2_ciclos where cliente_id=cid and periodo=p),'recibo',(select sum(monto) from public.pagos where cliente_id=cid and public.goxion_periodo_pago_canonico(periodo)=p),'abonos',(select count(*) from public.goxion_b2_abonos_aprobados a join public.goxion_b2_cargos b on b.id=a.cargo_id where b.cliente_id=cid and b.periodo=p),'consumo',(select sum(monto_aplicado) from public.beneficio_aplicaciones where beneficio_id=benef),'residual',(select sum(valor) from public.beneficios_programados where origen_ref='b2-saldo-mision:'||benef::text),'periodo',(select periodo_pendiente from public.clientes where id=cid),'siguiente',(select sum(principal_pendiente_centavos) from public.goxion_b2_cargos where cliente_id=cid and periodo=p+interval '1 month'),'racha',(select pagos_puntuales from public.clientes where id=cid));
  if result->>'estado'<>'liquidado' or (result->>'recibo')::numeric<>0 or (result->>'abonos')::int<>0 or (result->>'consumo')::numeric<>88 or (result->>'residual')::numeric<>12 or (result->>'siguiente')::numeric<>7600 or (result->>'racha')::int<>10 then raise exception 'QA_COBERTURA_TOTAL %',result;end if;
  if not exists(select 1 from public.cliente_notificaciones where cliente_id=cid and titulo='Periodo cubierto') then raise exception 'QA_AVISO_COBERTURA';end if;
  result:=result||jsonb_build_object('ok',true,'aviso','Periodo cubierto');
  raise exception 'QA_ROLLBACK' using errcode='GX901';
 exception when sqlstate 'GX901' then if sqlerrm<>'QA_ROLLBACK' then raise;end if;
 end;
 if exists(select 1 from public.clientes where id=cid) or exists(select 1 from public.pagos where cliente_id=cid) or exists(select 1 from public.beneficio_aplicaciones where cliente_id=cid) then raise exception 'QA_NO_REVERTIDO';end if;
 insert into gx_benef_qa_result values(result||jsonb_build_object('rollback',true));
end $qa$;
select resultado from gx_benef_qa_result;$extra0$; select resultado into item from gx_benef_qa_result; results:=results||jsonb_build_array(item); drop table gx_benef_qa_result; exception when others then results:=results||jsonb_build_array(jsonb_build_object('case','extra0','error',sqlerrm));end;
begin execute $extra1$create temporary table gx_benef_qa_result (resultado jsonb) on commit drop;
do $qa$
declare
 cid uuid:=gen_random_uuid(); ca uuid:=gen_random_uuid(); cb uuid:=gen_random_uuid(); g uuid:=gen_random_uuid();
 a uuid; b uuid; benef uuid; p date:=date '2026-12-01'; hoy date:=(now() at time zone 'America/Merida')::date;
 f jsonb; z jsonb; r jsonb; op1 uuid:=gen_random_uuid(); op2 uuid:=gen_random_uuid();
 c1 record; c2 record; result jsonb; remain bigint; m numeric; n int; st text; check_total bigint;
begin
 if hoy<>date '2026-12-19' then raise exception 'QA_FECHA_CAMBIO'; end if;
 begin
  insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,pagos_puntuales,periodo_pendiente,promo_nuevo_elegible)
  values(cid,'QA-BENEF-B2-'||cid,'QA-BENEF-B2-'||cid,'QA-BENEF-B2-'||cid,25,'pendiente',10,p,false);
  insert into public.cliente_servicios(id,cliente_id,servicio_id,nombre,monto,activo)
   select ca,cid,id,nombre,precio,true from public.servicios where id='73153fff-3c21-474a-8d77-5cd578128ae3';
  insert into public.cliente_servicios(id,cliente_id,servicio_id,nombre,monto,activo)
   select cb,cid,id,nombre,precio,true from public.servicios where id='5283c4de-dbb4-4062-a813-ed3b51cd094f';
  select id into strict a from public.cliente_accesos where cliente_servicio_id=ca and activo;
  select id into strict b from public.cliente_accesos where cliente_servicio_id=cb and activo;
  insert into public.goxion_calendario_accesos(cliente_acceso_id,cliente_servicio_id,cliente_id,cobertura_hasta,dia_corte,precio_centavos,estado,verificado_en)
  values (a,ca,cid,p+3+18,22,4900,'verificado',now()),(b,cb,cid,p+26,27,4500,'verificado',now())
  on conflict(cliente_acceso_id) do update set cobertura_hasta=excluded.cobertura_hasta,dia_corte=excluded.dia_corte,precio_centavos=excluded.precio_centavos,estado='verificado',verificado_en=now();
  insert into public.beneficios_programados(cliente_id,origen,origen_ref,concepto,tipo,valor,modo,periodo_inicio,prioridad,estado,activo)
  values(cid,'otro','qa-manual:'||g::text,'Descuento especial previo','monto',80,'una_vez_elegible',p,100,'programado',true) returning id into benef;
  z:=public.goxion_b2_guardar_atribuciones(cid,p,jsonb_build_array(
  jsonb_build_object('fuente','programado','referencia_id',benef,'cliente_acceso_id',a,'monto_centavos',4170,'justificacion','QA beneficio previo'),
  jsonb_build_object('fuente','programado','referencia_id',benef,'cliente_acceso_id',b,'monto_centavos',3830,'justificacion','QA beneficio previo')),'QA beneficio previo');
  r:=public.goxion_b2_activar_cliente(cid,p,true,'QA coexistencia');
  select * into strict c1 from public.goxion_b2_cargos where cliente_id=cid and periodo=p and cliente_acceso_id=a;
  r:=public.goxion_b2_aprobar_abono(cid,c1.id,100,c1.principal_pendiente_centavos,op1,'QA abono previo');
  if r->>'ok' is distinct from 'true' then raise exception 'QA_ABONO %',r;end if;
  insert into public.gamificacion(id,cliente_id,descuento,cupon_reclamado,cupon_reclamado_ciclo,cupon_reclamado_at)
  values(g,cid,10,true,1,now()) on conflict(cliente_id) do update set descuento=10,cupon_reclamado=true,cupon_reclamado_ciclo=1,cupon_reclamado_at=now();
  result:=jsonb_build_object('caso','coexistencia','anterior',(select sum(monto_aplicado) from public.beneficio_aplicaciones where beneficio_id=benef),'misiones',(select sum(ba.monto_aplicado) from public.beneficio_aplicaciones ba join public.beneficios_programados bp on bp.id=ba.beneficio_id where bp.cliente_id=cid and bp.origen='misiones'),'recibo',(select sum(monto) from public.pagos where cliente_id=cid and public.goxion_periodo_pago_canonico(periodo)=p),'credito',(select sum(valor) from public.beneficios_programados where cliente_id=cid and origen_ref like 'b2-saldo-mision:%'));
  if (result->>'anterior')::numeric is distinct from 80 or (result->>'misiones')::numeric is distinct from 7 or (result->>'recibo')::numeric is distinct from 1 or (result->>'credito')::numeric is distinct from 2.4 then raise exception 'QA_COEXISTENCIA %',result;end if;
  result:=result||jsonb_build_object('ok',true);
  raise exception 'QA_ROLLBACK' using errcode='GX901';
 exception when sqlstate 'GX901' then if sqlerrm<>'QA_ROLLBACK' then raise;end if;
 end;
 if exists(select 1 from public.clientes where id=cid) or exists(select 1 from public.pagos where cliente_id=cid) or exists(select 1 from public.beneficio_aplicaciones where cliente_id=cid) then raise exception 'QA_NO_REVERTIDO';end if;
 insert into gx_benef_qa_result values(result||jsonb_build_object('rollback',true));
end $qa$;
select resultado from gx_benef_qa_result;$extra1$; select resultado into item from gx_benef_qa_result; results:=results||jsonb_build_array(item); drop table gx_benef_qa_result; exception when others then results:=results||jsonb_build_array(jsonb_build_object('case','extra1','error',sqlerrm));end;
  raise exception 'QA_DDL_ROLLBACK' using errcode='GX902';
 exception when sqlstate 'GX902' then if sqlerrm<>'QA_DDL_ROLLBACK' then raise;end if;end;
 insert into gx_fix_results values(results);
end $outer$;
select resultado from gx_fix_results;