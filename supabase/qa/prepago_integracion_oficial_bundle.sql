-- F2/F4: paquete candidato de instalación sobre F1 oficial + calendario F2.
-- No ejecutar por separado: anexar los dos deltas de compatibilidad
-- de beneficios y Finanzas y las guardas de despliegue antes de aplicar.
-- Incluye los deltas de Codex en orden; elimina sólo el escritor QA aislado
-- (el dueño real es selección Admin) y renombra el helper privado de alta.
-- Mantiene los comentarios históricos de cada fuente para trazabilidad.
-- Activación de adquisición requiere consumidor y Edge coordinados.
-- SOURCE: supabase/qa/prepago_cartera_canonica_v1.sql
-- BORRADOR QA SOLAMENTE. No ejecutar en producción ni como migración.
-- Extensión del MISMO ledger, no un segundo escritor de dinero.
-- Identidad del cargo: (cliente, mes de vencimiento, 'prepago', adquisición).
-- Una misma adquisición puede renovarse como máximo una vez por mes.
-- El escritor canónico aún NO admite prepago; esta fase sólo verifica lectura.
alter table goxion_motor.obligaciones_v1
  drop constraint obligaciones_v1_origen_tipo_check,
  add constraint obligaciones_v1_origen_tipo_check
    check (origen_tipo in ('mensual','acceso','prepago'));
alter table goxion_motor.operaciones_contables_v1
  drop constraint operaciones_contables_v1_origen_tipo_check,
  add constraint operaciones_contables_v1_origen_tipo_check
    check (origen_tipo in ('mensual','acceso','prepago'));

create or replace function goxion_motor.cotizar_prepago_adquisicion_v1(
 p_cliente_id uuid,p_adquisicion_id uuid,p_hoy date
) returns jsonb language plpgsql stable security invoker set search_path='' as $f$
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
end $f$;
revoke all on function goxion_motor.cotizar_prepago_adquisicion_v1(uuid,uuid,date) from public,anon,authenticated;
grant execute on function goxion_motor.cotizar_prepago_adquisicion_v1(uuid,uuid,date) to service_role;

-- SOURCE: supabase/qa/prepago_acreditacion_canonica_v1.sql
-- BORRADOR QA SOLAMENTE, no es migración ni habilitación de pagos reales.
-- Despacho por nuevo origen dentro del escritor canónico existente.
-- Este candidato sólo acredita paquetes ya identificados y pagos puntuales.
-- No habilita altas, renovación tardía/mora, Edge, recibos o estado de cuenta.
create or replace function goxion_motor.aprobar_prepago_cartera_v1(
 p_cliente_id uuid,p_periodo date,p_adquisicion_id uuid,p_operation_id uuid,
 p_monto_centavos bigint,p_saldo_esperado_centavos bigint,p_fecha_pago date,
 p_puntual boolean,p_nota text,p_actor text
) returns jsonb language plpgsql security invoker set search_path='' as $f$
declare
 c public.clientes%rowtype;
 op goxion_motor.operaciones_contables_v1%rowtype;
 q jsonb; r jsonb; saldo bigint; vence date; precio bigint;
 hoy date:=(now() at time zone 'America/Mexico_City')::date;
begin
 if p_cliente_id is null or p_periodo is null or p_adquisicion_id is null or p_operation_id is null
 or p_monto_centavos is null or p_monto_centavos<=0 or p_saldo_esperado_centavos is null
 or p_monto_centavos>p_saldo_esperado_centavos or p_fecha_pago is null or not isfinite(p_fecha_pago)
 or p_puntual is distinct from true or p_actor is distinct from 'admin:prepago-v1'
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
 if vence is null or p_fecha_pago<>vence then raise exception 'PREPAGO_FECHA_REQUIERE_CONCILIACION';end if;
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
 saldo-p_monto_centavos,p_fecha_pago,true,p_nota,p_actor,r);
 -- Reconciliar el saldo y la cobertura después de acreditar, en la misma
 -- transacción. Se suma sólo un paquete si quedó íntegramente liquidado.
 q:=goxion_motor.cotizar_prepago_adquisicion_v1(p_cliente_id,p_adquisicion_id,p_fecha_pago);
 r:=r||jsonb_build_object('cobertura_pagada_hasta',q->'cobertura_pagada_hasta',
  'proximo_cobro',q->'proximo_cobro','ciclos_liquidados',q->'ciclos_liquidados');
 update goxion_motor.operaciones_contables_v1 set respuesta=r where operation_id=p_operation_id;
 return r;
