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
  select coalesce(c.pago_en_revision,false) into v_pago_en_revision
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
      -- El total mensual no separa por sí solo lo devengado de una renovación futura.
      v_bloqueos:=array_append(v_bloqueos,'SALDO_MENSUAL_A_REVISAR');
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
    'renovaciones_tras_baja_centavos',0,'bloqueos',to_jsonb(v_bloqueos));
end $preflight$;

revoke all on function public.goxion_admin_prever_baja_cuenta_v1(uuid) from public,anon,authenticated;
grant execute on function public.goxion_admin_prever_baja_cuenta_v1(uuid) to service_role;
