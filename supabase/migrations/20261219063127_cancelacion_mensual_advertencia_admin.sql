-- Baja mensual verificada: advertencia, no bloqueo. Preservar el registro del cierre e idempotencia.
-- GOXION: vista previa de baja integral. Solo lectura; no concede una baja.
create or replace function public.goxion_admin_prever_baja_cuenta_v1(
  p_cliente_id uuid
) returns jsonb
language plpgsql stable security invoker
set search_path = ''
as $preflight$
declare
  v_hoy date := (statement_timestamp() at time zone 'America/Mexico_City')::date;
  v_pago_en_revision boolean;
  v_estado_cuenta text;
  v_advertencias text[] := array[]::text[];
  v_servicios jsonb;
  v_accesos bigint;
  v_accesos_revision jsonb;
  v_estado jsonb;
  v_saldo numeric;
  v_exigible numeric;
  v_fuente text;
  v_bloqueos text[] := array[]::text[];
begin
  if p_cliente_id is null then
    raise exception 'BAJA_CUENTA_DATOS_INVALIDOS';
  end if;
  select coalesce(c.pago_en_revision,false),c.estado::text into v_pago_en_revision,v_estado_cuenta
    from public.clientes c where c.id=p_cliente_id;
  if not found then raise exception 'BAJA_CUENTA_CLIENTE_NO_EXISTE'; end if;

  select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'nombre',s.nombre,
        'revision',s.updated_at,'precio_registrado_centavos',case when s.monto>=0 then round(s.monto::numeric*100) else null end)
      order by s.nombre,s.id), '[]'::jsonb)
    into v_servicios
    from public.cliente_servicios s where s.cliente_id=p_cliente_id and s.activo is true;
  select count(*),coalesce(jsonb_agg(jsonb_build_array(a.id,a.updated_at) order by a.id),'[]'::jsonb)
    into v_accesos,v_accesos_revision from public.cliente_accesos a
    where a.cliente_id=p_cliente_id and a.activo is true;

  v_estado:=public.goxion_hibrido_contrato_unico_v1(p_cliente_id,v_hoy);
  v_fuente:=v_estado->>'fuente_saldo';
  if v_estado->>'ok' is distinct from 'true'
    or v_estado->>'publicable' is distinct from 'true'
    or v_estado->>'cliente_id' is distinct from p_cliente_id::text
    or v_estado->>'fuente_financiera' is distinct from 'supabase:goxion_hibrido_contrato_unico_v1'
    or coalesce(v_fuente,'') not in ('global_legacy','obligaciones_b2')
    or coalesce(v_estado->>'total_pendiente_centavos','') !~ '^[0-9]{1,15}$'
    or (v_fuente='obligaciones_b2' and coalesce(v_estado->>'total_exigible_centavos','') !~ '^[0-9]{1,15}$')
  then
    v_bloqueos:=array_append(v_bloqueos,'SALDO_SIN_VERIFICAR');
  else
    v_saldo:=(v_estado->>'total_pendiente_centavos')::numeric;
    if v_fuente='obligaciones_b2' then
      v_exigible:=(v_estado->>'total_exigible_centavos')::numeric;
      if v_exigible>v_saldo then
        v_saldo:=null; v_exigible:=null;
        v_bloqueos:=array_append(v_bloqueos,'SALDO_SIN_VERIFICAR');
      elsif v_exigible>0 then
        v_bloqueos:=array_append(v_bloqueos,'ADEUDO_A_REVISAR');
      end if;
    elsif v_saldo>0 then
      -- Un saldo mensual verificado no impide cerrar el contrato. Se conserva
      -- como fotografía al cierre, sin acreditación ni afirmar que es deuda devengada.
      v_advertencias:=array_append(v_advertencias,'SALDO_MENSUAL_A_REVISAR');
    end if;
  end if;

  if v_pago_en_revision or v_estado->>'pago_en_revision'='true' or exists (
    select 1 from public.goxion_b2_comprobantes b
      where b.cliente_id=p_cliente_id and b.estado='reportado'
  ) then
    v_bloqueos:=array_append(v_bloqueos,'COMPROBANTE_EN_REVISION');
  end if;
  if exists (select 1 from public.pagos_parciales p
      where p.cliente_id=p_cliente_id and p.activo is true)
    or exists (select 1 from public.goxion_b2_abonos_aprobados p
      join public.goxion_b2_cargos g on g.id=p.cargo_id
      join public.goxion_b2_ciclos c on c.id=g.ciclo_id
      where c.cliente_id=p_cliente_id and c.estado='pendiente' and g.liquidado is false)
  then
    v_bloqueos:=array_append(v_bloqueos,'ABONO_A_CONCILIAR');
  end if;
  if exists (select 1 from public.goxion_b2_prorrogas p
      join public.goxion_b2_cargos g on g.id=p.cargo_id
      where p.cliente_id=p_cliente_id and g.liquidado is false
        and p.estado in ('solicitada','pendiente','aprobada','activo'))
    or exists (select 1 from public.acuerdos_cobro a
      where a.cliente_id=p_cliente_id and a.estado in ('solicitada','pendiente','aprobada','activo','activa'))
  then
    v_bloqueos:=array_append(v_bloqueos,'PRORROGA_A_REVISAR');
  end if;
  if (coalesce(v_estado->>'total_prepago_pendiente_centavos','0')<>'0')
    or exists (select 1 from public.promocion_adquisiciones p
      where p.cliente_id=p_cliente_id and p.estado='activa'
        and p.condiciones_snapshot @> '{"modelo_cobro":"prepago_v1"}'::jsonb)
  then
    v_bloqueos:=array_append(v_bloqueos,'PREPAGO_A_REVISAR');
  end if;
  if exists (select 1 from public.solicitudes_cancelacion s
      where s.cliente_id=p_cliente_id and s.estado in ('solicitada','aprobada'))
  then
    v_bloqueos:=array_append(v_bloqueos,'BAJA_INDIVIDUAL_ABIERTA');
  end if;
  if jsonb_array_length(v_servicios)=0 then
    v_bloqueos:=array_append(v_bloqueos,case when v_accesos>0 then 'ACCESOS_SIN_CONTRATO' else 'SIN_SERVICIOS_ACTIVOS' end);
  end if;

  -- No se etiqueta saldo como histórico ni proyectado si el motor no lo distingue.
  -- El efecto $0 solo representa futuras renovaciones después de una baja confirmada.
  return jsonb_build_object('ok',true,'solo_lectura',true,'cliente_id',p_cliente_id,
    'fecha_efectiva_simulada',v_hoy,'servicios',v_servicios,
    'accesos_activos',v_accesos,'accesos_revision',v_accesos_revision,'fuente_saldo',v_fuente,
    'saldo_ordinario_actual_centavos',v_saldo,'saldo_exigible_b2_centavos',v_exigible,
    'estado_cuenta',v_estado_cuenta,'periodo_saldo',v_estado->>'periodo',
    'renovaciones_tras_baja_centavos',0,'bloqueos',to_jsonb(v_bloqueos),'advertencias',to_jsonb(v_advertencias));
