-- Admin: reconcile a native B2 report against actual deposit and effective date.
-- Keep original requested scope, original amount and evidence immutable.
-- Requires B2 mixed candidate migration. No activation gate change.
alter table public.goxion_b2_comprobantes drop constraint goxion_b2_comprobantes_estado_check;
alter table public.goxion_b2_comprobantes add constraint goxion_b2_comprobantes_estado_check
 check (estado in ('reportado','aprobado','rechazado')
 or (estado='procesando_mixto' and alcance_mixto_snapshot is not null)
 or (estado='procesando_seleccion' and alcance_mixto_snapshot is null));
create or replace function goxion_motor.b2_mixto_no_procesando_persistido_v1()
 returns trigger language plpgsql security invoker set search_path='' as $f$
begin
 if exists(select 1 from public.goxion_b2_comprobantes where id=new.id and estado in ('procesando_mixto','procesando_seleccion'))
 then raise exception 'B2_REVISION_SIN_RESOLVER';end if;
 return null;
end $f$;

create function goxion_motor.b2_tomar_revision_seleccion_v1(p_cliente uuid,p_reporte uuid)
 returns public.goxion_b2_comprobantes language plpgsql security invoker set search_path='' as $f$
declare c public.clientes%rowtype; r public.goxion_b2_comprobantes%rowtype;
begin
 select * into c from public.clientes where id=p_cliente for update;
 if not found or c.estado='suspendido' or c.pago_en_revision is distinct from true
 or c.pago_revision_estado is distinct from 'revision' then raise exception 'B2_REVISION_NO_DISPONIBLE';end if;
 select * into r from public.goxion_b2_comprobantes where id=p_reporte and cliente_id=p_cliente for update;
 if not found or r.estado<>'reportado' or r.alcance_mixto_snapshot is not null or r.ciclo_id is null
 or c.pago_revision_updated_at is distinct from r.creado_en
 or not public.goxion_b2_periodo_abierto_v1(p_cliente,r.periodo)
 or not exists(select 1 from public.goxion_b2_ciclos where id=r.ciclo_id and cliente_id=p_cliente and periodo=r.periodo and estado='pendiente')
 or exists(select 1 from public.goxion_b2_comprobantes where cliente_id=p_cliente and id<>r.id and estado in ('reportado','procesando_mixto','procesando_seleccion'))
 or exists(select 1 from public.goxion_comprobantes_mensuales_envios_v1 where cliente_id=p_cliente and estado in ('enviando','incierto'))
 or coalesce((public.goxion_legal_estado_acceso(p_cliente)->>'bloquea_operaciones')::boolean,false)
 then raise exception 'B2_REVISION_REQUIERE_CONCILIACION';end if;
 update public.goxion_b2_comprobantes set estado='procesando_seleccion' where id=r.id;
 update public.clientes set pago_en_revision=false where id=p_cliente;
 return r;
end $f$;
revoke all on function goxion_motor.b2_tomar_revision_seleccion_v1(uuid,uuid) from public,anon,authenticated;
grant execute on function goxion_motor.b2_tomar_revision_seleccion_v1(uuid,uuid) to service_role;

create function public.goxion_admin_cotizar_comprobante_b2_seleccion_v1(p_cliente uuid,p_reporte uuid,p_fecha date)
 returns jsonb language plpgsql security invoker set search_path='' as $f$
declare r public.goxion_b2_comprobantes%rowtype; q jsonb; rows jsonb; total bigint;
begin
 -- Roll back the temporary exclusive review claim, even on success.
 begin
  r:=goxion_motor.b2_tomar_revision_seleccion_v1(p_cliente,p_reporte);
  q:=public.goxion_admin_cotizar_pago_externo_seleccion_v1(p_cliente,p_fecha,r.periodo);
  if q->>'ok' is distinct from 'true' or q->>'modo' is distinct from 'multifecha' then raise exception 'B2_COTIZACION_NO_CONCILIADA';end if;
  select coalesce(jsonb_agg(x||jsonb_build_object('solicitado', (x->>'origen_id')::uuid=any(r.cargos_solicitados)) order by x->>'vencimiento',x->>'origen_id'),'[]'::jsonb),
    coalesce(sum((x->>'saldo_pendiente_centavos')::bigint),0) into rows,total
  from jsonb_array_elements(q->'obligaciones') x where x->>'origen_tipo'='acceso' and x->>'liquidado'='false'
    and exists(select 1 from public.goxion_b2_cargos b where b.id::text=x->>'origen_id' and b.cliente_id=p_cliente and b.ciclo_id=r.ciclo_id);
  if total<=0 then raise exception 'B2_SIN_SALDO';end if;
  q:=jsonb_build_object('ok',true,'cliente_id',p_cliente,'reporte_id',r.id,'periodo',r.periodo,
   'fecha_calculo',p_fecha,'monto_reportado_centavos',r.monto_reportado_centavos,'total_pendiente_centavos',total,
   'obligaciones',rows,'solo_cotizacion',true);
  raise exception 'REVISION_COTIZADA_REVERTIR' using errcode='GX921';
 exception when sqlstate 'GX921' then
  if sqlerrm<>'REVISION_COTIZADA_REVERTIR' then raise;end if;
 end;
 return q;
end $f$;
revoke all on function public.goxion_admin_cotizar_comprobante_b2_seleccion_v1(uuid,uuid,date) from public,anon,authenticated;
grant execute on function public.goxion_admin_cotizar_comprobante_b2_seleccion_v1(uuid,uuid,date) to service_role;

