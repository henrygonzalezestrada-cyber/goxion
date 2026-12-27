alter table public.promociones_catalogo add column renovacion_prepago text not null default 'mensual' check (renovacion_prepago in ('mensual','paquete_recurrente'));
do $guard$ begin
 if not exists (select 1 from pg_proc where pronamespace='goxion_motor'::regnamespace and proname='aprobar_prepago_cartera_v1' and md5(prosrc)='9058431391e2313034b155eba652892d') then raise exception 'Revisar versión de aprobar_prepago_cartera_v1'; end if;
 if not exists (select 1 from pg_proc where pronamespace='goxion_motor'::regnamespace and proname='cotizar_prepago_adquisicion_v1' and md5(prosrc)='d35e87813b235d2984e76ee090b90d99') then raise exception 'Revisar versión de cotizar_prepago_adquisicion_v1'; end if;
 if not exists (select 1 from pg_proc where pronamespace='goxion_motor'::regnamespace and proname='cotizar_prepagos_admin_v1' and md5(prosrc)='e2c1c3fa6d3f3f86142c72bd4845ffa1') then raise exception 'Revisar versión de cotizar_prepagos_admin_v1'; end if;
 if not exists (select 1 from pg_proc where pronamespace='public'::regnamespace and proname='goxion_adquirir_promocion' and md5(prosrc)='315275d6be1bd0a17620201253e2b3ff') then raise exception 'Revisar versión de goxion_adquirir_promocion'; end if;
end $guard$;

-- La tarifa ordinaria pactada es la suma mensual antes de multiplicar por N.
-- La elección explícita de un paquete recurrente conserva el calendario anterior.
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
    if v_normal_total is null or v_normal_total<=0 then raise exception 'TARIFA_NORMAL_INVALIDA'; end if;
    v_normal_total:=v_normal_total*v_periods_total;
    v_offer_total:=v_package_total;
    v_saving:=v_normal_total-v_offer_total;
  end if;
  update public.promocion_adquisiciones
  set condiciones_snapshot=condiciones_snapshot||case when p_origen='admin:prepago-qa-v1' then jsonb_build_object('modelo_cobro','prepago_v1','fecha_contratacion',p_periodo_inicio,
    'renovacion',case when to_jsonb(p)->>'renovacion_prepago'='paquete_recurrente' then 'paquete_recurrente' else 'mensual' end,
    'mensual_centavos',round(v_normal_total*100/v_periods_total)::bigint) else '{}'::jsonb end,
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
$function$
;

create function goxion_motor.ciclo_promocional_v2(inicio date, meses int, paquete bigint, mensual bigint, pagados int, hoy date, activo boolean)
returns jsonb language plpgsql immutable set search_path='' as $$
declare r jsonb; siguiente date; fin date;
begin
 if mensual is null or pagados=0 then
   return goxion_motor.cotizar_calendario_prepago_v1(inicio,meses,paquete,pagados,hoy,activo);
 end if;
 if mensual<=0 then raise exception 'TARIFA_NORMAL_INVALIDA'; end if;
 -- Anclar al día inicial, incluso si en febrero se recortó el día de corte.
 siguiente:=(inicio+make_interval(months=>meses+pagados-1))::date;
 fin:=(inicio+make_interval(months=>meses+pagados))::date;
 r:=goxion_motor.cotizar_calendario_prepago_v1(inicio,1,mensual,meses+pagados-1,hoy,activo);
 return r||jsonb_build_object('meses_por_paquete',meses,'ciclos_liquidados',pagados,
  'precio_paquete_centavos',paquete,'fase','mensual','cobertura_pagada_hasta',siguiente,
  'fin_cobertura_al_liquidar_proximo',case when activo then fin end);
end $$;
revoke all on function goxion_motor.ciclo_promocional_v2(date,int,bigint,bigint,int,date,boolean) from public,anon,authenticated;
grant execute on function goxion_motor.ciclo_promocional_v2(date,int,bigint,bigint,int,date,boolean) to service_role;
CREATE OR REPLACE FUNCTION goxion_motor.cotizar_prepago_adquisicion_v1(p_cliente_id uuid, p_adquisicion_id uuid, p_hoy date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare mensual bigint; paquete bigint;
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
 paquete:=precio;
 if a.condiciones_snapshot->>'renovacion'='mensual' then
   mensual:=(a.condiciones_snapshot->>'mensual_centavos')::bigint;
   if coalesce(mensual,0)<=0 then raise exception 'TARIFA_NORMAL_INVALIDA'; end if;
 end if;
 -- No confiar en periodos_consumidos, una fecha guardada ni el indicador
 -- liquidado por sí solos. Conciliar cada cargo con operaciones aprobadas.
 -- Cargos consecutivos, máximo uno abierto. Cualquier brecha o excedente
 -- se remite a conciliación; nunca se cobra el siguiente por inferencia.
 for b in select * from goxion_motor.obligaciones_v1
  where cliente_id=p_cliente_id and origen_tipo='prepago' and origen_id=a.id
  order by periodo
 loop
  r:=goxion_motor.ciclo_promocional_v2(inicio,meses,paquete,mensual,pagados,p_hoy,true);
  vence:=(r->>'proximo_cobro')::date;
  precio:=(r->>'importe_proximo_centavos')::bigint;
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
 r:=goxion_motor.ciclo_promocional_v2(inicio,meses,paquete,mensual,pagados,p_hoy,activo);
 precio:=(r->>'importe_proximo_centavos')::bigint;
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
end $function$
;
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
    'nombre',a.nombre_snapshot||case when q->>'fase'='mensual' then ' · mensualidad ordinaria' else ' · paquete de '||a.periodos_totales||' mes(es)' end,
    'vencimiento',vence,'base_centavos',(q->>'importe_proximo_centavos')::bigint,
    'saldo_pendiente_centavos',saldo,'mora_centavos',0,'descuento_centavos',0,'liquidado',false,
    'admite_abono',true,'admite_decision_mora',false,'cobertura_pagada_hasta',q->'cobertura_pagada_hasta'));
  end if;
 end loop;
 return v;
end $function$
;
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
 precio:=(q->>'importe_proximo_centavos')::bigint;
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
end $function$
;