end $preflight$;

revoke all on function public.goxion_admin_prever_baja_cuenta_v1(uuid) from public,anon,authenticated;
grant execute on function public.goxion_admin_prever_baja_cuenta_v1(uuid) to service_role;

-- Ejecutar únicamente por el gateway autenticado de Admin. Una transacción.
create or replace function public.goxion_admin_ejecutar_baja_cuenta_v1(
 p_cliente_id uuid, p_operacion_id uuid, p_vista jsonb, p_actor text
) returns jsonb language plpgsql security invoker set search_path='' as $fn$
declare
 v_vista jsonb;
 v_despues jsonb;
 v_resultado jsonb;
 v_ciclos jsonb:='[]'::jsonb;
 v_cargos jsonb:='[]'::jsonb;
 v_ciclo uuid;
 v_periodo date;
 v_servicios integer;
 v_hoy date:=(statement_timestamp() at time zone 'America/Mexico_City')::date;
begin
 if p_cliente_id is null or p_operacion_id is null
   or jsonb_typeof(p_vista) is distinct from 'object'
   or length(btrim(coalesce(p_actor,''))) not between 3 and 120 then
   raise exception 'BAJA_CUENTA_DATOS_INVALIDOS';
 end if;

 perform 1 from public.clientes where id=p_cliente_id for update;
 if not found then raise exception 'BAJA_CUENTA_CLIENTE_NO_EXISTE'; end if;
 select a.despues->'resultado' into v_resultado
 from public.goxion_b2_auditoria a
 where a.cliente_id=p_cliente_id and a.entidad_id=p_operacion_id
   and a.despues->>'tipo'='baja_integral_admin_v1';
 if found then return v_resultado || jsonb_build_object('repetida',true); end if;

 perform 1 from public.cliente_servicios where cliente_id=p_cliente_id and activo order by id for update;
 perform 1 from public.cliente_accesos where cliente_id=p_cliente_id and activo order by id for update;
 perform 1 from public.goxion_b2_regimen_cliente where cliente_id=p_cliente_id for update;
 perform 1 from public.goxion_b2_ciclos where cliente_id=p_cliente_id and estado='pendiente' order by id for update;
 perform 1 from public.goxion_b2_cargos g join public.goxion_b2_ciclos c on c.id=g.ciclo_id
 where c.cliente_id=p_cliente_id and c.estado='pendiente' order by g.id for update of g;

 v_vista:=public.goxion_admin_prever_baja_cuenta_v1(p_cliente_id);
 if v_vista is distinct from p_vista then raise exception 'BAJA_CUENTA_VISTA_CAMBIO'; end if;
 if v_vista->'bloqueos' is distinct from '[]'::jsonb then raise exception 'BAJA_CUENTA_REQUIERE_REVISION'; end if;

 -- Misma regla que la baja individual: preservar todo ciclo con movimientos.
 -- Adicionalmente, solo son retirables vencimientos estrictamente futuros.
 for v_ciclo,v_periodo in select id,periodo from public.goxion_b2_ciclos
   where cliente_id=p_cliente_id and estado='pendiente'
 loop
   if exists(select 1 from public.goxion_b2_cargos g where g.ciclo_id=v_ciclo
       and (g.liquidado or g.fecha_vencimiento<=v_hoy or g.mora_generada_centavos>0
         or g.mora_pendiente_centavos>0 or g.descuento_comercial_centavos>0))
    or exists(select 1 from public.goxion_b2_abonos_aprobados a
       join public.goxion_b2_cargos g on g.id=a.cargo_id where g.ciclo_id=v_ciclo)
    or exists(select 1 from public.goxion_b2_comprobantes b where b.ciclo_id=v_ciclo)
    or exists(select 1 from public.goxion_b2_comprobante_aplicaciones a
       join public.goxion_b2_cargos g on g.id=a.cargo_id where g.ciclo_id=v_ciclo)
    or exists(select 1 from public.goxion_b2_prorrogas p where p.ciclo_id=v_ciclo)
    or exists(select 1 from public.goxion_b2_f4_eventos e where e.ciclo_id=v_ciclo)
    or exists(select 1 from public.goxion_b2_atribuciones_comerciales a
       where a.cliente_id=p_cliente_id and a.periodo=v_periodo)
    or exists(select 1 from public.pagos p where p.cliente_id=p_cliente_id and p.estado='pagado'
       and public.goxion_periodo_pago_canonico(p.periodo)=v_periodo)
    or exists(select 1 from public.pagos_parciales p where p.cliente_id=p_cliente_id and p.activo)
   then raise exception 'BAJA_CUENTA_CICLO_CON_MOVIMIENTOS'; end if;
   select v_ciclos||jsonb_build_array(to_jsonb(c)) into v_ciclos from public.goxion_b2_ciclos c where c.id=v_ciclo;
   select v_cargos||coalesce(jsonb_agg(to_jsonb(g) order by g.id),'[]'::jsonb)
     into v_cargos from public.goxion_b2_cargos g where g.ciclo_id=v_ciclo;
   delete from public.goxion_b2_cargos where ciclo_id=v_ciclo;
   delete from public.goxion_b2_ciclos where id=v_ciclo;
 end loop;

 -- Conservar la cuenta, sus accesos y contratos históricos: solo cambia su vigencia.
 update public.cliente_accesos set activo=false,updated_at=now() where cliente_id=p_cliente_id and activo;
 update public.cliente_servicios set activo=false,updated_at=now() where cliente_id=p_cliente_id and activo;
 get diagnostics v_servicios=row_count;
 if v_servicios<>jsonb_array_length(v_vista->'servicios')
   or exists(select 1 from public.cliente_servicios where cliente_id=p_cliente_id and activo)
   or exists(select 1 from public.cliente_accesos where cliente_id=p_cliente_id and activo) then
   raise exception 'BAJA_CUENTA_SERVICIOS_CAMBIARON';
 end if;
 v_despues:=public.goxion_b2_desactivar_cliente(p_cliente_id,true,p_actor,'baja integral de cuenta');
 if v_despues->>'regimen_activo' is distinct from 'false' then raise exception 'BAJA_CUENTA_B2_NO_CONCILIADO'; end if;

 -- Si la fuente canónica todavía calcula algún importe, revierte todo.
 v_despues:=public.goxion_hibrido_contrato_unico_v1(p_cliente_id,v_hoy);
 if v_despues->>'ok' is distinct from 'true' or v_despues->>'publicable' is distinct from 'true'
   or v_despues->>'total_pendiente_centavos' is distinct from '0'
   or coalesce(v_despues->>'total_prepago_pendiente_centavos','0')<>'0' then
   raise exception 'BAJA_CUENTA_SALDO_POSTERIOR_NO_CONCILIADO';
 end if;

 v_resultado:=jsonb_build_object('ok',true,'repetida',false,'cliente_id',p_cliente_id,
   'operacion_id',p_operacion_id,'fecha_efectiva',v_hoy,'servicios_desactivados',v_servicios,
   'renovaciones_tras_baja_centavos',0,
   'saldo_registrado_al_cierre_centavos',v_vista->'saldo_ordinario_actual_centavos',
   'periodo_saldo_al_cierre',v_vista->'periodo_saldo','retiro_externo','pendiente_manual');
 insert into public.goxion_b2_auditoria(accion,antes,cliente_id,despues,entidad,entidad_id,ocurrido_en)
 values('actualizar',jsonb_build_object('vista',v_vista,'ciclos_proyectados',v_ciclos,'cargos_proyectados',v_cargos),
    p_cliente_id,jsonb_build_object('tipo','baja_integral_admin_v1','actor',p_actor,'resultado',v_resultado),
    'obligacion',p_operacion_id,now());
 return v_resultado;
end $fn$;

revoke all on function public.goxion_admin_ejecutar_baja_cuenta_v1(uuid,uuid,jsonb,text) from public,anon,authenticated;
grant execute on function public.goxion_admin_ejecutar_baja_cuenta_v1(uuid,uuid,jsonb,text) to service_role;