create function public.goxion_admin_aprobar_comprobante_b2_seleccion_v1(
 p_cliente uuid,p_reporte uuid,p_operacion uuid,p_fecha date,p_monto_centavos bigint,p_nota text,p_confirmado boolean,p_asignaciones jsonb
) returns jsonb language plpgsql security invoker set search_path='' as $f$
declare r public.goxion_b2_comprobantes%rowtype; c public.clientes%rowtype; res jsonb; total bigint; a jsonb; nota text; saldo bigint;
begin
 if p_cliente is null or p_reporte is null or p_operacion is null or p_fecha is null or not isfinite(p_fecha)
 or p_confirmado is distinct from true or p_monto_centavos is null or p_monto_centavos not between 1 and 100000000
 or length(btrim(coalesce(p_nota,''))) not between 10 and 190 or jsonb_typeof(p_asignaciones) is distinct from 'array'
 then raise exception 'B2_APROBACION_DATOS_INVALIDOS';end if;
 if jsonb_array_length(p_asignaciones) not between 1 and 80 then raise exception 'FIN_ASIGNACIONES_INVALIDAS';end if;
 if exists(select 1 from jsonb_array_elements(p_asignaciones) x where x->>'origen_tipo' is distinct from 'acceso'
 or coalesce(x->>'origen_id','') !~ '^[0-9a-f-]{36}$' or coalesce(x->>'monto_centavos','') !~ '^[1-9][0-9]{0,8}$')
 then raise exception 'FIN_ASIGNACIONES_INVALIDAS';end if;
 select sum((x->>'monto_centavos')::bigint) into total from jsonb_array_elements(p_asignaciones) x;
 if total is distinct from p_monto_centavos then raise exception 'FIN_ASIGNACIONES_INVALIDAS';end if;
 nota:='Comprobante B2 '||p_reporte::text||': '||btrim(p_nota);
 select * into c from public.clientes where id=p_cliente for update;
 if not found then raise exception 'FIN_CLIENTE_NO_HABILITADO';end if;
 select * into r from public.goxion_b2_comprobantes where id=p_reporte and cliente_id=p_cliente for update;
 if not found then raise exception 'COMPROBANTE_NO_EXISTE';end if;
 if r.estado='aprobado' then
  if r.aprobado_operation_id is distinct from p_operacion or r.aprobado_por is distinct from 'admin:b2-seleccion-v1'
  or r.resultado->'solicitud_asignaciones' is distinct from p_asignaciones
  or r.resultado->>'fecha_pago' is distinct from p_fecha::text
  or r.resultado->>'nota_revision' is distinct from btrim(p_nota)
  or (r.resultado->>'monto_centavos')::bigint is distinct from total then raise exception 'FIN_CLAVE_REUTILIZADA';end if;
  return r.resultado||jsonb_build_object('repetida',true);
 end if;
 if exists(select 1 from public.goxion_admin_pagos_externos_v1 where operation_id=p_operacion) then raise exception 'FIN_CLAVE_REUTILIZADA';end if;
 r:=goxion_motor.b2_tomar_revision_seleccion_v1(p_cliente,p_reporte);
 if exists(select 1 from jsonb_array_elements(p_asignaciones) x where not exists(
  select 1 from public.goxion_b2_cargos b where b.id::text=x->>'origen_id' and b.cliente_id=p_cliente and b.ciclo_id=r.ciclo_id and not b.liquidado))
 then raise exception 'CARGO_B2_NO_PERTENECE_AL_PERIODO';end if;
 res:=public.goxion_admin_pago_externo_seleccion_v1(p_cliente,r.periodo,p_fecha,nota,p_operacion,true,p_asignaciones);
 if res->>'ok' is distinct from 'true' or res->>'repetida' is distinct from 'false'
 or (res->>'monto_centavos')::bigint is distinct from total then raise exception 'FIN_PAGO_NO_CONCILIADO';end if;
 for a in select value from jsonb_array_elements(res->'operaciones') loop
  insert into public.goxion_b2_comprobante_aplicaciones(reporte_id,cargo_id,operation_id,monto_centavos)
  values(r.id,(a->>'origen_id')::uuid,(a->>'operation_id')::uuid,(a->>'monto_centavos')::int);
 end loop;
 select coalesce(sum(principal_pendiente_centavos+mora_pendiente_centavos),0) into saldo from public.goxion_b2_cargos where ciclo_id=r.ciclo_id and not liquidado;
 res:=res||jsonb_build_object('reporte_id',r.id,'monto_reportado_centavos',r.monto_reportado_centavos,
  'fecha_pago',p_fecha,'nota_revision',btrim(p_nota),'solicitud_asignaciones',p_asignaciones,
  'saldo_periodo_centavos',saldo,'diferencia_reporte_centavos',r.monto_reportado_centavos-total);
 update public.goxion_b2_comprobantes set estado='aprobado',aprobado_operation_id=p_operacion,
  aprobado_por='admin:b2-seleccion-v1',aprobado_en=now(),resultado=res,asignaciones_aprobadas=res->'asignaciones' where id=r.id;
 update public.clientes set pago_en_revision=false,pago_revision_estado='aprobado',pago_revision_mensaje=null,
  pago_revision_monto_faltante=0,pago_revision_updated_at=now() where id=p_cliente;
 update public.notificaciones_admin set leida=true where cliente_id=p_cliente and tipo='pago_revision' and referencia in (r.id::text,'b2:reporte:'||r.id::text);
 return res;
end $f$;
revoke all on function public.goxion_admin_aprobar_comprobante_b2_seleccion_v1(uuid,uuid,uuid,date,bigint,text,boolean,jsonb) from public,anon,authenticated;
grant execute on function public.goxion_admin_aprobar_comprobante_b2_seleccion_v1(uuid,uuid,uuid,date,bigint,text,boolean,jsonb) to service_role;
