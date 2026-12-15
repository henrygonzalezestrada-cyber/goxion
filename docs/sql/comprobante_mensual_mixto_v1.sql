-- F3/F4: recepción y aprobación mensual de alcance con prepago.
-- No duplica el escritor contable. Reutiliza comprobantes mensuales,
-- confirmación de entrega F0 y captura canónica Admin por selección.
-- Funciones no conectadas a Edge aún; gate de contratación sigue cerrado.
-- B2, comprobantes de distintos periodos y abonos mixtos no son esta ruta.
alter table public.goxion_comprobantes_mensuales_envios_v1
 add column aprobado_operation_id uuid unique,
 add column aprobado_en timestamptz,
 add column resultado_aprobacion jsonb,
 add constraint comprobante_mensual_aprobacion_consistente check (
   (aprobado_operation_id is null and aprobado_en is null and resultado_aprobacion is null)
   or (aprobado_operation_id is not null and aprobado_en is not null and resultado_aprobacion is not null and estado='confirmado')
 );

create function public.goxion_comprobante_mensual_iniciar_mixto_v1(
 p_cliente uuid,p_hash text,p_periodo date,p_seleccion jsonb,p_monto_centavos bigint
) returns jsonb language plpgsql security invoker set search_path='' as $f$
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
    if c.periodo_pendiente is distinct from p_periodo then raise exception 'COMPROBANTE_PERIODO_CAMBIO';end if;
    return jsonb_build_object('ok',true,'repetido',true,'id',r.id,'periodo',r.periodo,'monto_centavos',r.monto_esperado_centavos);
   end if;
   if r.estado in ('enviando','incierto') then return jsonb_build_object('ok',false,'codigo','COMPROBANTE_ENTREGA_POR_CONCILIAR','id',r.id);end if;
 end if;
 if c.periodo_pendiente is distinct from p_periodo or coalesce(c.pago_en_revision,false) then raise exception 'COMPROBANTE_ALCANCE_NO_DISPONIBLE';end if;
 if exists(select 1 from public.goxion_comprobantes_mensuales_envios_v1 e where e.cliente_id=p_cliente and e.periodo=p_periodo and e.estado in ('enviando','incierto'))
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
end $f$;

create function public.goxion_admin_aprobar_comprobante_mensual_mixto_v1(
 p_cliente uuid,p_reporte uuid,p_operacion uuid,p_monto_centavos bigint,p_fecha_pago date,p_nota text,p_confirmado boolean
) returns jsonb language plpgsql security invoker set search_path='' as $f$
declare c public.clientes%rowtype; r public.goxion_comprobantes_mensuales_envios_v1%rowtype; res jsonb; nota text;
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
 if r.aprobado_operation_id is not null then
   if r.aprobado_operation_id is distinct from p_operacion or r.monto_esperado_centavos is distinct from p_monto_centavos
   or not exists(select 1 from public.goxion_admin_pagos_externos_v1 e where e.operation_id=p_operacion and e.cliente_id=p_cliente and e.fecha_pago=p_fecha_pago and e.evidencia_nota=nota)
   then raise exception 'FIN_CLAVE_REUTILIZADA';end if;
   return r.resultado_aprobacion||jsonb_build_object('repetida',true);
 end if;
 if not goxion_motor.prepago_habilitado_v1() then raise exception 'PREPAGO_ACTIVACION_PENDIENTE';end if;
 if r.estado is distinct from 'confirmado' or r.referencia_externa is null or r.periodo is distinct from c.periodo_pendiente
 or c.estado='suspendido' or c.pago_en_revision is distinct from true or c.pago_revision_estado is distinct from 'revision'
 or c.pago_revision_updated_at is distinct from r.actualizado_en
 or r.monto_esperado_centavos is distinct from p_monto_centavos
 or (r.alcance_snapshot->>'monto_centavos')::bigint is distinct from p_monto_centavos
 or coalesce((r.alcance_snapshot->>'prepago_centavos')::bigint,0)<=0
 or jsonb_typeof(r.alcance_snapshot->'asignaciones') is distinct from 'array'
 or exists(select 1 from public.goxion_b2_comprobantes where cliente_id=p_cliente and estado='reportado')
 then raise exception 'COMPROBANTE_APROBACION_REQUIERE_CONCILIACION';end if;
 if exists(select 1 from public.goxion_admin_pagos_externos_v1 where operation_id=p_operacion) then raise exception 'FIN_CLAVE_REUTILIZADA';end if;
 -- Only this exact confirmed report may clear its own review, within the
 -- same transaction. If the canonical writer rejects date/saldo/terms,
 -- all changes including the review flag roll back together.
 update public.clientes set pago_en_revision=false where id=p_cliente;
 res:=public.goxion_admin_pago_externo_seleccion_v1(p_cliente,r.periodo,p_fecha_pago,nota,p_operacion,true,r.alcance_snapshot->'asignaciones');
 if res->>'ok' is distinct from 'true' or res->>'repetida' is distinct from 'false'
 or (res->>'monto_centavos')::bigint is distinct from p_monto_centavos
 or res->'asignaciones' is distinct from r.alcance_snapshot->'asignaciones' then raise exception 'FIN_PAGO_NO_CONCILIADO';end if;
 update public.goxion_comprobantes_mensuales_envios_v1 set aprobado_operation_id=p_operacion,aprobado_en=now(),resultado_aprobacion=res
 where id=r.id;
 -- A package-only payment never advances the ordinary period or streak.
 -- The ordinary writer already set its own state when included.
 if coalesce((r.alcance_snapshot->>'ordinario_centavos')::bigint,0)=0 then
  update public.clientes set pago_en_revision=false,pago_revision_estado='aprobado',pago_revision_mensaje=null,pago_revision_monto_faltante=0,pago_revision_updated_at=now()
  where id=p_cliente;
 end if;
 return res;
end $f$;
revoke all on function public.goxion_comprobante_mensual_iniciar_mixto_v1(uuid,text,date,jsonb,bigint),
 public.goxion_admin_aprobar_comprobante_mensual_mixto_v1(uuid,uuid,uuid,bigint,date,text,boolean) from public,anon,authenticated;
grant execute on function public.goxion_comprobante_mensual_iniciar_mixto_v1(uuid,text,date,jsonb,bigint),
 public.goxion_admin_aprobar_comprobante_mensual_mixto_v1(uuid,uuid,uuid,bigint,date,text,boolean) to service_role;
