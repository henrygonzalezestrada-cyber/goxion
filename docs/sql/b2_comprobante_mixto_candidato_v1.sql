-- Candidate F4, not installed. Native B2 report owns the evidence and review.
-- One report = one billing period; different periods are separate reports.
-- Existing monthly reports and native B2 reports keep their current routes.
-- Apply only after isolated parity and transaction tests, while gate is false.
do $pre$ begin
 if goxion_motor.prepago_habilitado_v1() then raise exception 'PREPAGO_GATE_DEBE_ESTAR_CERRADO';end if;
end $pre$;
alter table public.goxion_b2_comprobantes
 add column alcance_mixto_snapshot jsonb,
 add column archivo_mixto_sha256 text;
alter table public.goxion_b2_comprobantes add constraint gx_b2_mixto_snapshot_valido
 check ((alcance_mixto_snapshot is null and archivo_mixto_sha256 is null)
 or (alcance_mixto_snapshot is not null and archivo_mixto_sha256 is not null and jsonb_typeof(alcance_mixto_snapshot)='object' and archivo_mixto_sha256 ~ '^[0-9a-f]{64}$'
 and alcance_mixto_snapshot->>'periodo'=periodo::text
 and alcance_mixto_snapshot->>'cliente_id'=cliente_id::text
 and (alcance_mixto_snapshot->>'monto_centavos')::bigint=monto_reportado_centavos
 and coalesce((alcance_mixto_snapshot->>'prepago_centavos')::bigint,0)>0) is true);
create unique index gx_b2_mixto_archivo_unico on public.goxion_b2_comprobantes(cliente_id,archivo_mixto_sha256)
 where archivo_mixto_sha256 is not null;
-- A package-only scope may have no B2 cycle for its own billing month.
-- Null cycle is prohibited for the existing native route.
alter table public.goxion_b2_comprobantes alter column ciclo_id drop not null;
alter table public.goxion_b2_comprobantes add constraint gx_b2_mixto_ciclo_valido
 check (ciclo_id is not null or (alcance_mixto_snapshot is not null
 and coalesce((alcance_mixto_snapshot->>'ordinario_centavos')::bigint,-1)=0
 and cardinality(cargos_solicitados)=0));
alter table public.goxion_b2_comprobantes drop constraint goxion_b2_comprobantes_estado_check;
alter table public.goxion_b2_comprobantes add constraint goxion_b2_comprobantes_estado_check
 check (estado in ('reportado','aprobado','rechazado') or
 (estado='procesando_mixto' and alcance_mixto_snapshot is not null));
-- Processing is a transactional claim, never a persisted externally visible
-- approval. Existing cash/ledger guards remain unchanged.
create function goxion_motor.b2_mixto_no_procesando_persistido_v1()
 returns trigger language plpgsql security invoker set search_path='' as $f$
begin
 if exists(select 1 from public.goxion_b2_comprobantes where id=new.id and estado='procesando_mixto')
 then raise exception 'B2_MIXTO_SIN_RESOLVER';end if;
 return null;
end $f$;
revoke all on function goxion_motor.b2_mixto_no_procesando_persistido_v1() from public,anon,authenticated;
grant execute on function goxion_motor.b2_mixto_no_procesando_persistido_v1() to service_role;
create constraint trigger gx_b2_mixto_no_procesando_persistido after insert or update
 on public.goxion_b2_comprobantes deferrable initially deferred for each row
 execute function goxion_motor.b2_mixto_no_procesando_persistido_v1();

create function public.goxion_b2_registrar_comprobante_mixto_v1(
 p_cliente uuid,p_periodo date,p_ciclo uuid,p_monto_centavos bigint,p_seleccion jsonb,
 p_evidencia_ref text,p_hash text,p_operacion uuid
) returns jsonb language plpgsql security invoker set search_path='' as $f$
declare c public.clientes%rowtype;r public.goxion_b2_comprobantes%rowtype;
 q jsonb; h jsonb; ids jsonb; prev jsonb; cargos uuid[]; n int;
