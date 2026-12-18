-- Admin only. Claim the exact pending proof and delegate to the existing
-- date-aware quote and posting functions in one transaction. No new ledger.
create function public.goxion_admin_revision_mensual_v1(
 p_cliente uuid, p_fecha date, p_reporte uuid, p_operacion uuid,
 p_monto_centavos bigint, p_nota text, p_confirmado boolean, p_asignaciones jsonb
) returns jsonb language plpgsql security invoker set search_path = '' as $$
declare
 c public.clientes%rowtype;
 r public.goxion_comprobantes_mensuales_envios_v1%rowtype;
 q jsonb; item jsonb; res jsonb; rest bigint; proof_id uuid; n int;
 nota text := btrim(coalesce(p_nota,''));
begin
 if p_cliente is null or p_fecha is null or not isfinite(p_fecha)
    or p_fecha>(now() at time zone 'America/Mexico_City')::date or p_confirmado is null then
   raise exception 'FIN_FECHA_PAGO_INVALIDA';
 end if;
 if p_confirmado then
   if p_reporte is null or p_operacion is null or p_monto_centavos is null
      or p_monto_centavos not between 1 and 1000000000 or length(nota) not between 8 and 180
      or jsonb_typeof(p_asignaciones) is distinct from 'array'
      or jsonb_array_length(p_asignaciones)<>1
      or p_asignaciones->0->>'origen_tipo' is distinct from 'mensual'
      or p_asignaciones->0->>'origen_id' is distinct from p_cliente::text
      or p_asignaciones->0->>'monto_centavos' is distinct from p_monto_centavos::text
   then raise exception 'FIN_ASIGNACIONES_INVALIDAS'; end if;
 elsif p_operacion is not null or p_monto_centavos is not null or p_asignaciones is not null then
   raise exception 'FIN_ASIGNACIONES_INVALIDAS';
 end if;
 begin
   select * into c from public.clientes where id=p_cliente for update;
   if not found then raise exception 'REVISION_MENSUAL_CAMBIO'; end if;
   if p_reporte is not null then
     select * into r from public.goxion_comprobantes_mensuales_envios_v1
       where cliente_id=c.id and id=p_reporte for update;
     if not found then raise exception 'REVISION_MENSUAL_CAMBIO'; end if;
     if p_confirmado and r.aprobado_operation_id is not null then
       res:=r.resultado_aprobacion;
       if r.aprobado_operation_id is distinct from p_operacion
          or res->>'revision' is distinct from 'mensual_v1'
          or res->>'fecha_pago' is distinct from p_fecha::text
          or res->>'nota_revision' is distinct from nota
          or res->'solicitud_asignaciones' is distinct from p_asignaciones
          or res->>'monto_centavos' is distinct from p_monto_centavos::text
       then raise exception 'FIN_CLAVE_REUTILIZADA'; end if;
       return res||jsonb_build_object('repetida',true);
     end if;
   end if;
   if c.pago_en_revision is distinct from true or c.pago_revision_estado is distinct from 'revision'
      or c.estado='suspendido' or c.pago_revision_updated_at is null
      or exists(select 1 from public.goxion_b2_comprobantes where cliente_id=c.id and estado in ('reportado','procesando_mixto'))
      or exists(select 1 from public.goxion_b2_regimen_cliente where cliente_id=c.id and activo)
      or exists(select 1 from public.goxion_comprobantes_mensuales_envios_v1 where cliente_id=c.id and estado in ('enviando','incierto'))
   then raise exception 'REVISION_MENSUAL_CAMBIO'; end if;
   select count(*),(array_agg(id))[1] into n,proof_id
     from public.goxion_comprobantes_mensuales_envios_v1
     where cliente_id=c.id and actualizado_en=c.pago_revision_updated_at
       and estado='confirmado' and aprobado_operation_id is null and referencia_externa is not null;
   if n<>1 or (p_reporte is not null and proof_id is distinct from p_reporte)
   then raise exception 'REVISION_MENSUAL_CAMBIO'; end if;
   select * into r from public.goxion_comprobantes_mensuales_envios_v1
     where id=proof_id and cliente_id=c.id and actualizado_en=c.pago_revision_updated_at
       and estado='confirmado' and aprobado_operation_id is null and referencia_externa is not null for update;
   if not found then raise exception 'REVISION_MENSUAL_CAMBIO'; end if;
   if coalesce((r.alcance_snapshot->>'prepago_centavos')::bigint,0)>0 then
     if p_confirmado then raise exception 'REVISION_MENSUAL_CAMBIO'; end if;
     return jsonb_build_object('ok',true,'cliente_id',c.id,'reporte_id',r.id,'mixto',true);
   end if;
   if r.periodo is distinct from c.periodo_pendiente or (r.alcance_snapshot is not null and (
        r.alcance_snapshot->>'modo' is distinct from 'mensual'
        or r.alcance_snapshot->>'cliente_id' is distinct from c.id::text
        or r.alcance_snapshot->>'periodo' is distinct from r.periodo::text
        or r.alcance_snapshot->>'monto_centavos' is distinct from r.monto_esperado_centavos::text
        or jsonb_array_length(r.alcance_snapshot->'asignaciones') is distinct from 1
        or r.alcance_snapshot->'asignaciones'->0->>'origen_tipo' is distinct from 'mensual'
        or r.alcance_snapshot->'asignaciones'->0->>'origen_id' is distinct from c.id::text))
   then raise exception 'REVISION_MENSUAL_CAMBIO'; end if;
   -- Same exclusive handoff as B2. Quote-only requests always roll back this claim.
   update public.clientes set pago_en_revision=false where id=c.id;
   q:=public.goxion_admin_cotizar_pago_externo_seleccion_v1(c.id,p_fecha,r.periodo);
   select count(*),(jsonb_agg(x))->0 into n,item from jsonb_array_elements(q->'obligaciones') x
      where x->>'origen_tipo'='mensual' and x->>'origen_id'=c.id::text and x->>'liquidado'='false';
   if n<>1 or q->>'ok' is distinct from 'true' or q->>'modo' is distinct from 'mensual'
      or q->>'periodo' is distinct from r.periodo::text or q->>'fecha_calculo' is distinct from p_fecha::text
      or coalesce((item->>'saldo_pendiente_centavos')::bigint,0)<=0
   then raise exception 'FIN_SALDO_O_PERIODO_DESACTUALIZADO'; end if;
   if not p_confirmado then
     res:=jsonb_build_object('ok',true,'cliente_id',c.id,'reporte_id',r.id,'periodo',r.periodo,
       'fecha_calculo',p_fecha,'monto_reportado_centavos',r.monto_esperado_centavos,
       'total_pendiente_centavos',(item->>'saldo_pendiente_centavos')::bigint,
       'obligaciones',jsonb_build_array(item),'solo_cotizacion',true);
     raise exception 'COTIZACION_SIN_CAMBIOS' using errcode='GX922';
   end if;
   if exists(select 1 from public.goxion_admin_pagos_externos_v1 where operation_id=p_operacion)
   then raise exception 'FIN_CLAVE_REUTILIZADA'; end if;
   res:=public.goxion_admin_pago_externo_seleccion_v1(c.id,r.periodo,p_fecha,
     'Comprobante mensual '||r.id::text||': '||nota,p_operacion,true,p_asignaciones);
   if res->>'ok' is distinct from 'true' or res->>'repetida' is distinct from 'false'
      or res->>'monto_centavos' is distinct from p_monto_centavos::text
      or jsonb_array_length(res->'operaciones') is distinct from 1 then raise exception 'FIN_PAGO_NO_CONCILIADO'; end if;
   select saldo_resultante_centavos into rest from goxion_motor.operaciones_contables_v1
     where operation_id=(res->'operaciones'->0->>'operation_id')::uuid and cliente_id=c.id
       and periodo=r.periodo and origen_tipo='mensual' and origen_id=c.id
       and monto_centavos=p_monto_centavos and fecha_snapshot=p_fecha;
   if rest is null or rest<0 then raise exception 'FIN_PAGO_NO_CONCILIADO'; end if;
   res:=res||jsonb_build_object('reporte_id',r.id,'revision','mensual_v1','fecha_pago',p_fecha,
      'nota_revision',nota,'solicitud_asignaciones',p_asignaciones,'saldo_periodo_centavos',rest);
   update public.goxion_comprobantes_mensuales_envios_v1 set aprobado_operation_id=p_operacion,
       aprobado_en=now(),resultado_aprobacion=res where id=r.id;
   update public.clientes set pago_en_revision=false,
       pago_revision_estado=case when rest>0 then 'incompleto' else 'aprobado' end,
       pago_revision_mensaje=case when rest>0 then nota else null end,
       pago_revision_monto_faltante=rest::numeric/100,pago_revision_updated_at=now() where id=c.id;
   update public.notificaciones_admin set leida=true where cliente_id=c.id and tipo='pago_revision' and referencia=r.id::text;
 exception when sqlstate 'GX922' then
   if sqlerrm<>'COTIZACION_SIN_CAMBIOS' or p_confirmado then raise; end if;
 end;
 return res;
end $$;

revoke all on function public.goxion_admin_revision_mensual_v1(uuid,date,uuid,uuid,bigint,text,boolean,jsonb) from public, anon, authenticated;
grant execute on function public.goxion_admin_revision_mensual_v1(uuid,date,uuid,uuid,bigint,text,boolean,jsonb) to service_role;
