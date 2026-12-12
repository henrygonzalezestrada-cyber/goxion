-- QA ONLY: independent acquisitions with immutable package terms.
-- After A1/A2/A3, independent service contracts and the prepago ledger modules.
-- This is NOT an Edge route or a release migration.
create or replace function goxion_motor.es_contrato_prepago_v1(p_contrato uuid)
returns boolean language sql stable security invoker set search_path='' as $$
 select exists(select 1 from public.promocion_adquisicion_items i
 join public.promocion_adquisiciones a on a.id=i.adquisicion_id
 where i.cliente_servicio_id=p_contrato
 and a.condiciones_snapshot->>'modelo_cobro'='prepago_v1');
$$;
revoke all on function goxion_motor.es_contrato_prepago_v1(uuid) from public,anon,authenticated;
grant execute on function goxion_motor.es_contrato_prepago_v1(uuid) to service_role;

-- Explicit guarded deltas to the existing promotion owner; no historical conversion.
do $qa_patch$
declare d text; old text; nuevo text; pares text[][]; i integer;
begin
 d:=pg_get_functiondef('public.goxion_adquirir_promocion(uuid,uuid,date,uuid,text)'::regprocedure);
 pares:=array[
 array['  select * into v_existing', $s$  if p_origen='admin:prepago-qa-v1' and (p_operation_id is null or current_setting('goxion.prepago_adquisicion',true) is distinct from p_cliente_id::text||'|'||p_promocion_id::text||'|'||p_operation_id::text||'|'||p_periodo_inicio::text) then raise exception 'PREPAGO_ADQUISICION_NO_ATESTADA';end if;
  select * into v_existing$s$],
 array['v_stock := public.goxion_promocion_disponibilidad(p_promocion_id,p_cliente_id);', $s$if p_origen='admin:prepago-qa-v1' then
    perform 1 from public.servicios sv where sv.id in(select pi.servicio_id from public.promocion_items pi where pi.promocion_id=p_promocion_id) order by sv.id for update;
  end if;
  v_stock := public.goxion_promocion_disponibilidad(p_promocion_id,case when p_origen='admin:prepago-qa-v1' then null else p_cliente_id end);$s$],
 array['v_elig := public.goxion_promocion_elegibilidad(p_cliente_id,p_promocion_id,now());',$s$if p.mecanica in ('precio_fijo','combo') and p.duracion_tipo='periodos'
    and p_origen is distinct from 'admin:prepago-qa-v1' then
    raise exception 'PREPAGO_REQUIERE_ALTA_DE_PAQUETE';
  end if;
  v_elig := public.goxion_promocion_elegibilidad(p_cliente_id,p_promocion_id,case when p_origen='admin:prepago-qa-v1' then p_periodo_inicio::timestamp at time zone 'America/Mexico_City' else now() end);$s$],
 array['if c.periodo_pendiente is not null and v_period <', $s$if p_origen is distinct from 'admin:prepago-qa-v1' and c.periodo_pendiente is not null and v_period <$s$],
 array['    select x.* into cs', $s$    if p_origen is distinct from 'admin:prepago-qa-v1' then
    select x.* into cs$s$],
 array['    for update;'||chr(10)||chr(10)||'    v_created := false;', '    for update;'||chr(10)||'    end if;'||chr(10)||chr(10)||'    v_created := false;'],
 array['cliente_id,servicio_id,nombre,monto,correo_login,perfil_nombre,perfil_pin,activo', 'cliente_id,servicio_id,nombre,monto,correo_login,perfil_nombre,perfil_pin,activo,alta_independiente'],
 array[$s$p_cliente_id,s.id,s.nombre,s.precio,'','','',true$s$, $s$p_cliente_id,s.id,s.nombre,s.precio,'','','',true,coalesce(p_origen='admin:prepago-qa-v1',false)$s$],
 array['  update public.promocion_adquisiciones'||chr(10)||'  set subtotal_normal_snapshot=', $s$  if p_origen='admin:prepago-qa-v1' then
    v_normal_total:=v_normal_total*v_periods_total;
    v_offer_total:=v_package_total;
    v_saving:=v_normal_total-v_offer_total;
  end if;
  update public.promocion_adquisiciones
  set condiciones_snapshot=condiciones_snapshot||case when p_origen='admin:prepago-qa-v1' then jsonb_build_object('modelo_cobro','prepago_v1','fecha_contratacion',p_periodo_inicio) else '{}'::jsonb end,
      subtotal_normal_snapshot=$s$]
 ];
 for i in 1..array_length(pares,1) loop
  old:=pares[i][1];nuevo:=pares[i][2];
  if length(d)-length(replace(d,old,''))<>length(old) then raise exception 'PREPAGO_OWNER_ANCLA_%',i;end if;
  d:=replace(d,old,nuevo);
 end loop;
 execute d;
 d:=pg_get_functiondef('public.goxion_promociones_periodo(uuid,date)'::regprocedure);
 old:='and a.estado=''activa''';
 if length(d)-length(replace(d,old,''))<>length(old) then raise exception 'PREPAGO_PROMOCION_ANCLA';end if;
 execute replace(d,old,old||' and a.condiciones_snapshot->>''modelo_cobro'' is distinct from ''prepago_v1''');
 d:=pg_get_functiondef('public.goxion_estado_cuenta_core_v1(uuid,date)'::regprocedure);
 old:='where cliente_id=p_cliente_id and activo=true';
 if length(d)-length(replace(d,old,''))<>2*length(old) then raise exception 'PREPAGO_MENSUAL_ANCLA';end if;
 execute replace(d,old,old||' and not goxion_motor.es_contrato_prepago_v1(id)');
end $qa_patch$;

create or replace function goxion_motor.admin_adquirir_prepago_qa_v1(
 p_cliente_id uuid,p_promocion_id uuid,p_fecha date,p_revision integer,p_operation_id uuid
) returns jsonb language plpgsql security invoker set search_path='' as $$
declare a public.promocion_adquisiciones%rowtype; p public.promociones_catalogo%rowtype;
 r jsonb; hoy date:=(now() at time zone 'America/Mexico_City')::date;
begin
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
 if exists(select 1 from public.goxion_b2_ciclos where cliente_id=p_cliente_id)
 or exists(select 1 from public.goxion_b2_regimen_cliente where cliente_id=p_cliente_id and activo)
 then raise exception 'PREPAGO_B2_INTEGRACION_QA_PENDIENTE';end if;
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
end $$;
revoke all on function goxion_motor.admin_adquirir_prepago_qa_v1(uuid,uuid,date,integer,uuid) from public,anon,authenticated;
grant execute on function goxion_motor.admin_adquirir_prepago_qa_v1(uuid,uuid,date,integer,uuid) to service_role;
