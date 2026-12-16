-- F3/F4: completar el escritor mensual mixto, incluyendo abonos elegidos
-- por Admin y paquetes cuyo periodo no coincide con la mensualidad.
-- La adquisición sigue cerrada. No se alteran las rutas B2 nativas.
create or replace function goxion_motor.reporte_mixto_activo_v1(p_cliente uuid)
returns uuid language sql stable security invoker set search_path='' as $f$
 select e.id from public.goxion_comprobantes_mensuales_envios_v1 e
 join public.clientes c on c.id=e.cliente_id
 where e.cliente_id=p_cliente and e.estado='confirmado' and e.aprobado_operation_id is null
 and c.pago_en_revision and c.pago_revision_estado='revision'
 and c.pago_revision_updated_at=e.actualizado_en
 and coalesce((e.alcance_snapshot->>'prepago_centavos')::bigint,0)>0
 order by e.creado_en desc limit 1
$f$;
revoke all on function goxion_motor.reporte_mixto_activo_v1(uuid) from public,anon,authenticated;
grant execute on function goxion_motor.reporte_mixto_activo_v1(uuid) to service_role;

do $patch$
declare d text; a text; b text; pairs text[][]; i integer;
begin
 d:=pg_get_functiondef('public.goxion_comprobante_mensual_iniciar_mixto_v1(uuid,text,date,jsonb,bigint)'::regprocedure);
 pairs:=array[
 array[$a$if c.periodo_pendiente is distinct from p_periodo then raise exception 'COMPROBANTE_PERIODO_CAMBIO';end if;$a$,
 $b$if r.aprobado_operation_id is not null or c.pago_en_revision is distinct from true
       or c.pago_revision_updated_at is distinct from r.actualizado_en then raise exception 'COMPROBANTE_YA_RESUELTO';end if;
    if c.periodo_pendiente is distinct from p_periodo and coalesce((r.alcance_snapshot->>'ordinario_centavos')::bigint,0)>0 then raise exception 'COMPROBANTE_PERIODO_CAMBIO';end if;$b$],
 array[$a$if c.periodo_pendiente is distinct from p_periodo or coalesce(c.pago_en_revision,false) then raise exception 'COMPROBANTE_ALCANCE_NO_DISPONIBLE';end if;$a$,
 $b$if (c.periodo_pendiente is distinct from p_periodo and exists(select 1 from jsonb_array_elements(ids) x where x->>'origen_tipo'<>'prepago'))
 or coalesce(c.pago_en_revision,false) then raise exception 'COMPROBANTE_ALCANCE_NO_DISPONIBLE';end if;$b$],
 array[$a$where e.cliente_id=p_cliente and e.periodo=p_periodo and e.estado in ('enviando','incierto')$a$,
 $b$where e.cliente_id=p_cliente and e.estado in ('enviando','incierto')$b$]
 ];
 for i in 1..array_length(pairs,1) loop a:=pairs[i][1];b:=pairs[i][2];if length(d)-length(replace(d,a,''))<>length(a) then raise exception 'MIXTO_INICIO_ANCLA_%',i;end if;d:=replace(d,a,b);end loop;
 execute d;

 d:=pg_get_functiondef('public.goxion_comprobante_mensual_resolver_v1(uuid,uuid,text,text,text)'::regprocedure);
 a:=$a$vigente:=c.periodo_pendiente=r.periodo and c.estado<>'suspendido';$a$;
 b:=$b$vigente:=(c.periodo_pendiente=r.periodo or
       (coalesce((r.alcance_snapshot->>'ordinario_centavos')::bigint,0)=0 and coalesce((r.alcance_snapshot->>'prepago_centavos')::bigint,0)>0))
       and c.estado<>'suspendido';$b$;
 if length(d)-length(replace(d,a,''))<>length(a) then raise exception 'MIXTO_RESOLVER_VIGENCIA_ANCLA';end if;d:=replace(d,a,b);
 a:=$a$values(c.id,c.nombre,'pago_revision','Comprobante recibido',$a$;
 b:=$b$values(c.id,c.nombre,'pago_revision',case when coalesce((r.alcance_snapshot->>'prepago_centavos')::bigint,0)>0 then 'Comprobante de paquete recibido' else 'Comprobante recibido' end,$b$;
 if length(d)-length(replace(d,a,''))<>length(a) then raise exception 'MIXTO_RESOLVER_AVISO_ANCLA';end if;execute replace(d,a,b);

 d:=pg_get_functiondef('public.goxion_comprobante_mensual_iniciar_v1(uuid,text)'::regprocedure);
 a:=$a$where e.cliente_id=p_cliente and e.periodo=c.periodo_pendiente and e.estado in ('enviando','incierto')$a$;
 b:=$b$where e.cliente_id=p_cliente and e.estado in ('enviando','incierto')$b$;
 if length(d)-length(replace(d,a,''))<>length(a) then raise exception 'MIXTO_ORDINARIO_ENVIO_ANCLA';end if;d:=replace(d,a,b);
 a:=$a$if c.pago_en_revision and exists(select 1 from public.goxion_comprobantes_mensuales_envios_v1 e where e.cliente_id=p_cliente and e.periodo=c.periodo_pendiente and e.estado='confirmado') then$a$;
 b:=$b$if goxion_motor.reporte_mixto_activo_v1(p_cliente) is not null then return jsonb_build_object('ok',false,'codigo','COMPROBANTE_EN_REVISION');end if;
 if c.pago_en_revision and exists(select 1 from public.goxion_comprobantes_mensuales_envios_v1 e where e.cliente_id=p_cliente and e.periodo=c.periodo_pendiente and e.estado='confirmado') then$b$;
 if length(d)-length(replace(d,a,''))<>length(a) then raise exception 'MIXTO_ORDINARIO_REVISION_ANCLA';end if;execute replace(d,a,b);

 d:=pg_get_functiondef('public.goxion_motor_admin_mensual_v1(uuid,date,uuid,bigint,bigint,boolean,text,text)'::regprocedure);
 a:=$a$v_actual:=goxion_motor.cotizar_obligaciones_v1(p_cliente_id,v_hoy);$a$;
 b:=$b$if goxion_motor.reporte_mixto_activo_v1(p_cliente_id) is not null then raise exception 'COMPROBANTE_MIXTO_REQUIERE_ASIGNACION';end if;
 v_actual:=goxion_motor.cotizar_obligaciones_v1(p_cliente_id,v_hoy);$b$;
 if length(d)-length(replace(d,a,''))<>length(a) then raise exception 'MIXTO_WRITER_LEGACY_ANCLA';end if;execute replace(d,a,b);
end $patch$;

-- Full and partial approval share exactly one canonical writer. The
-- original seven-argument contract remains a thin full-approval adapter.
create function public.goxion_admin_aprobar_comprobante_mensual_mixto_v1(
 p_cliente uuid,p_reporte uuid,p_operacion uuid,p_monto_centavos bigint,p_fecha_pago date,p_nota text,p_confirmado boolean,p_asignaciones jsonb
) returns jsonb language plpgsql security invoker set search_path='' as $f$
declare c public.clientes%rowtype; r public.goxion_comprobantes_mensuales_envios_v1%rowtype; res jsonb; nota text; actual jsonb; base jsonb; a jsonb; total bigint; n integer;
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
 base:=r.alcance_snapshot->'asignaciones';
 if jsonb_typeof(base) is distinct from 'array' or coalesce((r.alcance_snapshot->>'prepago_centavos')::bigint,0)<=0 then raise exception 'COMPROBANTE_APROBACION_REQUIERE_CONCILIACION';end if;
 if p_asignaciones is null then actual:=base;
 else
   if jsonb_typeof(p_asignaciones) is distinct from 'array' then raise exception 'FIN_ASIGNACIONES_INVALIDAS';end if;
   n:=jsonb_array_length(p_asignaciones);
   if n not between 1 and 100 or exists(select 1 from jsonb_array_elements(p_asignaciones) x
     where jsonb_typeof(x) is distinct from 'object' or coalesce(x->>'monto_centavos','') !~ '^[1-9][0-9]{0,9}$'
     or coalesce(x->>'origen_tipo','') not in ('mensual','prepago')
     or coalesce(x->>'origen_id','') !~ '^[0-9a-f-]{36}$')
     or (select count(distinct(x->>'origen_tipo',x->>'origen_id')) from jsonb_array_elements(p_asignaciones) x)<>n
     then raise exception 'FIN_ASIGNACIONES_INVALIDAS';end if;
   select jsonb_agg(jsonb_build_object('origen_tipo',b->>'origen_tipo','origen_id',b->>'origen_id',
     'saldo_esperado_centavos',(b->>'saldo_esperado_centavos')::bigint,'monto_centavos',(x->>'monto_centavos')::bigint)
     order by b->>'origen_tipo',b->>'origen_id') into actual
   from jsonb_array_elements(p_asignaciones) x join jsonb_array_elements(base) b
    on x->>'origen_tipo'=b->>'origen_tipo' and x->>'origen_id'=b->>'origen_id'
   where (x->>'monto_centavos')::bigint<=(b->>'saldo_esperado_centavos')::bigint;
   if actual is null or jsonb_array_length(actual)<>n then raise exception 'FIN_ASIGNACIONES_INVALIDAS';end if;
 end if;
 select sum((x->>'monto_centavos')::bigint) into total from jsonb_array_elements(actual) x;
 if total is distinct from p_monto_centavos or total>r.monto_esperado_centavos then raise exception 'FIN_ASIGNACIONES_INVALIDAS';end if;
 if r.aprobado_operation_id is not null then
   if r.aprobado_operation_id is distinct from p_operacion or (r.resultado_aprobacion->>'monto_centavos')::bigint is distinct from total
   or r.resultado_aprobacion->'asignaciones' is distinct from actual
   or not exists(select 1 from public.goxion_admin_pagos_externos_v1 e where e.operation_id=p_operacion and e.cliente_id=p_cliente and e.fecha_pago=p_fecha_pago and e.evidencia_nota=nota)
   then raise exception 'FIN_CLAVE_REUTILIZADA';end if;
   return r.resultado_aprobacion||jsonb_build_object('repetida',true);
 end if;
 if not goxion_motor.prepago_habilitado_v1() then raise exception 'PREPAGO_ACTIVACION_PENDIENTE';end if;
 if r.estado is distinct from 'confirmado' or r.referencia_externa is null
 or (r.periodo is distinct from c.periodo_pendiente and coalesce((r.alcance_snapshot->>'ordinario_centavos')::bigint,0)>0)
 or c.estado='suspendido' or goxion_motor.reporte_mixto_activo_v1(p_cliente) is distinct from r.id
 or (r.alcance_snapshot->>'monto_centavos')::bigint is distinct from r.monto_esperado_centavos
 or exists(select 1 from public.goxion_b2_comprobantes where cliente_id=p_cliente and estado='reportado')
 then raise exception 'COMPROBANTE_APROBACION_REQUIERE_CONCILIACION';end if;
 if exists(select 1 from public.goxion_admin_pagos_externos_v1 where operation_id=p_operacion) then raise exception 'FIN_CLAVE_REUTILIZADA';end if;
 update public.clientes set pago_en_revision=false where id=p_cliente;
 res:=public.goxion_admin_pago_externo_seleccion_v1(p_cliente,r.periodo,p_fecha_pago,nota,p_operacion,true,actual);
 if res->>'ok' is distinct from 'true' or res->>'repetida' is distinct from 'false'
 or (res->>'monto_centavos')::bigint is distinct from total
 or res->'asignaciones' is distinct from actual then raise exception 'FIN_PAGO_NO_CONCILIADO';end if;
 res:=res||jsonb_build_object('reporte_id',r.id,'saldo_reporte_restante_centavos',r.monto_esperado_centavos-total);
 update public.goxion_comprobantes_mensuales_envios_v1 set aprobado_operation_id=p_operacion,aprobado_en=now(),resultado_aprobacion=res where id=r.id;
 if total<r.monto_esperado_centavos then
   update public.clientes set pago_en_revision=false,pago_revision_estado='incompleto',
    pago_revision_mensaje=btrim(p_nota),pago_revision_monto_faltante=(r.monto_esperado_centavos-total)::numeric/100,pago_revision_updated_at=now() where id=p_cliente;
 elsif coalesce((r.alcance_snapshot->>'ordinario_centavos')::bigint,0)=0 then
   update public.clientes set pago_en_revision=false,pago_revision_estado='aprobado',pago_revision_mensaje=null,pago_revision_monto_faltante=0,pago_revision_updated_at=now() where id=p_cliente;
 end if;
 return res;
end $f$;
revoke all on function public.goxion_admin_aprobar_comprobante_mensual_mixto_v1(uuid,uuid,uuid,bigint,date,text,boolean,jsonb) from public,anon,authenticated;
grant execute on function public.goxion_admin_aprobar_comprobante_mensual_mixto_v1(uuid,uuid,uuid,bigint,date,text,boolean,jsonb) to service_role;
create or replace function public.goxion_admin_aprobar_comprobante_mensual_mixto_v1(
 p_cliente uuid,p_reporte uuid,p_operacion uuid,p_monto_centavos bigint,p_fecha_pago date,p_nota text,p_confirmado boolean
) returns jsonb language sql security invoker set search_path='' as $f$
 select public.goxion_admin_aprobar_comprobante_mensual_mixto_v1(p_cliente,p_reporte,p_operacion,p_monto_centavos,p_fecha_pago,p_nota,p_confirmado,null)
$f$;