end $f$;
revoke all on function goxion_motor.aprobar_prepago_cartera_v1(uuid,date,uuid,uuid,bigint,bigint,date,boolean,text,text) from public,anon,authenticated;
grant execute on function goxion_motor.aprobar_prepago_cartera_v1(uuid,date,uuid,uuid,bigint,bigint,date,boolean,text,text) to service_role;

-- No sustituir la definición privada del dueño V1. En una transacción
-- exclusivamente QA se inserta una rama en el punto exacto de despacho.
do $patch$
declare f text; old text; new text;
begin
 select pg_get_functiondef('goxion_motor.aprobar_con_efectos_v1(uuid,date,text,uuid,uuid,bigint,bigint,date,boolean,text,text)'::regprocedure) into f;
 old:=substring(f from E'begin\n[ ]*if p_cliente_id is null or p_periodo is null or p_origen_tipo not in');
 if old is null or length(f)-length(replace(f,old,''))<>length(old)
 then raise exception 'PREPAGO_OWNER_DELTA_FAILED';end if;
 new:='begin'||E'\n'||$delta$ if p_origen_tipo='prepago' then
  return goxion_motor.aprobar_prepago_cartera_v1(p_cliente_id,p_periodo,p_origen_id,p_operation_id,
    p_monto_centavos,p_saldo_esperado_centavos,p_fecha_snapshot,p_puntual,p_nota,p_actor);
 end if;
 $delta$||substring(old from position('if p_cliente_id' in old));
 execute replace(f,old,new);
end $patch$;

-- Idempotency is global, but a replay never changes operation domain:
-- ordinary monthly/B2 flow must not return a prepaid receipt as its own.
do $patch$
declare f text; old text:='if previo.cliente_id is distinct from p_cliente_id';
begin
 select pg_get_functiondef('public.goxion_admin_pago_externo_v1(uuid,date,bigint,date,text,uuid,boolean)'::regprocedure) into f;
 if length(f)-length(replace(f,old,''))<>length(old)
 then raise exception 'PREPAGO_ADMIN_REPLAY_DELTA_FAILED';end if;
 execute replace(f,old,'if previo.resultado->>''origen_tipo''=''prepago'' or previo.cliente_id is distinct from p_cliente_id');
end $patch$;

-- SOURCE: supabase/qa/prepago_caja_canonica_v1.sql
-- BORRADOR QA. El recibo mensual legacy se deduplica sólo contra una
-- acreditación mensual/B2 de ese periodo, nunca contra un paquete cerrado.
-- La operación prepago ya está incluida en la primera rama del flujo.
do $patch$
declare f text; old text:='and o.saldo_resultante_centavos=0)';
begin
 select pg_get_functiondef('public.goxion_finanzas_resumen_v1(date)'::regprocedure) into f;
 if length(f)-length(replace(f,old,''))<>length(old)
 then raise exception 'PREPAGO_CAJA_OWNER_DELTA_FAILED'; end if;
 execute replace(f,old,'and o.saldo_resultante_centavos=0 and o.origen_tipo in (''mensual'',''acceso''))');
end $patch$;

-- SOURCE: supabase/qa/prepago_adquisicion_real_v1.sql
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

