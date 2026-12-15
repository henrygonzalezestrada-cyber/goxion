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

-- At the Admin boundary: keep the real receipt date and a permanent evidence
-- identifier. Replays are handled before the current quote, not after it.
-- Private QA wrapper: not an Edge/RPC exposed to clients.
create or replace function goxion_motor.admin_acreditar_prepago_qa_v1(
 p_cliente_id uuid,p_adquisicion_id uuid,p_periodo date,p_monto_centavos bigint,
 p_saldo_esperado_centavos bigint,p_fecha_pago date,p_nota text,p_operation_id uuid,p_confirmado boolean
) returns jsonb language plpgsql security invoker set search_path='' as $f$
declare r jsonb; previo public.goxion_admin_pagos_externos_v1%rowtype;
begin
 if p_confirmado is distinct from true or p_operation_id is null
 or p_cliente_id is null or p_adquisicion_id is null or p_periodo is null or p_fecha_pago is null
 or length(btrim(coalesce(p_nota,''))) not between 8 and 240
 then raise exception 'FIN_PAGO_EXTERNO_DATOS_INVALIDOS';end if;
 perform 1 from public.clientes where id=p_cliente_id for update;
 if not found then raise exception 'FIN_CLIENTE_NO_HABILITADO';end if;
 select * into previo from public.goxion_admin_pagos_externos_v1 where operation_id=p_operation_id;
 if found then
  if previo.cliente_id is distinct from p_cliente_id or previo.periodo is distinct from p_periodo
  or previo.monto_centavos is distinct from p_monto_centavos or previo.fecha_pago is distinct from p_fecha_pago
  or previo.evidencia_nota is distinct from btrim(p_nota)
  or previo.resultado->>'origen_tipo' is distinct from 'prepago'
  or previo.resultado->>'origen_id' is distinct from p_adquisicion_id::text
  or (previo.resultado->>'saldo_esperado_centavos')::bigint is distinct from p_saldo_esperado_centavos
  then raise exception 'FIN_CLAVE_REUTILIZADA';end if;
  return previo.resultado||jsonb_build_object('repetida',true);
 end if;
 -- Use the same operation ID in the canonical ledger and the external
 -- evidence, linking them exactly once through the existing audit table.
 perform set_config('goxion.prepago_atestacion',p_cliente_id::text||'|'||p_adquisicion_id::text||'|'||p_operation_id::text||'|'||p_fecha_pago::text,true);
 r:=goxion_motor.aprobar_con_efectos_v1(p_cliente_id,p_periodo,'prepago',p_adquisicion_id,p_operation_id,
   p_monto_centavos,p_saldo_esperado_centavos,p_fecha_pago,true,btrim(p_nota),'admin:prepago-v1');
 perform set_config('goxion.prepago_atestacion','',true);
 if r->>'ok' is distinct from 'true' or r->>'repetida' is distinct from 'false'
 then raise exception 'FIN_PAGO_NO_CONCILIADO';end if;
 r:=r||jsonb_build_object('saldo_esperado_centavos',p_saldo_esperado_centavos,
  'operaciones',jsonb_build_array(jsonb_build_object('operation_id',p_operation_id,
    'origen_id',p_adquisicion_id,'monto_centavos',p_monto_centavos)));
 insert into public.goxion_admin_pagos_externos_v1(operation_id,cliente_id,periodo,monto_centavos,fecha_pago,evidencia_nota,resultado)
 values(p_operation_id,p_cliente_id,p_periodo,p_monto_centavos,p_fecha_pago,btrim(p_nota),r);
 return r;
end $f$;
revoke all on function goxion_motor.admin_acreditar_prepago_qa_v1(uuid,uuid,date,bigint,bigint,date,text,uuid,boolean) from public,anon,authenticated;
grant execute on function goxion_motor.admin_acreditar_prepago_qa_v1(uuid,uuid,date,bigint,bigint,date,text,uuid,boolean) to service_role;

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