begin
 if p_cliente is null or p_operacion is null or p_periodo is null or not isfinite(p_periodo)
 or p_periodo<>date_trunc('month',p_periodo)::date
 or p_monto_centavos is null or p_monto_centavos not between 1 and 100000000
 or p_hash is null or p_hash !~ '^[0-9a-f]{64}$'
 or coalesce(p_evidencia_ref,'') !~ ('^'||p_cliente::text||'/'||p_operacion::text||'-'||left(p_hash,24)||'[.](jpg|jpeg|png|webp)$')
 or jsonb_typeof(p_seleccion) is distinct from 'array' then raise exception 'B2_MIXTO_DATOS_INVALIDOS';end if;
 n:=jsonb_array_length(p_seleccion);
 if n not between 1 and 80 or exists(select 1 from jsonb_array_elements(p_seleccion) x
 where jsonb_typeof(x) is distinct from 'object' or coalesce(x->>'origen_tipo','') not in ('acceso','prepago')
 or coalesce(x->>'origen_id','') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')
 or (select count(distinct(x->>'origen_tipo',x->>'origen_id')) from jsonb_array_elements(p_seleccion) x)<>n
 or not exists(select 1 from jsonb_array_elements(p_seleccion) x where x->>'origen_tipo'='prepago')
 then raise exception 'B2_MIXTO_ALCANCE_INVALIDO';end if;
 select jsonb_agg(jsonb_build_object('origen_tipo',x->>'origen_tipo','origen_id',x->>'origen_id') order by x->>'origen_tipo',x->>'origen_id'),
 coalesce(array_agg((x->>'origen_id')::uuid order by x->>'origen_id') filter(where x->>'origen_tipo'='acceso'),array[]::uuid[])
 into ids,cargos from jsonb_array_elements(p_seleccion) x;
 select * into c from public.clientes where id=p_cliente for update;
 if not found then raise exception 'CLIENTE_NO_EXISTE';end if;
 select * into r from public.goxion_b2_comprobantes where reporte_operation_id=p_operacion;
 if found then
  select jsonb_agg(jsonb_build_object('origen_tipo',x->>'origen_tipo','origen_id',x->>'origen_id') order by x->>'origen_tipo',x->>'origen_id')
  into prev from jsonb_array_elements(r.alcance_mixto_snapshot->'asignaciones') x;
  if r.cliente_id is distinct from p_cliente or r.periodo is distinct from p_periodo
  or r.ciclo_id is distinct from p_ciclo or r.monto_reportado_centavos is distinct from p_monto_centavos
  or r.evidencia_ref is distinct from p_evidencia_ref or r.archivo_mixto_sha256 is distinct from p_hash
  or prev is distinct from ids then raise exception 'REPORTE_IDEMPOTENCIA_INCOMPATIBLE';end if;
  return jsonb_build_object('ok',true,'repetido',true,'reporte_id',r.id,'estado',r.estado,'acreditado',r.estado='aprobado');
 end if;
 if not goxion_motor.prepago_habilitado_v1() then raise exception 'PREPAGO_ACTIVACION_PENDIENTE';end if;
 if c.estado='suspendido' or coalesce(c.pago_en_revision,false)
 or coalesce((public.goxion_legal_estado_acceso(p_cliente)->>'bloquea_operaciones')::boolean,false)
 or exists(select 1 from public.goxion_b2_comprobantes where cliente_id=p_cliente and estado in ('reportado','procesando_mixto'))
 or exists(select 1 from public.goxion_comprobantes_mensuales_envios_v1 where cliente_id=p_cliente and estado in ('enviando','incierto'))
 then raise exception 'FIN_COMPROBANTE_EN_REVISION';end if;
 if exists(select 1 from public.goxion_comprobantes_mensuales_envios_v1 where cliente_id=p_cliente and archivo_sha256=p_hash)
 or exists(select 1 from public.goxion_b2_comprobantes where cliente_id=p_cliente and
 (archivo_mixto_sha256=p_hash or evidencia_ref ~ ('-'||left(p_hash,24)||'[.](jpg|jpeg|png|webp)$')))
 then raise exception 'B2_MIXTO_ARCHIVO_YA_REPORTADO';end if;
 h:=public.goxion_hibrido_contrato_unico_v1(p_cliente,(now() at time zone 'America/Mexico_City')::date);
 if h->>'ok' is distinct from 'true' or h->>'publicable' is distinct from 'true'
 or h->>'fuente_saldo' is distinct from 'obligaciones_b2' then raise exception 'B2_MIXTO_NO_CONCILIADO';end if;
 if cardinality(cargos)>0 then
  if p_ciclo is null or not public.goxion_b2_periodo_abierto_v1(p_cliente,p_periodo)
  or not exists(select 1 from public.goxion_b2_ciclos where id=p_ciclo and cliente_id=p_cliente and periodo=p_periodo and estado='pendiente')
  or (select count(*) from public.goxion_b2_cargos where id=any(cargos) and cliente_id=p_cliente and ciclo_id=p_ciclo and not liquidado)<>cardinality(cargos)
  then raise exception 'CICLO_B2_NO_DISPONIBLE';end if;
 elsif p_ciclo is not null then raise exception 'B2_MIXTO_CICLO_INNECESARIO';end if;
 if not exists(select 1 from storage.objects where bucket_id='goxion-b2-evidencias' and name=p_evidencia_ref)
 then raise exception 'COMPROBANTE_ARCHIVO_NO_VERIFICADO';end if;
 q:=public.goxion_cotizar_alcance_comprobante_v1(p_cliente,p_periodo,ids);
 if q->>'modo' not in ('multifecha','prepago') or q->>'ok' is distinct from 'true'
 or (q->>'monto_centavos')::bigint is distinct from p_monto_centavos
 or coalesce((q->>'prepago_centavos')::bigint,0)<=0
 then raise exception 'B2_MIXTO_ALCANCE_CAMBIO';end if;
 insert into public.goxion_b2_comprobantes(cliente_id,ciclo_id,periodo,monto_reportado_centavos,evidencia_ref,reporte_operation_id,cargos_solicitados,alcance_mixto_snapshot,archivo_mixto_sha256)
 values(p_cliente,p_ciclo,p_periodo,p_monto_centavos,p_evidencia_ref,p_operacion,cargos,q,p_hash) returning * into r;
 -- The native trigger already owns review. Reuse its one notification.
 update public.notificaciones_admin set titulo='Comprobante de paquete recibido',referencia=r.id::text,
 mensaje='Comprobante B2 del periodo '||p_periodo::text||'. Importe esperado $'||(p_monto_centavos::numeric/100)::text||' MXN.'
 where cliente_id=p_cliente and tipo='pago_revision' and referencia='b2:reporte:'||r.id::text;
 return jsonb_build_object('ok',true,'repetido',false,'reporte_id',r.id,'estado','reportado','acreditado',false);
end $f$;
revoke all on function public.goxion_b2_registrar_comprobante_mixto_v1(uuid,date,uuid,bigint,jsonb,text,text,uuid) from public,anon,authenticated;
grant execute on function public.goxion_b2_registrar_comprobante_mixto_v1(uuid,date,uuid,bigint,jsonb,text,text,uuid) to service_role;

create function public.goxion_b2_aprobar_comprobante_mixto_v1(
 p_cliente uuid,p_reporte uuid,p_operacion uuid,p_monto_centavos bigint,p_fecha_pago date,
 p_nota text,p_confirmado boolean,p_asignaciones jsonb
) returns jsonb language plpgsql security invoker set search_path='' as $f$
declare c public.clientes%rowtype;r public.goxion_b2_comprobantes%rowtype;
 base jsonb;actual jsonb;res jsonb;nota text;total bigint;n int;
begin
 if p_confirmado is distinct from true or p_cliente is null or p_reporte is null or p_operacion is null
 or p_monto_centavos is null or p_monto_centavos not between 1 and 100000000
 or p_fecha_pago is null or not isfinite(p_fecha_pago) or p_fecha_pago>(now() at time zone 'America/Mexico_City')::date
 or length(btrim(coalesce(p_nota,''))) not between 8 and 190 then raise exception 'COMPROBANTE_APROBACION_INVALIDA';end if;
 nota:='Comprobante '||p_reporte::text||': '||btrim(p_nota);
 select * into c from public.clientes where id=p_cliente for update;
 if not found then raise exception 'CLIENTE_NO_EXISTE';end if;
 select * into r from public.goxion_b2_comprobantes where id=p_reporte and cliente_id=p_cliente for update;
 if not found or r.alcance_mixto_snapshot is null then raise exception 'COMPROBANTE_NO_EXISTE';end if;
 base:=r.alcance_mixto_snapshot->'asignaciones';
 if jsonb_typeof(base) is distinct from 'array' then raise exception 'B2_MIXTO_NO_CONCILIADO';end if;
 if p_asignaciones is null then actual:=base;
 else
  if jsonb_typeof(p_asignaciones) is distinct from 'array' then raise exception 'FIN_ASIGNACIONES_INVALIDAS';end if;
  n:=jsonb_array_length(p_asignaciones);
  if n not between 1 and 80 or exists(select 1 from jsonb_array_elements(p_asignaciones) x
   where jsonb_typeof(x) is distinct from 'object' or coalesce(x->>'origen_tipo','') not in ('acceso','prepago')
   or coalesce(x->>'origen_id','') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
   or coalesce(x->>'monto_centavos','') !~ '^[1-9][0-9]{0,8}$')
  or (select count(distinct(x->>'origen_tipo',x->>'origen_id')) from jsonb_array_elements(p_asignaciones) x)<>n then raise exception 'FIN_ASIGNACIONES_INVALIDAS';end if;
  select jsonb_agg(jsonb_build_object('origen_tipo',b->>'origen_tipo','origen_id',b->>'origen_id',
   'saldo_esperado_centavos',(b->>'saldo_esperado_centavos')::bigint,'monto_centavos',(x->>'monto_centavos')::bigint)
   order by b->>'origen_tipo',b->>'origen_id') into actual
  from jsonb_array_elements(p_asignaciones) x join jsonb_array_elements(base) b
   on x->>'origen_tipo'=b->>'origen_tipo' and x->>'origen_id'=b->>'origen_id'
  where (x->>'monto_centavos')::bigint<=(b->>'saldo_esperado_centavos')::bigint;
  if actual is null or jsonb_array_length(actual)<>n then raise exception 'FIN_ASIGNACIONES_INVALIDAS';end if;
 end if;
 select sum((x->>'monto_centavos')::bigint) into total from jsonb_array_elements(actual) x;
 if total is distinct from p_monto_centavos or total>r.monto_reportado_centavos then raise exception 'FIN_ASIGNACIONES_INVALIDAS';end if;
 if r.estado='aprobado' then
  if r.aprobado_operation_id is distinct from p_operacion or r.asignaciones_aprobadas is distinct from actual
  or not exists(select 1 from public.goxion_admin_pagos_externos_v1 where operation_id=p_operacion and cliente_id=p_cliente and fecha_pago=p_fecha_pago and evidencia_nota=nota)
  then raise exception 'FIN_CLAVE_REUTILIZADA';end if;
  return r.resultado||jsonb_build_object('repetida',true);
 end if;
 if not goxion_motor.prepago_habilitado_v1() then raise exception 'PREPAGO_ACTIVACION_PENDIENTE';end if;
 if r.estado is distinct from 'reportado' or c.estado='suspendido' or c.pago_en_revision is distinct from true
 or c.pago_revision_estado is distinct from 'revision' or c.pago_revision_updated_at is distinct from r.creado_en
 or exists(select 1 from public.goxion_b2_comprobantes where cliente_id=p_cliente and id<>r.id and estado in ('reportado','procesando_mixto'))
 or exists(select 1 from public.goxion_comprobantes_mensuales_envios_v1 where cliente_id=p_cliente and estado in ('enviando','incierto'))
 or coalesce((public.goxion_legal_estado_acceso(p_cliente)->>'bloquea_operaciones')::boolean,false)
 then raise exception 'COMPROBANTE_APROBACION_REQUIERE_CONCILIACION';end if;
 if exists(select 1 from public.goxion_admin_pagos_externos_v1 where operation_id=p_operacion)
 then raise exception 'FIN_CLAVE_REUTILIZADA';end if;
 -- Claim ONLY this report in the locked transaction. No other pending
 -- report is cleared. Any failed writer assertion rolls the entire claim back.
 update public.goxion_b2_comprobantes set estado='procesando_mixto' where id=r.id;
 update public.clientes set pago_en_revision=false where id=p_cliente;
 res:=public.goxion_admin_pago_externo_seleccion_v1(p_cliente,r.periodo,p_fecha_pago,nota,p_operacion,true,actual);
 if res->>'ok' is distinct from 'true' or res->>'repetida' is distinct from 'false'
 or (res->>'monto_centavos')::bigint is distinct from total or res->'asignaciones' is distinct from actual
 then raise exception 'FIN_PAGO_NO_CONCILIADO';end if;
 res:=res||jsonb_build_object('reporte_id',r.id,'saldo_reporte_restante_centavos',r.monto_reportado_centavos-total);
 update public.goxion_b2_comprobantes set estado='aprobado',aprobado_operation_id=p_operacion,aprobado_por='admin:mixto-v1',
 aprobado_en=now(),resultado=res,asignaciones_aprobadas=actual where id=r.id;
 update public.clientes set pago_en_revision=false,
 pago_revision_estado=case when total<r.monto_reportado_centavos then 'incompleto' else 'aprobado' end,
 pago_revision_mensaje=case when total<r.monto_reportado_centavos then btrim(p_nota) else null end,
 pago_revision_monto_faltante=(r.monto_reportado_centavos-total)::numeric/100,pago_revision_updated_at=now()
 where id=p_cliente;
 update public.notificaciones_admin set leida=true where cliente_id=p_cliente and referencia=r.id::text and tipo='pago_revision';
 return res;
end $f$;
revoke all on function public.goxion_b2_aprobar_comprobante_mixto_v1(uuid,uuid,uuid,bigint,date,text,boolean,jsonb) from public,anon,authenticated;
grant execute on function public.goxion_b2_aprobar_comprobante_mixto_v1(uuid,uuid,uuid,bigint,date,text,boolean,jsonb) to service_role;

create function public.goxion_b2_mixto_habilitado_v1() returns boolean language sql stable security invoker set search_path='' as $f$
 select goxion_motor.prepago_habilitado_v1()
$f$;
revoke all on function public.goxion_b2_mixto_habilitado_v1() from public,anon,authenticated;
grant execute on function public.goxion_b2_mixto_habilitado_v1() to service_role;

-- Guard both historical native approvals after their ownership lock.
-- Source anchors are verified against the official definitions. Fail the
-- migration if a later change has moved the anchors.
do $patch$
declare sig text; d text; a text; b text;
begin
 foreach sig in array array[
 'public.goxion_b2_aprobar_comprobante(uuid,uuid,jsonb,uuid,text,boolean,text)',
 'goxion_motor.aprobar_comprobante_v1(uuid,uuid,jsonb,uuid,text,boolean,text)'
 ] loop
  d:=pg_get_functiondef(sig::regprocedure);
  a:='if not found then raise exception ''COMPROBANTE_NO_EXISTE'';end if;';
  b:=a||E'\n if exists(select 1 from public.goxion_b2_comprobantes where id=p_reporte_id and cliente_id=p_cliente_id and alcance_mixto_snapshot is not null) then raise exception ''COMPROBANTE_MIXTO_REQUIERE_ASIGNACION'';end if;';
  if length(d)-length(replace(d,a,''))<>length(a) then raise exception 'B2_MIXTO_ANCLA_APROBACION %',sig;end if;
  execute replace(d,a,b);
 end loop;
 d:=pg_get_functiondef('public.goxion_b2_registrar_comprobante_seguro(uuid,uuid,integer,text,uuid,uuid[])'::regprocedure);
 a:='if not found or v_cli.estado=''suspendido'' then raise exception ''CLIENTE_NO_DISPONIBLE'';end if;';
 b:=a||E'\n if exists(select 1 from public.goxion_b2_comprobantes where cliente_id=p_cliente_id and alcance_mixto_snapshot is not null and (estado in (''reportado'',''procesando_mixto'') or reporte_operation_id=p_operation_id)) then raise exception ''COMPROBANTE_MIXTO_REQUIERE_ASIGNACION'';end if;';
 if length(d)-length(replace(d,a,''))<>length(a) then raise exception 'B2_MIXTO_ANCLA_RECEPCION';end if;
 execute replace(d,a,b);
 -- Direct ordinary B2 credits may not consume obligations in an active mixed
 -- report. The canonical mixed transaction has already claimed its own row.
 d:=pg_get_functiondef('public.goxion_b2_aprobar_abono(uuid,uuid,integer,integer,uuid,text)'::regprocedure);
 a:='if not found or v_cliente.estado=''suspendido'' then raise exception ''Cliente suspendido o inexistente'';end if;';
 b:=a||E'\n if exists(select 1 from public.goxion_b2_comprobantes where cliente_id=p_cliente_id and alcance_mixto_snapshot is not null and estado=''reportado'') then raise exception ''COMPROBANTE_MIXTO_REQUIERE_ASIGNACION'';end if;';
 if length(d)-length(replace(d,a,''))<>length(a) then raise exception 'B2_MIXTO_ANCLA_ABONO';end if;
 execute replace(d,a,b);
 d:=pg_get_functiondef('goxion_motor.aprobar_con_efectos_v1(uuid,date,text,uuid,uuid,bigint,bigint,date,boolean,text,text)'::regprocedure);
 a:=$a$if not found then
raise exception 'MOTOR_V1_CLIENTE_INEXISTENTE';
end if;$a$;
 b:=a||E'\n if exists(select 1 from public.goxion_b2_comprobantes where cliente_id=p_cliente_id and alcance_mixto_snapshot is not null and estado=''reportado'') then raise exception ''COMPROBANTE_MIXTO_REQUIERE_ASIGNACION'';end if;';
 if length(d)-length(replace(d,a,''))<>length(a) then raise exception 'B2_MIXTO_ANCLA_MOTOR';end if;
 execute replace(d,a,b);

 -- A B2-owned review is NOT an additional global debt. Only distinguish
 -- the flag when this exact exclusive mixed report created it; unrelated
 -- global reviews and all old transition conflicts remain protected.
 d:=pg_get_functiondef('public.goxion_hibrido_plan_transicion_v1(uuid,date)'::regprocedure);
 a:='v_revision:=coalesce(v_cliente.pago_en_revision,false);';
 b:=a||E'\n if v_revision and (select count(*) from public.goxion_b2_comprobantes where cliente_id=p_cliente_id and estado=''reportado'')=1 and exists(select 1 from public.goxion_b2_comprobantes r join public.clientes c on c.id=r.cliente_id where r.cliente_id=p_cliente_id and r.estado=''reportado'' and r.alcance_mixto_snapshot is not null and c.pago_revision_estado=''revision'' and c.pago_revision_updated_at=r.creado_en) then v_revision:=false;end if;';
 if length(d)-length(replace(d,a,''))<>length(a) then raise exception 'B2_MIXTO_ANCLA_TRANSICION';end if;
 execute replace(d,a,b);
end $patch$;