create or replace function goxion_motor.admin_adquirir_prepago_v1(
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
revoke all on function goxion_motor.admin_adquirir_prepago_v1(uuid,uuid,date,integer,uuid) from public,anon,authenticated;
grant execute on function goxion_motor.admin_adquirir_prepago_v1(uuid,uuid,date,integer,uuid) to service_role;

-- SOURCE: supabase/qa/prepago_b2_aislamiento_v1.sql
-- QA ONLY. A prepaid acquisition is an independent obligation, not another
-- monthly access in B2. Its identity is the acquisition, not a calendar row.
-- Run after A1–A3 and prepago_adquisicion_real_v1.sql. Exact version guards.
do $patch$
declare f text; sig text; n integer; actual int; old text; row record;
begin
 for row in select * from (values
  ('public.goxion_b2_iniciar_ciclo(uuid,date)',4),
  ('public.goxion_hibrido_plan_transicion_v1(uuid,date)',2),
  ('public.goxion_hibrido_estado_compatibilidad_v1(uuid,date)',1),
  ('public.goxion_b2_previsualizar_renovaciones(uuid,date)',1),
  ('public.goxion_b2_preparar_renovacion_anticipada_v1(uuid)',4),
  ('public.goxion_b2_desactivar_cliente(uuid,boolean,text,text)',1),
  ('goxion_motor.cerrar_ciclo_b2_ordenado_v1(uuid,uuid)',2)
 ) as t(firma,esperadas)
 loop
  f:=pg_get_functiondef(row.firma::regprocedure);
  old:='s.activo';
  actual:=(length(f)-length(replace(f,old,'')))/length(old);
  if actual<>row.esperadas then raise exception 'PREPAGO_B2_ANCLA % (%)',row.firma,actual;end if;
  execute replace(f,old,old||' and not goxion_motor.es_contrato_prepago_v1(s.id)');
 end loop;
 -- Do not let the ordinary calendar writer overwrite the package anchor.
 f:=pg_get_functiondef('public.goxion_guardar_calendario_contrato_borrador(uuid,jsonb,text)'::regprocedure);
 old:='  select id,cliente_id,monto,activo into contrato';
 if length(f)-length(replace(f,old,''))<>length(old) then raise exception 'PREPAGO_CALENDARIO_ANCLA';end if;
 execute replace(f,old,$a$  if goxion_motor.es_contrato_prepago_v1(p_cliente_servicio_id) then
    raise exception 'PREPAGO_FECHA_PERTENECE_AL_PAQUETE';
  end if;
$a$||old);
 -- Remove the temporary QA-only block once B2 ordinary owners ignore package contracts.
 f:=pg_get_functiondef('goxion_motor.admin_adquirir_prepago_v1(uuid,uuid,date,integer,uuid)'::regprocedure);
 n:=position(' if exists(select 1 from public.goxion_b2_ciclos where cliente_id=p_cliente_id)' in f);
 if n=0 or position('PREPAGO_B2_INTEGRACION_QA_PENDIENTE' in f)<=n then raise exception 'PREPAGO_B2_ADQUISICION_ANCLA';end if;
 old:=substring(f from n for position('PREPAGO_B2_INTEGRACION_QA_PENDIENTE' in f)+length('PREPAGO_B2_INTEGRACION_QA_PENDIENTE'';end if;')-n);
 if old is null or position('PREPAGO_B2_INTEGRACION_QA_PENDIENTE' in old)=0 or position(' if exists(select 1 from public.goxion_b2_ciclos' in old)<>1
  or length(f)-length(replace(f,old,''))<>length(old) then raise exception 'PREPAGO_B2_ADQUISICION_ANCLA';end if;
 execute replace(f,old,'');
end $patch$;

-- SOURCE: supabase/qa/prepago_captura_comun_v1.sql
-- QA ONLY: compose package obligations into the SAME Admin selection quote
-- and evidence writer. No independent production payment entry point.
-- Prerequisites: A1-A3, acquisition, B2 isolation and prepago ledger modules.
create or replace function goxion_motor.cotizar_prepagos_admin_v1(p_cliente uuid,p_fecha date)
returns jsonb language plpgsql stable security invoker set search_path='' as $f$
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
end $f$;
revoke all on function goxion_motor.cotizar_prepagos_admin_v1(uuid,date) from public,anon,authenticated;
grant execute on function goxion_motor.cotizar_prepagos_admin_v1(uuid,date) to service_role;

-- A package isn't postpaid credit: on a later collection date, don't invent
-- mora or coverage before receipt. Keep the contractual anchor and actual
-- punctuality; allow late/partial collection without a fake monthly receipt.
do $patch$
declare f text; old text; new text; pares text[][]; i integer;
begin
 f:=pg_get_functiondef('goxion_motor.aprobar_prepago_cartera_v1(uuid,date,uuid,uuid,bigint,bigint,date,boolean,text,text)'::regprocedure);
 pares:=array[
 array['or p_puntual is distinct from true','or p_puntual is null'],
 array[ $a$if vence is null or p_fecha_pago<>vence then raise exception 'PREPAGO_FECHA_REQUIERE_CONCILIACION';end if;$a$,
        $a$if vence is null or p_fecha_pago<vence or p_puntual is distinct from (p_fecha_pago<=vence) then raise exception 'PREPAGO_FECHA_REQUIERE_CONCILIACION';end if;$a$],
 array['saldo-p_monto_centavos,p_fecha_pago,true,p_nota,p_actor,r);','saldo-p_monto_centavos,p_fecha_pago,p_puntual,p_nota,p_actor,r);']
 ];
 for i in 1..array_length(pares,1) loop
  old:=pares[i][1];new:=pares[i][2];
  if length(f)-length(replace(f,old,''))<>length(old) then raise exception 'PREPAGO_PAGO_FECHA_ANCLA_%',i;end if;
  f:=replace(f,old,new);
 end loop;
 execute f;
 -- Extend the existing quote: preserve the previous ordinary path, allowing only
 -- absence-of-balance/period to fall back to a genuinely due package.
 f:=pg_get_functiondef('public.goxion_admin_cotizar_pago_externo_seleccion_v1(uuid,date,date)'::regprocedure);
 old:='declare q jsonb; items jsonb;';
 new:=old||' prepagos jsonb; extras jsonb; opciones jsonb; actual date; total_extra bigint; otro jsonb;';
 if length(f)-length(replace(f,old,''))<>length(old) then raise exception 'PREPAGO_COTIZADOR_DECL_ANCLA';end if;
 f:=replace(f,old,new);
 old:='q:=public.goxion_admin_periodos_pago_v1(p_cliente_id,p_fecha_pago,p_periodo);';
 new:=$a$if p_fecha_pago is null or p_fecha_pago>(now() at time zone 'America/Mexico_City')::date then raise exception 'FIN_FECHA_PAGO_INVALIDA';end if;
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
 end;$a$;
 if length(f)-length(replace(f,old,''))<>length(old) then raise exception 'PREPAGO_COTIZADOR_FUENTE_ANCLA';end if;
 f:=replace(f,old,new);
 old:=$a$return q||jsonb_build_object('modo_captura','seleccion_v1','obligaciones',items);$a$;
 new:=$a$actual:=(q->>'periodo')::date;
 select coalesce(jsonb_agg(value order by value->>'vencimiento',value->>'origen_id'),'[]'::jsonb),
 coalesce(sum((value->>'saldo_pendiente_centavos')::bigint),0) into extras,total_extra
 from jsonb_array_elements(prepagos) where (value->>'periodo')::date=actual;
 select coalesce(jsonb_agg(jsonb_build_object('periodo',p,'seleccionado',p=actual) order by p),'[]'::jsonb) into opciones
 from (select (value->>'periodo')::date p from jsonb_array_elements(q->'periodos_disponibles')
       union select (value->>'periodo')::date from jsonb_array_elements(prepagos)) z;
 return q||jsonb_build_object('modo_captura','seleccion_v1','obligaciones',items||extras,
  'periodos_disponibles',opciones,'total_pendiente_centavos',(q->>'total_pendiente_centavos')::bigint+total_extra);$a$;
 if length(f)-length(replace(f,old,''))<>length(old) then raise exception 'PREPAGO_COTIZADOR_RESULTADO_ANCLA';end if;
 execute replace(f,old,new);

 -- Extend the audited batch, not the QA wrapper or a separate cash writer.
 f:=pg_get_functiondef('public.goxion_admin_pago_externo_seleccion_v1(uuid,date,date,text,uuid,boolean,jsonb)'::regprocedure);
 pares:=array[
 array[$a$not in ('mensual','acceso')$a$,$a$not in ('mensual','acceso','prepago')$a$],
 array[$a$q->>'modo' not in ('mensual','multifecha')$a$,$a$q->>'modo' not in ('mensual','multifecha','prepago')$a$],
 array[$a$r:=goxion_motor.aprobar_con_efectos_v1(p_cliente_id,p_periodo,item->>'origen_tipo',(item->>'origen_id')::uuid,$a$,$a$if item->>'origen_tipo'='prepago' then
 perform set_config('goxion.prepago_atestacion',p_cliente_id::text||'|'||(item->>'origen_id')||'|'||op::text||'|'||p_fecha_pago::text,true);
end if;
r:=goxion_motor.aprobar_con_efectos_v1(p_cliente_id,p_periodo,item->>'origen_tipo',(item->>'origen_id')::uuid,$a$],
 array[$a$'Comprobante recibido por Admin: '||nota,'admin:pago-externo-v1');$a$,$a$case when item->>'origen_tipo'='prepago' then nota else 'Comprobante recibido por Admin: '||nota end,
case when item->>'origen_tipo'='prepago' then 'admin:prepago-v1' else 'admin:pago-externo-v1' end);
perform set_config('goxion.prepago_atestacion','',true);$a$],
 array[$a$aplicada:=case when item->>'origen_tipo'='acceso'$a$,$a$aplicada:=case when item->>'origen_tipo'='prepago' then 0 when item->>'origen_tipo'='acceso'$a$]
 ];
 for i in 1..array_length(pares,1) loop
  old:=pares[i][1];new:=pares[i][2];
  if length(f)-length(replace(f,old,''))<>length(old) then raise exception 'PREPAGO_CAPTURA_ANCLA_%',i;end if;
  f:=replace(f,old,new);
 end loop;
 execute f;
 -- Do not let the old full-payment endpoint replay a multi-assignment receipt.
 f:=pg_get_functiondef('public.goxion_admin_pago_externo_v1(uuid,date,bigint,date,text,uuid,boolean)'::regprocedure);
 old:=$a$if previo.resultado->>'origen_tipo'='prepago' or$a$;
 if length(f)-length(replace(f,old,''))<>length(old) then raise exception 'PREPAGO_REPLAY_ANCLA';end if;
 execute replace(f,old,old||$a$ previo.resultado ? 'asignaciones' or$a$);
end $patch$;

-- Same ledger, distinct origin namespaces: ordinary snapshots must never
-- count prepayments as extra monthly obligations, irrespective of batch order.
do $patch$
declare f text; old text;
begin
 f:=pg_get_functiondef('goxion_motor.sincronizar_obligaciones_periodo_v1(uuid,date,date)'::regprocedure);
 old:='where cliente_id=p_cliente_id and periodo=v_periodo;';
 if length(f)-length(replace(f,old,''))<>length(old) then raise exception 'PREPAGO_SNAPSHOT_ANCLA';end if;
 execute replace(f,old,'where cliente_id=p_cliente_id and periodo=v_periodo and origen_tipo in (''mensual'',''acceso'');');
 f:=pg_get_functiondef('goxion_motor.aprobar_con_efectos_v1(uuid,date,text,uuid,uuid,bigint,bigint,date,boolean,text,text)'::regprocedure);
 old:='and o.fecha_snapshot=p_fecha_snapshot;';
 if length(f)-length(replace(f,old,''))<>length(old) then raise exception 'PREPAGO_ESCRITOR_SNAPSHOT_ANCLA';end if;
 execute replace(f,old,'and o.fecha_snapshot=p_fecha_snapshot and o.origen_tipo in (''mensual'',''acceso'');');
end $patch$;

-- SOURCE: supabase/qa/prepago_admin_presentacion_v1.sql
-- QA ONLY: canonical package contract and projection for Admin.
-- Public name reserved for the single existing authenticated Edge action.
create or replace function public.goxion_admin_adquirir_prepago_v1(
 p_cliente_id uuid,p_promocion_id uuid,p_fecha_contratacion date,p_operation_id uuid,p_revision integer
) returns jsonb language sql security invoker set search_path='' as $f$
 select goxion_motor.admin_adquirir_prepago_v1(p_cliente_id,p_promocion_id,p_fecha_contratacion,p_revision,p_operation_id)
        ||jsonb_build_object('modelo_cobro','prepago_v1');
$f$;
revoke all on function public.goxion_admin_adquirir_prepago_v1(uuid,uuid,date,uuid,integer) from public,anon,authenticated;
grant execute on function public.goxion_admin_adquirir_prepago_v1(uuid,uuid,date,uuid,integer) to service_role;

-- Read-only projection; preserve ordinary balance and its invariant for
-- the existing B2/legacy consumers. New consumers display the separate pack
-- rows and the explicit combined figure, never turn packs into monthly debt.
create or replace function goxion_motor.anexar_prepagos_estado_v1(p_cliente uuid,p_hoy date,p_base jsonb)
returns jsonb language plpgsql stable security invoker set search_path='' as $f$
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
end $f$;
revoke all on function goxion_motor.anexar_prepagos_estado_v1(uuid,date,jsonb) from public,anon,authenticated;
grant execute on function goxion_motor.anexar_prepagos_estado_v1(uuid,date,jsonb) to service_role;

do $patch$
declare f text; old text;
begin
 f:=pg_get_functiondef('public.goxion_hibrido_contrato_unico_v1(uuid,date)'::regprocedure);
 old:='return v_global || jsonb_build_object(';
 if length(f)-length(replace(f,old,''))<>length(old) then raise exception 'PREPAGO_ESTADO_GLOBAL_ANCLA';end if;
 f:=replace(f,old,'return goxion_motor.anexar_prepagos_estado_v1(p_cliente_id,p_hoy,v_global || jsonb_build_object(');
 old:=$a$'transicion_requiere_revision',coalesce((v_plan->>'requiere_revision')::boolean,true),
     'version','hibrido-contrato-unico-v1'
   );
 end if;$a$;
 if length(f)-length(replace(f,old,''))<>length(old) then raise exception 'PREPAGO_ESTADO_GLOBAL_CIERRE_ANCLA';end if;
 f:=replace(f,old,$a$'transicion_requiere_revision',coalesce((v_plan->>'requiere_revision')::boolean,true),
     'version','hibrido-contrato-unico-v1'
   ));
 end if;$a$);
 old:='return v_res;';
 if length(f)-length(replace(f,old,''))<>length(old) then raise exception 'PREPAGO_ESTADO_B2_ANCLA';end if;
 execute replace(f,old,'return goxion_motor.anexar_prepagos_estado_v1(p_cliente_id,p_hoy,v_res);');
end $patch$;

-- SOURCE: supabase/qa/prepago_documentos_v1.sql
-- Candidato para QA. El archivo documental lee las capturas confirmadas.
-- Conserva las referencias y el contenido de los recibos ordinarios existentes.
alter function goxion_documentos.movimientos(uuid) rename to movimientos_ordinarios;

create function goxion_documentos.capturas_paquete(p_cliente uuid)
returns table(ref text,periodo date,fecha date,centavos bigint,mora bigint,partidas jsonb,refs_ordinarias text[])
language sql stable set search_path='' as $$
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
$$;

create function goxion_documentos.movimientos(p_cliente uuid)
returns table(ref text,periodo date,fecha date,centavos bigint,concepto text,principal bigint,mora bigint)
language sql stable set search_path='' as $$
 with capturas as materialized (select * from goxion_documentos.capturas_paquete(p_cliente))
 select o.* from goxion_documentos.movimientos_ordinarios(p_cliente) o
 where not exists(select 1 from capturas c where o.ref=any(c.refs_ordinarias))
 union all
 select c.ref,c.periodo,c.fecha,c.centavos,
   case when jsonb_array_length(c.partidas)=1 then c.partidas->0->>'concepto' else 'Pago de varios conceptos' end,
   c.centavos-c.mora,c.mora from capturas c;
$$;

-- Un cierre B2 concilia sólo las aplicaciones de ese ciclo. El cierre mensual
-- guarda su saldo ordinario antes del pago. Los paquetes se suman al leer el corte.
alter function goxion_documentos.corte(uuid,date) rename to corte_ordinario;
do $patch$
declare src text; antes text;
begin
 src:=pg_get_functiondef('goxion_documentos.corte_ordinario(uuid,date)'::regprocedure);
 antes:='from goxion_documentos.movimientos(p_cliente) m';
 if length(src)-length(replace(src,antes,''))<>length(antes) then raise exception 'DOC_CIERRE_B2_INCOMPATIBLE';end if;
 execute replace(src,antes,'from goxion_documentos.movimientos_ordinarios(p_cliente) m');
 src:=pg_get_functiondef('goxion_documentos.capturar_cierre_global()'::regprocedure);
 antes:='c:=goxion_documentos.corte(new.cliente_id,p);';
 if length(src)-length(replace(src,antes,''))<>length(antes) then raise exception 'DOC_CIERRE_MENSUAL_INCOMPATIBLE';end if;
 execute replace(src,antes,'c:=goxion_documentos.corte_ordinario(new.cliente_id,p);');
 src:=pg_get_functiondef('public.goxion_documentos_preparar_v1(uuid,text,text)'::regprocedure);
 antes:=$a$v_payload:=jsonb_build_object('movimiento',to_jsonb(v_mov));$a$;
 if length(src)-length(replace(src,antes,''))<>length(antes) then raise exception 'DOC_RECIBO_INCOMPATIBLE';end if;
 execute replace(src,antes,antes||$a$
   if v_mov.ref like 'captura:%' then
     select jsonb_set(v_payload,'{movimiento,partidas}',c.partidas) into strict v_payload
     from goxion_documentos.capturas_paquete(p_cliente) c where c.ref=v_mov.ref;
   end if;$a$);
end $patch$;

create function goxion_documentos.corte(p_cliente uuid,p_periodo date)
returns jsonb language plpgsql stable set search_path='' as $$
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
end $$;

revoke all on function goxion_documentos.capturas_paquete(uuid),goxion_documentos.movimientos(uuid),
 goxion_documentos.corte(uuid,date) from public,anon,authenticated,service_role;
